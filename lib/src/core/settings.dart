import 'dart:async';

import '../catalog/permissions.dart';
import '../client.dart';
import '../errors.dart';
import '../log.dart';
import '../models.dart';
import 'ask_watcher.dart';
import 'parent_code.dart';
import 'session_store.dart';
import 'timers.dart';
import 'types.dart';

/// The grownup-ask sub-flow: `sending` is minting and emailing; `pending` is waiting on the answer; `error` is the
/// player's own request failing with nothing sent; `fail` is the challenge failing, expiring, or passing with asked
/// permissions still off. Both can be asked again.
enum SettingsChallengeStatus { idle, sending, pending, error, fail }

class SettingsChallengeState {
  const SettingsChallengeState({
    required this.status,
    required this.permissions,
    required this.challengeId,
    required this.challengeKind,
    this.parentCode,
  });

  static const idle = SettingsChallengeState(
    status: SettingsChallengeStatus.idle,
    permissions: [],
    challengeId: null,
    challengeKind: null,
  );

  final SettingsChallengeStatus status;

  /// The permissions in the current ask, so a UI can mark those rows as waiting.
  final List<PermissionName> permissions;
  final String? challengeId;

  /// What the challenge asks for: a grownup's approval, or the player's own age check. Null until known.
  final ChallengeKind? challengeKind;

  /// While pending, what a grownup with the player needs to approve on their own phone.
  final ParentCode? parentCode;

  @override
  bool operator ==(Object other) =>
      other is SettingsChallengeState &&
      other.status == status &&
      other.challengeId == challengeId &&
      other.challengeKind == challengeKind &&
      other.parentCode == parentCode &&
      other.permissions.length == permissions.length &&
      Iterable<int>.generate(permissions.length).every((i) => other.permissions[i] == permissions[i]);

  @override
  int get hashCode => Object.hash(status, challengeId, challengeKind, parentCode, Object.hashAll(permissions));
}

class SettingsState {
  const SettingsState({
    required this.session,
    required this.isLoaded,
    required this.error,
    required this.challenge,
    this.askEmailed = false,
    this.askError,
  });

  final Session? session;
  final bool isLoaded;

  /// Why the session failed to load: a k-ID API error as is, and any other failure as `unavailable`.
  final KidError? error;
  final SettingsChallengeState challenge;

  /// Whether the pending ask has been emailed, so a view stops offering to email it.
  final bool askEmailed;

  /// Why the ask on screen failed to send, while it is still on screen; a view shows it instead of keeping its own
  /// copy of a call's result. Null once a newer ask starts, the email goes or the ask ends.
  final KidError? askError;

  SettingsState copyWith({
    Object? session = unset,
    bool? isLoaded,
    Object? error = unset,
    SettingsChallengeState? challenge,
    bool? askEmailed,
    Object? askError = unset,
  }) =>
      SettingsState(
        session: identical(session, unset) ? this.session : session as Session?,
        isLoaded: isLoaded ?? this.isLoaded,
        error: identical(error, unset) ? this.error : error as KidError?,
        challenge: challenge ?? this.challenge,
        askEmailed: askEmailed ?? this.askEmailed,
        askError: identical(askError, unset) ? this.askError : askError as KidError?,
      );
}

const _playerEmailNeeded = "The player's email is needed to verify their age.";
const _grownupEmailNeeded = "The grownup's email is needed to send the request.";

/// The settings menu's controller: reads the session's permissions and owns the grownup-ask sub-flow.
class SettingsController {
  SettingsController({
    required Client client,
    required String sessionId,
    String? challengeId,
    void Function(String challengeId)? onChallenge,
    SessionStore? sessions,
    AskWatcher? asks,
    int? pollIntervalMs,
    int Function() now = defaultNow,
    SetTimer setTimer = defaultSetTimer,
    ClearTimer clearTimer = defaultClearTimer,
  })  : _client = client,
        _sessionId = sessionId,
        _initialChallengeId = challengeId,
        _onChallenge = onChallenge,
        _sessions = sessions,
        _order = sessions?.order ?? SessionOrder(),
        _ownsAsks = asks == null,
        _asks = asks ??
            AskWatcher(
              client: client,
              sessions: sessions,
              pollIntervalMs: pollIntervalMs,
              now: now,
              setTimer: setTimer,
              clearTimer: clearTimer,
            ),
        _local = challengeId != null
            ? SettingsChallengeState(
                status: SettingsChallengeStatus.pending,
                permissions: const [],
                challengeId: challengeId,
                challengeKind: null,
              )
            : null {
    _state = SettingsState(session: null, isLoaded: false, error: null, challenge: _challengeState());
  }

