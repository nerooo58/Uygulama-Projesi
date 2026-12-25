import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/media/cloudinary_config.dart';

class ProfilePresetAvatar {
  const ProfilePresetAvatar({required this.key, required this.label});

  final String key;
  final String label;
}

class ProfilePresetBanner {
  const ProfilePresetBanner({
    required this.id,
    required this.label,
    required this.background,
    required this.pattern,
  });

  final String id;
  final String label;
  final String background;
  final String pattern;
}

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

  static const presetAvatars = <ProfilePresetAvatar>[
    ProfilePresetAvatar(key: 'astronaut', label: 'Astronot'),
    ProfilePresetAvatar(key: 'fox', label: 'Tilki'),
    ProfilePresetAvatar(key: 'cat', label: 'Kedi'),
    ProfilePresetAvatar(key: 'robot', label: 'Robot'),
  ];

  static const presetBanners = <ProfilePresetBanner>[
    ProfilePresetBanner(
      id: 'violet-solid',
      label: 'Mor',
      background: 'violet',
      pattern: 'solid',
    ),
    ProfilePresetBanner(
      id: 'cyan-diagonal',
      label: 'Turkuaz',
      background: 'cyan',
      pattern: 'diagonal',
    ),
    ProfilePresetBanner(
      id: 'pink-dots',
      label: 'Pembe',
      background: 'pink',
      pattern: 'dots',
    ),
    ProfilePresetBanner(
      id: 'ocean-rings',
      label: 'Okyanus',
      background: 'ocean',
      pattern: 'rings',
    ),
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

  static const cooldownDuration = Duration(hours: 48);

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

  static Duration remainingCooldown(
    DateTime? usernameChangedAt, {
    DateTime? now,
  }) {
    if (usernameChangedAt == null) return Duration.zero;
    final currentTime = now ?? DateTime.now();
    final remaining = usernameChangedAt
        .add(cooldownDuration)
        .difference(currentTime);
    return remaining.isNegative ? Duration.zero : remaining;
  }

  static bool isInCooldown(DateTime? usernameChangedAt, {DateTime? now}) =>
      remainingCooldown(usernameChangedAt, now: now) > Duration.zero;

  static String formatCooldown(Duration remaining) {
    if (remaining <= Duration.zero) {
      return 'Kullanıcı adı değiştirilebilir. Sunucu doğrulaması uygulanır.';
    }
    final hours = remaining.inHours;
    final minutes = remaining.inMinutes.remainder(60);
    final seconds = remaining.inSeconds.remainder(60);
    if (hours > 0) {
      return '${hours}s ${minutes}dk sonra tekrar değiştirilebilir';
    }
    if (minutes > 0) {
      return '${minutes}dk ${seconds}sn sonra tekrar değiştirilebilir';
    }
    return '${seconds}sn sonra tekrar değiştirilebilir';
  }
}

enum ProfileUsernameAction {
  unchanged,
  cannotRemove,
  invalid,
  locked,
  change,
}

class ProfileUsernameDecision {
  const ProfileUsernameDecision._({
    required this.action,
    this.normalizedUsername,
    this.previousUsername,
    this.remainingCooldown,
  });

  const ProfileUsernameDecision.unchanged()
    : this._(action: ProfileUsernameAction.unchanged);

  const ProfileUsernameDecision.cannotRemove()
    : this._(action: ProfileUsernameAction.cannotRemove);

  const ProfileUsernameDecision.invalid()
    : this._(action: ProfileUsernameAction.invalid);

  const ProfileUsernameDecision.locked(Duration remaining)
    : this._(
        action: ProfileUsernameAction.locked,
        remainingCooldown: remaining,
      );

  const ProfileUsernameDecision.change({
    required String normalizedUsername,
    required String? previousUsername,
  }) : this._(
         action: ProfileUsernameAction.change,
         normalizedUsername: normalizedUsername,
         previousUsername: previousUsername,
       );

