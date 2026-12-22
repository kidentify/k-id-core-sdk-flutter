import '../models.dart';

/// Orders the reads and writes of each session: a request takes a ticket when it is sent, and its response may commit
/// only if no request sent after it has committed already. Send order is the only order a client knows.
class SessionOrder {
  final _sent = <String, int>{};
  final _committed = <String, int>{};

  /// A ticket for a session request about to be sent.
  int take(String sessionId) => _sent[sessionId] = (_sent[sessionId] ?? 0) + 1;

  /// Whether the response to [ticket] may commit; if so, it becomes the session's newest commit.
  bool admit(String sessionId, int ticket) {
    if (ticket <= (_committed[sessionId] ?? 0)) return false;
    _committed[sessionId] = ticket;
    return true;
  }
}

/// The latest copy of each session, shared by every controller on one client, so a permission changed through
/// settings reaches the permission gate on the same session.
class SessionStore {
  final _latest = <String, Session>{};
  final _listeners = <void Function(Session session)>{};

  /// One order for every controller on the client, so a gate and each settings screen commit sessions in it.
  final order = SessionOrder();

  void publish(Session session) {
    if (identical(_latest[session.sessionId], session)) return;
    _latest[session.sessionId] = session;
    for (final l in [..._listeners]) {
      l(session);
    }
  }

  Session? current(String sessionId) => _latest[sessionId];

  void Function() subscribe(void Function(Session session) listener) {
    _listeners.add(listener);
    return () => _listeners.remove(listener);
  }
}