  final Client _client;
  final String _sessionId;
  final String? _initialChallengeId;
  final void Function(String challengeId)? _onChallenge;
  final SessionStore? _sessions;
  final bool _ownsAsks;
  final AskWatcher _asks;

  bool _started = false;
  bool _resumed = false;
  // Moves only with a committed session, so a read always asks about the newest one.
  String? _etag;
  final SessionOrder _order;
  bool _rereading = false;
  bool _rereadAgain = false;
  void Function()? _unsubscribeSessions;
  void Function()? _unsubscribeAsks;
  void Function()? _detachAsks;
  // The ask while it is being sent, or once sending failed; after that the watcher holds it. It shows only while the
  // upgrade() that set it still owns the session's ask (_localGeneration; null for the resumed ask before start).
  SettingsChallengeState? _local;
  int? _localGeneration;
  KidError? _localError;

  late SettingsState _state;
  final _listeners = Listeners();

  SettingsState get state => _state;

  void Function() subscribe(void Function() listener) => _listeners.add(listener);

  SettingsChallengeState? _shownLocal() {
    final local = _local;
    final generation = _localGeneration;
    if (local == null || (generation != null && !_asks.owns(_sessionId, generation))) return null;
    return local;
  }

  SettingsChallengeState _challengeState() {
    final local = _shownLocal();
    if (local != null) return local;
    final ask = _asks.get(_sessionId);
    if (ask != null) {
      return SettingsChallengeState(
        status: ask.failed ? SettingsChallengeStatus.fail : SettingsChallengeStatus.pending,
        permissions: ask.permissions,
        challengeId: ask.challengeId,
        challengeKind: ask.challengeKind,
        parentCode: ask.failed ? null : ask.parentCode,
      );
    }
    return SettingsChallengeState.idle;
  }

  void _commit(SettingsState next) {
    final prev = _state.session;
    _state = next;
    _dropSettledFailure();
    _listeners.emit();
    final session = _state.session;
    if (session != null && !identical(session, prev)) _sessions?.publish(session);
  }

  // Once every permission a failed ask asked for is on, it is dropped, so switching one off later does not bring the
  // old failure back. Runs before the emit so listeners never see the dropped failure.
  void _dropSettledFailure() {
    final session = _state.session;
    if (session == null) return;
    final on = {
      for (final p in session.permissions)
        if (p.enabled) p.permissionName
    };
    bool allOn(List<PermissionName> names) => names.isNotEmpty && names.every(on.contains);
    final local = _local;
    if (local != null && local.status == SettingsChallengeStatus.error && allOn(local.permissions)) {
      _local = null;
      _localGeneration = null;
      _localError = null;
      _state = _withAsk(_state);
    }
    final ask = _asks.get(_sessionId);
    if (ask != null && ask.failed && allOn(ask.permissions)) _asks.clear(_sessionId);
  }

  void _adoptSession(Session session) {
    if (identical(session, _state.session) || session.sessionId != _sessionId) return;
    _etag = null;
    _commit(_state.copyWith(session: session, isLoaded: true, error: null));
  }

  // A restarted controller missed what was published while it was stopped.
  void _catchUpSession() {
    final cached = _state.session != null ? _sessions?.current(_sessionId) : null;
    if (cached != null) _adoptSession(cached);
  }

  void _syncChallenge() => _commit(_withAsk(_state));

  // The state with the ask on screen as it stands: its challenge, whether it is emailed, and why its send failed.
  SettingsState _withAsk(SettingsState state) {
    final shown = _shownLocal();
    final ask = shown == null ? _asks.get(_sessionId) : null;
    final pending = ask != null && !ask.failed;
    final askError = shown != null
        ? (shown.status == SettingsChallengeStatus.error ? _localError : null)
        : (pending ? ask.sendError : null);
    return state.copyWith(challenge: _challengeState(), askEmailed: pending && ask.emailed, askError: askError);
  }

