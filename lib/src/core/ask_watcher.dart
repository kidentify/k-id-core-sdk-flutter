import 'dart:async';
import 'dart:math';

import '../catalog/permissions.dart';
import '../client.dart';
import '../errors.dart';
import '../log.dart';
import '../models.dart';
import 'challenge_watch.dart';
import 'parent_code.dart';
import 'session_store.dart';
import 'timers.dart';
import 'types.dart';

const _minPollIntervalMs = 30000;
const _maxPollBackoffMs = 300000;

/// A re-read of the session: the session read, `gone` once k-ID no longer has it, or neither when the read failed.
typedef SessionReread = ({Session? session, bool gone});

/// A grownup ask waiting on an answer, emailed or shown as a code; `failed` once it failed, expired, or passed with
/// asked permissions still off. `emailed` is false while the ask is shown only as a code, so an email can still be sent
/// for it. `sendError` is why the last email for it failed, while it still waits; null once one is sent or none failed.
typedef PendingAsk = ({
  bool failed,
  String challengeId,
  List<PermissionName> permissions,
  ChallengeKind? challengeKind,
  ParentCode? parentCode,
  bool emailed,
  KidError? sendError,
});

/// The ask with some fields replaced; [sendError] is replaced only when [replaceSendError] is set, so it can be cleared.
PendingAsk _patch(
  PendingAsk a, {
  bool? failed,
  List<PermissionName>? permissions,
  ChallengeKind? challengeKind,
  ParentCode? parentCode,
  bool? emailed,
  bool replaceSendError = false,
  KidError? sendError,
}) =>
    (
      failed: failed ?? a.failed,
      challengeId: a.challengeId,
      permissions: permissions ?? a.permissions,
      challengeKind: challengeKind ?? a.challengeKind,
      parentCode: parentCode ?? a.parentCode,
      emailed: emailed ?? a.emailed,
      sendError: replaceSendError ? sendError : a.sendError,
    );

/// The kind of a settings challenge, from its server type; null while the type is unknown.
ChallengeKind? settingsChallengeKindOf(String? type) {
  if (type == null) return null;
  if (type == 'CHALLENGE_SESSION_UPGRADE_BY_AGE_ASSURANCE') return ChallengeKind.ageAssurance;
  if (type == 'CHALLENGE_SESSION_UPGRADE' || type.contains('PARENTAL_CONSENT')) return ChallengeKind.parentalConsent;
  return null;
}

class _Polling {
  _Polling(this.backoff, this.stream);

  int backoff;
  Object? timer;
  bool inFlight = false;
  bool granted = false;
  final ChallengeWatch stream;
}

/// Watches each session's pending grownup ask until it is answered, so a grant reaches the session store whether or
/// not a settings screen is mounted.
class AskWatcher {
  AskWatcher({
    required Client client,
    SessionStore? sessions,
    int? pollIntervalMs,
    int Function() now = defaultNow,
    SetTimer setTimer = defaultSetTimer,
    ClearTimer clearTimer = defaultClearTimer,
  })  : _client = client,
        _sessions = sessions,
        _now = now,
        _setTimer = setTimer,
        _clearTimer = clearTimer,
        _interval = max(_minPollIntervalMs, pollIntervalMs ?? _minPollIntervalMs);

  final Client _client;
  final SessionStore? _sessions;
  final int Function() _now;
  final SetTimer _setTimer;
  final ClearTimer _clearTimer;
  final int _interval;

  bool _started = false;
  final _asks = <String, PendingAsk>{};
  final _polling = <String, _Polling>{};
  final _rereads = <String, Future<SessionReread> Function()>{};
  final _streamed = <String, String>{};
  final _fallbackDelays = <String, int>{};
  final _generations = <String, int>{};
  final _refreshing = <String, Future<KidResult>>{};
  final _listeners = Listeners();

  PendingAsk? get(String sessionId) => _asks[sessionId];

  void Function() subscribe(void Function() listener) => _listeners.add(listener);

  void _update(String sessionId, PendingAsk Function(PendingAsk ask) patch) {
    final ask = _asks[sessionId];
    if (ask == null) return;
    _asks[sessionId] = patch(ask);
    _listeners.emit();
  }

  _Polling _pollingFor(String sessionId) => _polling.putIfAbsent(
        sessionId,
        () => _Polling(
          _interval,
          ChallengeWatch(
            client: _client,
            now: _now,
            onStatus: (status) => _handleStatus(sessionId, _streamed[sessionId] ?? '', status),
            onFallback: () => _schedule(sessionId, _fallbackDelays[sessionId] ?? _interval),
          ),
        ),
      );