  final ProfileUsernameAction action;
  final String? normalizedUsername;
  final String? previousUsername;
  final Duration? remainingCooldown;

  bool get shouldRunUsernameBatch => action == ProfileUsernameAction.change;
}

class ProfileSavePlan {
  const ProfileSavePlan({
    required this.detailsFields,
    required this.usernameDecision,
  });

  final Map<String, Object?> detailsFields;
  final ProfileUsernameDecision usernameDecision;

  bool get shouldRunUsernameBatch => usernameDecision.shouldRunUsernameBatch;

  static Map<String, Object?> buildDetailsFields({
    required String displayName,
    required String bio,
    required String avatarCharacter,
    required String avatarBackground,
    required String avatarPattern,
    required String profileBadge,
    String? photoUrl,
    String? bannerUrl,
    bool clearPhotoUrl = false,
    bool clearBannerUrl = false,
  }) {
    final cleanName = displayName.trim();
    final cleanBio = bio.trim();
    if (cleanName.isEmpty || cleanName.length > 48) {
      throw ArgumentError('Görünen ad 1-48 karakter arasında olmalıdır.');
    }
    if (cleanBio.length > 160) {
      throw ArgumentError('Biyografi en fazla 160 karakter olabilir.');
    }
    if (!ProfileAvatarCatalog.containsSelection(
      character: avatarCharacter,
      background: avatarBackground,
      pattern: avatarPattern,
      badge: profileBadge,
    )) {
      throw ArgumentError('Avatar seçimi desteklenmiyor.');
    }

    final cleanPhotoUrl = photoUrl?.trim();
    if (!clearPhotoUrl &&
        cleanPhotoUrl != null &&
        cleanPhotoUrl.isNotEmpty &&
        !CloudinaryConfig.isValidCloudinaryUrl(cleanPhotoUrl)) {
      throw ArgumentError('Geçerli bir profil fotoğrafı bağlantısı gerekli.');
    }
    final cleanBannerUrl = bannerUrl?.trim();
    if (!clearBannerUrl &&
        cleanBannerUrl != null &&
        cleanBannerUrl.isNotEmpty &&
        !CloudinaryConfig.isValidCloudinaryUrl(cleanBannerUrl)) {
      throw ArgumentError('Geçerli bir profil banner bağlantısı gerekli.');
    }

    return <String, Object?>{
      'displayName': cleanName,
      'bio': cleanBio,
      'avatarCharacter': avatarCharacter,
      'avatarBackground': avatarBackground,
      'avatarPattern': avatarPattern,
      'profileBadge': profileBadge,
      if (clearPhotoUrl)
        'photoUrl': null
      else if (cleanPhotoUrl != null && cleanPhotoUrl.isNotEmpty)
        'photoUrl': cleanPhotoUrl,
      if (clearBannerUrl)
        'bannerUrl': null
      else if (cleanBannerUrl != null && cleanBannerUrl.isNotEmpty)
        'bannerUrl': cleanBannerUrl,
    };
  }

  static ProfileUsernameDecision evaluateUsernameChange({
    required String? currentUsername,
    required String? requestedUsername,
    required DateTime? usernameChangedAt,
    DateTime? now,
  }) {
    final normalizedCurrent = ProfileUsernamePolicy.normalize(currentUsername);
    final normalizedRequested = ProfileUsernamePolicy.normalize(
      requestedUsername,
    );

    if (normalizedRequested == normalizedCurrent) {
      return const ProfileUsernameDecision.unchanged();
    }
    if (normalizedCurrent != null && normalizedRequested == null) {
      return const ProfileUsernameDecision.cannotRemove();
    }
    if (normalizedRequested != null &&
        !ProfileUsernamePolicy.isValid(normalizedRequested)) {
      return const ProfileUsernameDecision.invalid();
    }
    if (normalizedCurrent != null) {
      if (!ProfileUsernamePolicy.isValid(normalizedCurrent)) {
        return const ProfileUsernameDecision.invalid();
      }
      final remaining = ProfileUsernamePolicy.remainingCooldown(
        usernameChangedAt,
        now: now,
      );
      if (remaining > Duration.zero) {
        return ProfileUsernameDecision.locked(remaining);
      }
    }
    return ProfileUsernameDecision.change(
      normalizedUsername: normalizedRequested!,
      previousUsername: normalizedCurrent,
    );
  }

