import 'package:supabase_flutter/supabase_flutter.dart' show User;

class Profile {
  const Profile({
    required this.id,
    required this.fullName,
    this.phone,
    this.email,
    this.avatarUrl,
    this.isSuspended = false,
    this.deletedAt,
    this.createdAt,
  });

  final String id;
  final String fullName;
  final String? phone;
  final String? email;
  final String? avatarUrl;
  final bool isSuspended;
  final DateTime? deletedAt;
  final DateTime? createdAt;

  bool get isDeleted => deletedAt != null;

  String get displayName =>
      fullName.trim().isEmpty ? 'SLIDE user' : fullName.trim();

  factory Profile.fromJson(Map<String, dynamic> json) => Profile(
        id: json['id'] as String,
        fullName: (json['full_name'] as String?) ?? '',
        phone: json['phone'] as String?,
        email: json['email'] as String?,
        avatarUrl: json['avatar_url'] as String?,
        isSuspended: (json['is_suspended'] as bool?) ?? false,
        deletedAt: DateTime.tryParse((json['deleted_at'] as String?) ?? ''),
        createdAt: DateTime.tryParse((json['created_at'] as String?) ?? ''),
      );

  /// Fallback used before the profile row has been fetched.
  factory Profile.fromAuthUser(User user) => Profile(
        id: user.id,
        fullName: (user.userMetadata?['full_name'] as String?) ??
            (user.userMetadata?['name'] as String?) ??
            '',
        phone: user.phone,
        email: user.email,
      );

  Profile copyWith({
    String? fullName,
    String? phone,
    String? avatarUrl,
  }) =>
      Profile(
        id: id,
        fullName: fullName ?? this.fullName,
        phone: phone ?? this.phone,
        email: email,
        avatarUrl: avatarUrl ?? this.avatarUrl,
        isSuspended: isSuspended,
        deletedAt: deletedAt,
        createdAt: createdAt,
      );

  Map<String, dynamic> toUpdate() => {
        'full_name': fullName,
        'phone': phone,
        'avatar_url': avatarUrl,
      };
}