  void _stopTimer(_Polling p) {
    final timer = p.timer;
    if (timer != null) {
      _clearTimer(timer);
      p.timer = null;
    }
  }

  void _schedule(String sessionId, int delay) {
    if (!_started) return;
    final p = _pollingFor(sessionId);
    _stopTimer(p);
    p.timer = _setTimer(() => unawaited(_poll(sessionId)), delay);
  }

  void _watchAsk(String sessionId, int delay) {
    final ask = _asks[sessionId];
    if (!_started || ask == null || ask.failed) return;
    _fallbackDelays[sessionId] = delay;
    _streamed[sessionId] = ask.challengeId;
    if (!_pollingFor(sessionId).stream.start(ask.challengeId)) _schedule(sessionId, delay);
  }

  // A poll or stream result for an ask the session has since replaced is dropped, so it never lands on the new one.
  bool _isCurrent(String sessionId, String challengeId) => _asks[sessionId]?.challengeId == challengeId;

  Future<SessionReread> _reread(String sessionId) async {
    final attached = _rereads[sessionId];
    if (attached != null) return attached();
    final sessions = _sessions;
    try {
      // In the store's order: a response older than one already committed is dropped, then read once more, since the
      // dropped one may hold the grant the newer read missed. A read dropped both times answers with the committed
      // session, which a request sent after it brought in; never with the dropped read.
      for (var attempt = 0; attempt < 2; attempt++) {
        final ticket = sessions?.order.take(sessionId) ?? 0;
        final session = (await _client.sessionGet(sessionId)).session;
        if (session == null) return (session: null, gone: true);
        if (sessions == null) return (session: session, gone: false);
        if (sessions.order.admit(sessionId, ticket)) {
          sessions.publish(session);
          return (session: session, gone: false);
        }
      }
      return (session: sessions?.current(sessionId), gone: false);
    } catch (e) {
      KidLog.error('could not load the session', e);
      return (session: null, gone: false);
    }
  }

  // The grant only counts once the granted session reached the store, so a failed read is retried, not dropped.
  // A PASS can still leave asked permissions off (the grownup switched them off); those settle as failed.
  Future<void> _finishGranted(String sessionId, String challengeId, _Polling p) async {
    p.granted = true;
    final (:session, :gone) = await _reread(sessionId);
    if (!_isCurrent(sessionId, challengeId)) return;
    if (session == null && !gone) {
      p.backoff = min(p.backoff * 2, _maxPollBackoffMs);
      _schedule(sessionId, p.backoff);
      return;
    }
    p.granted = false;
    if (session == null) {
      _asks.remove(sessionId);
      _listeners.emit();
      return;
    }
    final enabled = {
      for (final x in session.permissions)
        if (x.enabled) x.permissionName
    };
    final stillOff = [...?_asks[sessionId]?.permissions.where((name) => !enabled.contains(name))];
    if (stillOff.isNotEmpty) {
      _update(sessionId, (a) => _patch(a, failed: true, permissions: stillOff));
      return;
    }
    _asks.remove(sessionId);
    _listeners.emit();
  }

  Future<bool> _handleStatus(String sessionId, String challengeId, ChallengeStatus status) async {
    final ask = _asks[sessionId];
    if (ask == null || ask.challengeId != challengeId || ask.failed) return false;
    final p = _pollingFor(sessionId);
    p.backoff = _interval;
    final named = status.permissions;
    if (ask.permissions.isEmpty && named != null && named.isNotEmpty) {
      _update(sessionId, (a) => _patch(a, permissions: named));
    }
    final kind = settingsChallengeKindOf(status.type);
    if (kind != null && kind != ask.challengeKind) {
      _update(sessionId, (a) => _patch(a, challengeKind: kind));
    }
    if (status.status == 'PASS') {
      await _finishGranted(sessionId, challengeId, p);
      return false;
    }
    final deadline = parseTime(status.expiresAt);
    if (status.status == 'FAIL' || (deadline != null && _now() > deadline)) {
      _update(sessionId, (a) => _patch(a, failed: true));
      return false;
    }
    return true;
  }

  Future<void> _poll(String sessionId) async {
    final p = _pollingFor(sessionId);
    p.timer = null;
    p.inFlight = true;
    try {
      await _pollOnce(sessionId, p);
    } finally {
      p.inFlight = false;
    }
  }