  static ProfileSavePlan create({
    required String displayName,
    required String bio,
    required String? currentUsername,
    required String? requestedUsername,
    required DateTime? usernameChangedAt,
    required String avatarCharacter,
    required String avatarBackground,
    required String avatarPattern,
    required String profileBadge,
    String? photoUrl,
    String? bannerUrl,
    bool clearPhotoUrl = false,
    bool clearBannerUrl = false,
    DateTime? now,
  }) => ProfileSavePlan(
    detailsFields: buildDetailsFields(
      displayName: displayName,
      bio: bio,
      avatarCharacter: avatarCharacter,
      avatarBackground: avatarBackground,
      avatarPattern: avatarPattern,
      profileBadge: profileBadge,
      photoUrl: photoUrl,
      bannerUrl: bannerUrl,
      clearPhotoUrl: clearPhotoUrl,
      clearBannerUrl: clearBannerUrl,
    ),
    usernameDecision: evaluateUsernameChange(
      currentUsername: currentUsername,
      requestedUsername: requestedUsername,
      usernameChangedAt: usernameChangedAt,
      now: now,
    ),
  );
}

class ProfileSaveResult {
  const ProfileSaveResult({
    required this.profileSaved,
    required this.usernameUpdated,
    required this.savedProfile,
    this.usernameLockedRemaining,
    this.usernameError,
  });

  final bool profileSaved;
  final bool usernameUpdated;
  final ProfileRecord savedProfile;
  final Duration? usernameLockedRemaining;
  final String? usernameError;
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
    this.photoUrl,
    this.bannerUrl,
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
  final String? photoUrl;
  final String? bannerUrl;
  final DateTime? usernameChangedAt;

  static ProfileRecord? fromSnapshot(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    if (!snapshot.exists) return null;
    final data = snapshot.data();
    if (data == null) return null;

    return fromData(snapshot.id, data);
  }

  static ProfileRecord fromData(String uid, Map<String, dynamic> data) =>
      ProfileRecord(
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
            data['avatarPattern'] as String? ??
            ProfileAvatarCatalog.defaultPattern,
        profileBadge:
            data['profileBadge'] as String? ??
            ProfileAvatarCatalog.defaultBadge,
        photoUrl: _optionalString(data['photoUrl']),
        bannerUrl: _optionalString(data['bannerUrl']),
        usernameChangedAt: _dateTimeFrom(data['usernameChangedAt']),
      );

  static String? _optionalString(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static DateTime? _dateTimeFrom(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return null;
  }
}

abstract interface class ProfileDataSource {
  Stream<ProfileRecord?> watchProfile(String uid);
  Future<ProfileRecord?> getProfile(String uid);
  Future<ProfileSaveResult> saveProfile({
    required String uid,
    required String displayName,
    required String bio,
    required String? username,
    required String avatarCharacter,
    required String avatarBackground,
    required String avatarPattern,
    required String profileBadge,
    String? photoUrl,
    String? bannerUrl,
    bool clearPhotoUrl = false,
    bool clearBannerUrl = false,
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

  static const defaultProfileVisibility = 'public';

  final String email;
  final bool isPublic;

  static PrivateProfileSettings fromData(Map<String, dynamic> data) {
    final rawVisibility = data['profileVisibility'];
    final isPublic = rawVisibility == null
        ? defaultProfileVisibility == 'public'
        : rawVisibility == 'public';
    return PrivateProfileSettings(
      email: data['email'] as String? ?? '',
      isPublic: isPublic,
    );
  }
}