  void _setLocal(int generation, SettingsChallengeState? next, [KidError? error]) {
    _local = next;
    _localGeneration = generation;
    _localError = error;
    _syncChallenge();
  }

  // A session response commits only if no request sent after it has committed (one order per client, in the session
  // store). A dropped one may still hold a write the newer read missed, so the session is read once more. Returns
  // whether it committed.
  bool _commitSession(int ticket, Session session, String? etag) {
    if (!_order.admit(_sessionId, ticket)) {
      unawaited(_readAgain());
      return false;
    }
    _etag = etag;
    _commit(_state.copyWith(session: session, isLoaded: true, error: null));
    return true;
  }

  Future<void> _readAgain() async {
    if (_rereading) {
      _rereadAgain = true;
      return;
    }
    _rereading = true;
    try {
      do {
        _rereadAgain = false;
        await _loadSession();
      } while (_rereadAgain);
    } finally {
      _rereading = false;
    }
  }

  // Answers with the session as committed: a dropped response answers with the committed copy, never itself.
  Future<SessionReread> _loadSession() async {
    final ticket = _order.take(_sessionId);
    try {
      final read = await _client.sessionGet(_sessionId, _etag);
      if (read.notModified) return (session: _state.session, gone: false);
      final session = read.session;
      // A missing session is a failure here: the session id is a required input, unlike the age gate's resume.
      if (session == null) {
        _commit(_state.copyWith(error: read.notFound ?? toKidError(null)));
        return (session: null, gone: true);
      }
      return (session: _commitSession(ticket, session, read.etag) ? session : _state.session, gone: false);
    } catch (e) {
      KidLog.error('could not load the session', e);
      _commit(_state.copyWith(error: toKidError(e)));
      return (session: null, gone: false);
    }
  }

  /// Loads the session and resumes a pending ask. Idempotent.
  void start() {
    if (_started) return;
    _started = true;
    _unsubscribeSessions ??= _sessions?.subscribe(_adoptSession);
    _catchUpSession();
    _unsubscribeAsks ??= _asks.subscribe(_syncChallenge);
    _detachAsks ??= _asks.attach(_sessionId, _loadSession);
    if (_ownsAsks) _asks.start();
    unawaited(_loadSession());
    if (!_resumed) {
      _resumed = true;
      final challengeId = _initialChallengeId;
      if (challengeId != null && _asks.get(_sessionId) == null) {
        _asks.watch(_sessionId, challengeId, const [], delay: 0);
      }
      _local = null;
      _localGeneration = null;
    }
    _syncChallenge();
  }

  /// Turns a player-managed permission on or off.
  Future<KidResult> change(PermissionName name, bool enabled) async {
    final ticket = _order.take(_sessionId);
    final res = await _client.sessionChange(_sessionId, name, enabled);
    final session = res.session;
    if (session == null) return KidResult.failed(res.error ?? toKidError(null));
    _commitSession(ticket, session, null);
    return const KidResult.ok();
  }