  Future<void> _pollOnce(String sessionId, _Polling p) async {
    final ask = _asks[sessionId];
    if (ask == null || ask.failed) return;
    if (p.granted) return _finishGranted(sessionId, ask.challengeId, p);
    try {
      final status = await _client.challengeGetStatus(ask.challengeId);
      if (await _handleStatus(sessionId, ask.challengeId, status)) _schedule(sessionId, _interval);
    } catch (e) {
      KidLog.error("could not check for the grownup's answer; will retry", e);
      if (!_isCurrent(sessionId, ask.challengeId)) return;
      p.backoff = min(p.backoff * 2, _maxPollBackoffMs);
      _schedule(sessionId, p.backoff);
    }
  }

  /// Watches [challengeId], replacing the session's earlier ask; without a stream it polls after [delay] ms (one poll
  /// interval by default).
  void watch(
    String sessionId,
    String challengeId,
    List<PermissionName> permissions, {
    int? delay,
    ChallengeKind? challengeKind,
    ParentCode? parentCode,
    bool emailed = true,
  }) {
    _asks[sessionId] = (
      failed: false,
      challengeId: challengeId,
      permissions: permissions,
      challengeKind: challengeKind,
      parentCode: parentCode,
      emailed: emailed,
      sendError: null,
    );
    final p = _pollingFor(sessionId);
    p.backoff = _interval;
    p.granted = false;
    _stopTimer(p);
    _listeners.emit();
    _watchAsk(sessionId, delay ?? _interval);
  }

  /// Records that the session's ask was emailed, if it is still [challengeId] and pending; returns whether it was.
  bool markEmailed(String sessionId, String challengeId) {
    final ask = _asks[sessionId];
    if (ask == null || ask.challengeId != challengeId || ask.failed) return false;
    _update(sessionId, (a) => _patch(a, emailed: true, replaceSendError: true));
    return true;
  }

  /// Starts a new ask on the session and returns its generation: from then on, only the newest one owns the session's
  /// ask, and an older call may return its result but changes nothing.
  int begin(String sessionId) {
    final generation = (_generations[sessionId] ?? 0) + 1;
    _generations[sessionId] = generation;
    _listeners.emit();
    return generation;
  }

  /// Whether [generation] is still the session's newest ask.
  bool owns(String sessionId, int generation) => _generations[sessionId] == generation;

  /// Gets a new parent code for the session's ask, if it is still [challengeId]. One request runs per challenge: a
  /// second call while it runs gets the same result, so an older response can never replace a newer code.
  Future<KidResult> refreshParentCode(String sessionId, String challengeId) {
    final running = _refreshing[challengeId];
    if (running != null) return running;
    // A block body: whenComplete waits on a returned future, and remove() returns this very one.
    final refresh = _requestParentCode(sessionId, challengeId).whenComplete(() {
      _refreshing.remove(challengeId);
    });
    _refreshing[challengeId] = refresh;
    return refresh;
  }

  Future<KidResult> _requestParentCode(String sessionId, String challengeId) async {
    final Challenge otp;
    try {
      otp = await _client.challengeGenerateOtp(challengeId);
    } catch (e) {
      final error = toKidError(e);
      KidLog.error('could not get a new parent code', error);
      return KidResult.failed(error);
    }
    final parentCode = ParentCode.of(otp);
    if (parentCode != null && _isCurrent(sessionId, challengeId)) {
      _update(sessionId, (a) => _patch(a, parentCode: parentCode));
    }
    return const KidResult.ok();
  }

  /// Records why an email for the session's ask failed, or null once one is sent, if it is still [challengeId].
  void setSendError(String sessionId, String challengeId, KidError? error) {
    if (!_isCurrent(sessionId, challengeId)) return;
    _update(sessionId, (a) => _patch(a, replaceSendError: true, sendError: error));
  }

  void clear(String sessionId) {
    final p = _polling[sessionId];
    if (p != null) {
      _stopTimer(p);
      p.stream.stop();
    }
    if (_asks.remove(sessionId) != null) _listeners.emit();
  }

  /// While attached, a granted ask is re-read through [reread], so a mounted settings screen keeps its own read.
  /// A failed re-read is retried; a gone session clears the ask.
  void Function() attach(String sessionId, Future<SessionReread> Function() reread) {
    _rereads[sessionId] = reread;
    return () {
      if (identical(_rereads[sessionId], reread)) _rereads.remove(sessionId);
    };
  }

  void start() {
    if (_started) return;
    _started = true;
    for (final sessionId in [..._asks.keys]) {
      final p = _pollingFor(sessionId);
      if (!p.inFlight && !p.stream.active) _watchAsk(sessionId, 0);
    }
  }

  void stop() {
    for (final p in _polling.values) {
      _stopTimer(p);
      p.stream.stop();
    }
    _started = false;
  }
}
