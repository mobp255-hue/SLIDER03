import 'dart:async';

/// Realtime is a wakeup signal, not the authority for ride state. A periodic
/// fetch also recovers when the socket disconnects or the first read fails.
/// Requests are serialized and wakeups coalesced instead of accumulating a
/// queue of stale requests on a slow network.
Stream<T> resilientPoll<T>({
  required Future<T> Function() fetch,
  required Stream<void> Function() changes,
  required Duration interval,
}) {
  late StreamController<T> controller;
  StreamSubscription<void>? subscription;
  Timer? timer;
  var cancelled = false;
  var fetching = false;
  var dirty = false;
  var hasData = false;

  Future<void> refresh() async {
    if (cancelled) return;
    if (fetching) {
      dirty = true;
      return;
    }
    fetching = true;
    try {
      final value = await fetch();
      if (!cancelled) {
        hasData = true;
        controller.add(value);
      }
    } catch (error, stack) {
      // Surface first-load failures but retain known data during reconnects.
      // The periodic retry stays active even after an error event.
      if (!cancelled && !hasData) controller.addError(error, stack);
    } finally {
      fetching = false;
      if (!cancelled && dirty) {
        dirty = false;
        unawaited(refresh());
      }
    }
  }

  controller = StreamController<T>(
    onListen: () {
      try {
        subscription = changes().listen(
          (_) => unawaited(refresh()),
          onError: (_) {},
        );
      } catch (_) {
        // Even if opening the socket fails, polling is still available.
      }
      timer = Timer.periodic(interval, (_) => unawaited(refresh()));
      unawaited(refresh());
    },
    onCancel: () async {
      cancelled = true;
      timer?.cancel();
      await subscription?.cancel();
    },
  );
  return controller.stream;
}