  /// Asks for one or more permissions in a single request: guardian-managed ones are emailed to the grownup
  /// ([approverEmail] when the session has none). A permission with a `verifiedAgeThreshold` needs the player's own
  /// age check instead: without an email this returns `invalidRequest`; call it again with the player's own email.
  Future<KidResult> upgrade(List<PermissionName> names, [String? approverEmail]) async {
    final sessionId = _sessionId;
    // This call owns the session's ask until a newer upgrade() starts. After every await, a call that no longer owns
    // it still returns its result, but changes nothing.
    final generation = _asks.begin(sessionId);
    bool owns() => _asks.owns(sessionId, generation);
    final shown = _asks.get(sessionId);
    final email = approverEmail != null && approverEmail.isNotEmpty ? approverEmail : null;
    // An email for the ask already shown as a code goes to that same challenge, so the code stays valid: to the given
    // grownup, or with none given, to the linked one.
    if ((email != null || _state.session?.hasApproverEmail != false) &&
        shown != null &&
        !shown.failed &&
        !shown.emailed &&
        shown.permissions.length == names.length &&
        shown.permissions.toSet().containsAll(names)) {
      _asks.setSendError(sessionId, shown.challengeId, null);
      KidResult sent;
      try {
        sent = await _client.challengeSendEmail(shown.challengeId, email);
      } catch (e) {
        sent = KidResult.failed(toKidError(e));
      }
      if (!sent.ok) {
        KidLog.error('could not send the challenge email', sent.error);
        // An email typed for this ask is sent from the form that shows its own failure; the ask itself keeps the
        // failure of an email to the linked grownup, which has no form.
        if (owns() && email == null) _asks.setSendError(sessionId, shown.challengeId, sent.error);
        return sent;
      }
      // The ask may have a newer code, or have ended, by now: mark only the ask still waiting, as it stands.
      if (owns() && _asks.markEmailed(sessionId, shown.challengeId)) _onChallenge?.call(shown.challengeId);
      return const KidResult.ok();
    }
    _asks.clear(sessionId);
    _setLocal(
        generation,
        SettingsChallengeState(
          status: SettingsChallengeStatus.sending,
          permissions: names,
          challengeId: null,
          challengeKind: null,
        ));
    ChallengeKind? challengeKind;
    KidResult fail(String? challengeId, KidError error) {
      if (owns()) {
        _setLocal(
            generation,
            SettingsChallengeState(
              status: SettingsChallengeStatus.error,
              permissions: names,
              challengeId: challengeId,
              challengeKind: challengeKind,
            ),
            error);
      }
      return KidResult.failed(error);
    }

    void watch(String challengeId, ParentCode? parentCode, {required bool emailed, KidError? sendError}) {
      if (!owns()) return;
      _local = null;
      _asks.watch(sessionId, challengeId, names,
          challengeKind: challengeKind, parentCode: parentCode, emailed: emailed);
      if (sendError != null) _asks.setSendError(sessionId, challengeId, sendError);
    }

    try {
      final challenge = (await _client.sessionUpgrade(sessionId, names)).challenge;
      if (challenge == null) {
        await _loadSession();
        if (owns()) _setLocal(generation, null);
        return const KidResult.ok();
      }
      challengeKind = settingsChallengeKindOf(challenge.type);
      // Nothing is sent without the player's email; the next call asks again, and this challenge just expires.
      if (challengeKind == ChallengeKind.ageAssurance && email == null) {
        return fail(null, localKidError(_playerEmailNeeded));
      }
      final parentCode = challengeKind == ChallengeKind.parentalConsent ? ParentCode.of(challenge) : null;
      if (email == null && _state.session?.hasApproverEmail == false) {
        if (parentCode == null) return fail(null, localKidError(_grownupEmailNeeded));
        // Not reported to onChallenge: only an emailed ask is resumable.
        watch(challenge.challengeId, parentCode, emailed: false);
        return const KidResult.ok();
      }
      final sent = await _client.challengeSendEmail(challenge.challengeId, approverEmail);
      if (!sent.ok) {
        final error = sent.error ?? toKidError(null);
        // With a code the ask stays up; asking again with the same permissions retries the email.
        if (parentCode == null) return fail(challenge.challengeId, error);
        watch(challenge.challengeId, parentCode, emailed: false, sendError: error);
        return sent;
      }
      // Reported only after the email is sent, so a resume never picks up an un-emailed challenge.
      if (owns()) _onChallenge?.call(challenge.challengeId);
      watch(challenge.challengeId, parentCode, emailed: true);
      return const KidResult.ok();
    } catch (e) {
      KidLog.error('could not start the settings challenge', e);
      return fail(null, toKidError(e));
    }
  }

  /// Replaces the pending ask's expired parent code with a new one for the same request.
  Future<KidResult> refreshParentCode() async {
    final ask = _asks.get(_sessionId);
    if (ask == null || ask.failed || ask.parentCode == null) {
      return KidResult.failed(localKidError('There is no code to replace.'));
    }
    return _asks.refreshParentCode(_sessionId, ask.challengeId);
  }

  /// Re-reads the session; permissions can change out of band.
  Future<void> refresh() => _loadSession();

  void destroy() {
    if (_ownsAsks) _asks.stop();
    _detachAsks?.call();
    _detachAsks = null;
    _unsubscribeAsks?.call();
    _unsubscribeAsks = null;
    _unsubscribeSessions?.call();
    _unsubscribeSessions = null;
    _started = false;
  }
}
