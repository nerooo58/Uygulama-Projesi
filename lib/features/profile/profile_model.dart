import 'package:cloud_firestore/cloud_firestore.dart';

class ProfileAvatarCatalog {
  const ProfileAvatarCatalog._();

  static const characters = <String>[
    'astronaut',
    'fox',
    'cat',
    'robot',
    'owl',
    'alien',
  ];
  static const backgrounds = <String>[
    'violet',
    'cyan',
    'pink',
    'sunset',
    'ocean',
    'graphite',
  ];
  static const patterns = <String>['solid', 'diagonal', 'dots', 'rings'];
  static const badges = <String>[
    'none',
    'spark',
    'star',
    'bolt',
    'crown',
    'moon',
  ];

  static const defaultCharacter = 'astronaut';
  static const defaultBackground = 'violet';
  static const defaultPattern = 'solid';
  static const defaultBadge = 'none';

  static bool containsSelection({
    required String character,
    required String background,
    required String pattern,
    required String badge,
  }) =>
      characters.contains(character) &&
      backgrounds.contains(background) &&
      patterns.contains(pattern) &&
      badges.contains(badge);
}

class ProfileUsernamePolicy {
  const ProfileUsernamePolicy._();

  static const reserved = <String>{
    'admin',
    'api',
    'enano',
    'help',
    'info',
    'moderator',
    'null',
    'root',
    'settings',
    'support',
    'undefined',
  };

  static String? normalize(String? input) {
    final username = (input ?? '')
        .trim()
        .replaceFirst(RegExp(r'^@'), '')
        .toLowerCase();
    return username.isEmpty ? null : username;
  }

  static bool isValid(String? username) =>
      username != null &&
      RegExp(r'^[a-z0-9][a-z0-9._]{1,22}[a-z0-9]$').hasMatch(username) &&
      !reserved.contains(username);
}

class ProfileRecord {
  const ProfileRecord({
    required this.uid,
    required this.displayName,
    this.username,
    this.bio = '',
    this.avatarCharacter = ProfileAvatarCatalog.defaultCharacter,
    this.avatarBackground = ProfileAvatarCatalog.defaultBackground,
    this.avatarPattern = ProfileAvatarCatalog.defaultPattern,
    this.profileBadge = ProfileAvatarCatalog.defaultBadge,
    this.usernameChangedAt,
  });

  final String uid;
  final String displayName;
  final String? username;
  final String bio;
  final String avatarCharacter;
  final String avatarBackground;
  final String avatarPattern;
  final String profileBadge;
  final DateTime? usernameChangedAt;

  static ProfileRecord? fromSnapshot(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    if (!snapshot.exists) return null;
    final data = snapshot.data();
    if (data == null) return null;

    return fromData(snapshot.id, data);
  }

  static ProfileRecord fromData(
    String uid,
    Map<String, dynamic> data,
  ) => ProfileRecord(
    uid: uid,
    displayName: data['displayName'] as String? ?? '',
    username: data['username'] as String?,
    bio: data['bio'] as String? ?? '',
    avatarCharacter:
        data['avatarCharacter'] as String? ??
        ProfileAvatarCatalog.defaultCharacter,
    avatarBackground:
        data['avatarBackground'] as String? ??
        ProfileAvatarCatalog.defaultBackground,
    avatarPattern:
        data['avatarPattern'] as String? ?? ProfileAvatarCatalog.defaultPattern,
    profileBadge:
        data['profileBadge'] as String? ?? ProfileAvatarCatalog.defaultBadge,
    usernameChangedAt: _dateTimeFrom(data['usernameChangedAt']),
  );

  static DateTime? _dateTimeFrom(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return null;
  }
}

abstract interface class ProfileDataSource {
  Stream<ProfileRecord?> watchProfile(String uid);
  Future<ProfileRecord?> getProfile(String uid);
  Future<void> saveProfile({
    required String uid,
    required String displayName,
    required String bio,
    required String? username,
    required String avatarCharacter,
    required String avatarBackground,
    required String avatarPattern,
    required String profileBadge,
  });
  Future<PrivateProfileSettings> getOrCreatePrivateSettings({
    required String uid,
    required String email,
  });
  Future<void> setProfileVisibility({
    required String uid,
    required String email,
    required bool isPublic,
  });
}

class PrivateProfileSettings {
  const PrivateProfileSettings({required this.email, required this.isPublic});

  final String email;
  final bool isPublic;

  static PrivateProfileSettings fromData(Map<String, dynamic> data) =>
      PrivateProfileSettings(
        email: data['email'] as String? ?? '',
        isPublic: data['profileVisibility'] == 'public',
      );
}
