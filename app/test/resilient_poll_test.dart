import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:slide/core/services/resilient_poll.dart';

void main() {
  test('a failed first request recovers on the next poll', () async {
    final changes = StreamController<void>.broadcast();
    var calls = 0;
    final stream = resilientPoll<int>(
      changes: () => changes.stream,
      interval: const Duration(milliseconds: 30),
      fetch: () async {
        if (++calls == 1) throw StateError('offline');
        return 42;
      },
    );
    final values = <int>[];
    final errors = <Object>[];
    final result = Completer<void>();
    final subscription = stream.listen((value) {
      values.add(value);
      if (!result.isCompleted) result.complete();
    }, onError: (Object e) => errors.add(e));
    addTearDown(() async {
      await subscription.cancel();
      await changes.close();
    });
    await result.future.timeout(const Duration(seconds: 3));
    expect(errors, hasLength(1));
    expect(values.first, 42);
  });

  test('slow requests never overlap and subscription cancel stops polling',
      () async {
    final changes = StreamController<void>.broadcast();
    final pending = Completer<int>();
    var calls = 0;
    final stream = resilientPoll<int>(
      changes: () => changes.stream,
      interval: const Duration(milliseconds: 20),
      fetch: () async {
        calls++;
        return pending.future;
      },
    );
    final subscription = stream.listen((_) {});
    addTearDown(() async {
      await subscription.cancel();
      await changes.close();
    });
    for (var i = 0; i < 20; i++) {
      changes.add(null);
    }
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(calls, 1);
    await subscription.cancel();
    pending.complete(1);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(calls, 1);
  });
}
