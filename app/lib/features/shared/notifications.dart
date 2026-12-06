import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/models/misc.dart';
import '../../../core/supabase/supabase_providers.dart';
import '../../../core/utils/failures.dart';

class NotificationsRepository {
  NotificationsRepository(this._client);

  final SupabaseClient _client;

  String get _uid => _client.auth.currentUser!.id;

  Future<List<NotificationItem>> fetch({int limit = 50}) async {
    try {
      final rows = await _client
          .from('notifications')
          .select()
          .eq('user_id', _uid)
          .order('created_at', ascending: false)
          .limit(limit);
      return rows.map(NotificationItem.fromJson).toList();
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Future<void> markAllRead() async {
    try {
      await _client
          .from('notifications')
          .update({'read_at': DateTime.now().toUtc().toIso8601String()})
          .eq('user_id', _uid)
          .isFilter('read_at', null);
    } catch (e) {
      throw AppFailure.from(e);
    }
  }

  Stream<void> changes() {
    return _client
        .from('notifications')
        .stream(primaryKey: ['id'])
        .eq('user_id', _uid)
        .map((_) {});
  }
}

final notificationsRepositoryProvider =
    Provider<NotificationsRepository>((ref) {
  return NotificationsRepository(ref.watch(supabaseProvider));
});

final notificationsProvider =
    StreamProvider<List<NotificationItem>>((ref) async* {
  final user = ref.watch(currentUserProvider);
  if (user == null) {
    yield const [];
    return;
  }
  final repo = ref.watch(notificationsRepositoryProvider);
  yield await repo.fetch();
  await for (final _ in repo.changes()) {
    try {
      yield await repo.fetch();
    } catch (_) {
      // Keep the last list while the connection recovers.
    }
  }
});

final unreadNotificationCountProvider = Provider<int>((ref) {
  final items = ref.watch(notificationsProvider).valueOrNull ?? const [];
  return items.where((n) => n.isUnread).length;
});
