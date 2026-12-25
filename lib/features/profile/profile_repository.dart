import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/firestore/firestore_paths.dart';
import 'profile_model.dart';

class ProfileRepository implements ProfileDataSource {
  ProfileRepository({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  DocumentReference<Map<String, dynamic>> _profileReference(String uid) =>
      _firestore.doc(FirestorePaths.publicProfile(uid));

  DocumentReference<Map<String, dynamic>> _privateReference(String uid) =>
      _firestore.doc(FirestorePaths.privateUser(uid));

  DocumentReference<Map<String, dynamic>> _usernameReservationReference(
    String username,
  ) => _firestore.doc(FirestorePaths.usernameReservation(username));

  @override
  Stream<ProfileRecord?> watchProfile(String uid) =>
      _profileReference(uid).snapshots().map(ProfileRecord.fromSnapshot);

  @override
  Future<ProfileRecord?> getProfile(String uid) async =>
      ProfileRecord.fromSnapshot(await _profileReference(uid).get());

  /// Updates only displayName, bio, and allowed avatar/banner catalog keys.
  /// Never modifies username, usernameChangedAt, /usernameReservations, or
  /// legacy avatarPath/coverPath fields.
  Future<void> saveProfileDetails({
    required String uid,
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
  }) async {
    final detailsFields = ProfileSavePlan.buildDetailsFields(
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
    );
    final profileReference = _profileReference(uid);
    final snapshot = await profileReference.get();
    if (snapshot.exists) {
      final existing = snapshot.data() ?? const <String, dynamic>{};
      final hasVisibility =
          existing['profileVisibility'] == 'public' ||
          existing['profileVisibility'] == 'private';
      await profileReference.update({
        ...detailsFields,
        if (!hasVisibility) 'profileVisibility': await _currentVisibility(uid),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } else {
      await profileReference.set({
        'uid': uid,
        ...detailsFields,
        'profileVisibility': await _currentVisibility(uid),
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
  }

  /// Atomically claims [newUsername] (and releases [currentUsername] if set).
  /// Call only when the normalized username actually changed and cooldown ended.
  Future<void> changeUsername({
    required String uid,
    required String? currentUsername,
    required String newUsername,
  }) async {
    final cleanNew = ProfileUsernamePolicy.normalize(newUsername);
    final cleanCurrent = ProfileUsernamePolicy.normalize(currentUsername);
    if (cleanNew == null || !ProfileUsernamePolicy.isValid(cleanNew)) {
      throw ArgumentError(
        'Kullanıcı adı 3-24 karakter olmalı; ayrılmış veya geçersiz ad kullanılamaz.',
      );
    }
    if (cleanCurrent != null &&
        !ProfileUsernamePolicy.isValid(cleanCurrent)) {
      throw StateError(
        'Kayıtlı kullanıcı adı biçimi güvenli biçimde değiştirilemiyor.',
      );
    }
    if (cleanNew == cleanCurrent) return;

    final batch = _firestore.batch();
    batch.update(_profileReference(uid), {
      'username': cleanNew,
      'usernameChangedAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    batch.set(_usernameReservationReference(cleanNew), {
      'uid': uid,
      'claimedAt': FieldValue.serverTimestamp(),
      'releasedAt': null,
      // Kept null during rollout for compatibility with existing reservations
      // written by the earlier callable implementation.
      'reusableAt': null,
    });
    if (cleanCurrent != null) {
      batch.update(_usernameReservationReference(cleanCurrent), {
        'releasedAt': FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
  }

  @override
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
  }) async {
    final profileReference = _profileReference(uid);
    final snapshot = await profileReference.get();
    final existing = snapshot.data() ?? const <String, dynamic>{};
    final currentUsername = existing['username'] as String?;
    final currentChangedAt = _dateTimeFrom(existing['usernameChangedAt']);

    final plan = ProfileSavePlan.create(
      displayName: displayName,
      bio: bio,
      currentUsername: currentUsername,
      requestedUsername: username,
      usernameChangedAt: currentChangedAt,
      avatarCharacter: avatarCharacter,
      avatarBackground: avatarBackground,
      avatarPattern: avatarPattern,
      profileBadge: profileBadge,
      photoUrl: photoUrl,
      bannerUrl: bannerUrl,
      clearPhotoUrl: clearPhotoUrl,
      clearBannerUrl: clearBannerUrl,
    );

    final details = plan.detailsFields;
    final cleanName = details['displayName']! as String;
    final cleanBio = details['bio']! as String;
    final existingPhotoUrl = _optionalString(existing['photoUrl']);
    final existingBannerUrl = _optionalString(existing['bannerUrl']);
    final requestedPhotoUrl = _optionalString(photoUrl);
    final requestedBannerUrl = _optionalString(bannerUrl);
    final resolvedPhotoUrl = clearPhotoUrl
        ? null
        : (requestedPhotoUrl ?? existingPhotoUrl);
    final resolvedBannerUrl = clearBannerUrl
        ? null
        : (requestedBannerUrl ?? existingBannerUrl);

    if (!snapshot.exists) {
      if (plan.shouldRunUsernameBatch) {
        final nextUsername = plan.usernameDecision.normalizedUsername!;
        final visibility = await _currentVisibility(uid);
        final batch = _firestore.batch();
        batch.set(profileReference, {
          'uid': uid,
          ...details,
          'username': nextUsername,
          'usernameChangedAt': FieldValue.serverTimestamp(),
          'profileVisibility': visibility,
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
        batch.set(_usernameReservationReference(nextUsername), {
          'uid': uid,
          'claimedAt': FieldValue.serverTimestamp(),
          'releasedAt': null,
          'reusableAt': null,
        });
        await batch.commit();

        return ProfileSaveResult(
          profileSaved: true,
          usernameUpdated: true,
          savedProfile: ProfileRecord(
            uid: uid,
            displayName: cleanName,
            username: nextUsername,
            bio: cleanBio,
            avatarCharacter: avatarCharacter,
            avatarBackground: avatarBackground,
            avatarPattern: avatarPattern,
            profileBadge: profileBadge,
            photoUrl: resolvedPhotoUrl,
            bannerUrl: resolvedBannerUrl,
            usernameChangedAt: DateTime.now(),
          ),
        );
      }

      if (plan.usernameDecision.action == ProfileUsernameAction.invalid) {
        throw ArgumentError(
          'Kullanıcı adı 3-24 karakter olmalı; ayrılmış veya geçersiz ad kullanılamaz.',
        );
      }

      final visibility = await _currentVisibility(uid);
      await profileReference.set({
        'uid': uid,
        ...details,
        'profileVisibility': visibility,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      return ProfileSaveResult(
        profileSaved: true,
        usernameUpdated: false,
        savedProfile: ProfileRecord(
          uid: uid,
          displayName: cleanName,
          bio: cleanBio,
          avatarCharacter: avatarCharacter,
          avatarBackground: avatarBackground,
          avatarPattern: avatarPattern,
          profileBadge: profileBadge,
          photoUrl: resolvedPhotoUrl,
          bannerUrl: resolvedBannerUrl,
        ),
      );
    }

    // Existing profile: update details FIRST without touching username,
    // usernameChangedAt, /usernameReservations, or legacy path fields.
    final hasVisibility =
        existing['profileVisibility'] == 'public' ||
        existing['profileVisibility'] == 'private';
    await profileReference.update({
      ...details,
      if (!hasVisibility) 'profileVisibility': await _currentVisibility(uid),
      'updatedAt': FieldValue.serverTimestamp(),
    });

    final baseSavedProfile = ProfileRecord(
      uid: uid,
      displayName: cleanName,
      username: currentUsername,
      bio: cleanBio,
      avatarCharacter: avatarCharacter,
      avatarBackground: avatarBackground,
      avatarPattern: avatarPattern,
      profileBadge: profileBadge,
      photoUrl: resolvedPhotoUrl,
      bannerUrl: resolvedBannerUrl,
      usernameChangedAt: currentChangedAt,
    );

    switch (plan.usernameDecision.action) {
      case ProfileUsernameAction.unchanged:
        return ProfileSaveResult(
          profileSaved: true,
          usernameUpdated: false,
          savedProfile: baseSavedProfile,
        );
      case ProfileUsernameAction.locked:
        final remaining =
            plan.usernameDecision.remainingCooldown ?? Duration.zero;
        return ProfileSaveResult(
          profileSaved: true,
          usernameUpdated: false,
          savedProfile: baseSavedProfile,
          usernameLockedRemaining: remaining,
          usernameError:
              'Kullanıcı adı kilitli (${ProfileUsernamePolicy.formatCooldown(remaining)}). Diğer profil bilgileriniz kaydedildi.',
        );
      case ProfileUsernameAction.cannotRemove:
        return ProfileSaveResult(
          profileSaved: true,
          usernameUpdated: false,
          savedProfile: baseSavedProfile,
          usernameError:
              'Kullanıcı adı kaldırılamaz. Diğer profil bilgileriniz kaydedildi.',
        );
      case ProfileUsernameAction.invalid:
        return ProfileSaveResult(
          profileSaved: true,
          usernameUpdated: false,
          savedProfile: baseSavedProfile,
          usernameError:
              'Kullanıcı adı geçersiz. Diğer profil bilgileriniz kaydedildi.',
        );
      case ProfileUsernameAction.change:
        final nextUsername = plan.usernameDecision.normalizedUsername!;
        try {
          await changeUsername(
            uid: uid,
            currentUsername: plan.usernameDecision.previousUsername,
            newUsername: nextUsername,
          );
          return ProfileSaveResult(
            profileSaved: true,
            usernameUpdated: true,
            savedProfile: ProfileRecord(
              uid: uid,
              displayName: cleanName,
              username: nextUsername,
              bio: cleanBio,
              avatarCharacter: avatarCharacter,
              avatarBackground: avatarBackground,
              avatarPattern: avatarPattern,
              profileBadge: profileBadge,
              photoUrl: resolvedPhotoUrl,
              bannerUrl: resolvedBannerUrl,
              usernameChangedAt: DateTime.now(),
            ),
          );
        } catch (error) {
          return ProfileSaveResult(
            profileSaved: true,
            usernameUpdated: false,
            savedProfile: baseSavedProfile,
            usernameError: _usernameErrorMessage(error),
          );
        }
    }
  }

  String? _optionalString(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  String _usernameErrorMessage(Object error) {
    if (error is FirebaseException) {
      if (error.code == 'permission-denied') {
        return 'Kullanıcı adı alınmış olabilir veya son değişiklikten bu yana 48 saat geçmemiş olabilir. Diğer profil bilgileriniz kaydedildi.';
      }
      if (error.code == 'unavailable' || error.code == 'deadline-exceeded') {
        return 'Ağ bağlantısı kurulamadı. Kullanıcı adı güncellenemedi ancak diğer profil bilgileriniz kaydedildi.';
      }
      return error.message ??
          'Kullanıcı adı güncellenemedi. Diğer profil bilgileriniz kaydedildi.';
    }
    if (error is StateError || error is ArgumentError) {
      return error
          .toString()
          .replaceFirst('Bad state: ', '')
          .replaceFirst('Invalid argument(s): ', '');
    }
    return 'Kullanıcı adı güncellenemedi. Diğer profil bilgileriniz kaydedildi.';
  }

  DateTime? _dateTimeFrom(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return null;
  }

  @override
  Future<PrivateProfileSettings> getOrCreatePrivateSettings({
    required String uid,
    required String email,
  }) async {
    final cleanEmail = email.trim();
    if (cleanEmail.isEmpty) {
      throw StateError('Doğrulanmış hesap e-postası bulunamadı.');
    }

    final reference = _privateReference(uid);
    final snapshot = await reference.get();
    if (!snapshot.exists) {
      await reference.set({
        'uid': uid,
        'email': cleanEmail,
        'profileVisibility': PrivateProfileSettings.defaultProfileVisibility,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      return PrivateProfileSettings(
        email: cleanEmail,
        isPublic: PrivateProfileSettings.defaultProfileVisibility == 'public',
      );
    }

    final data = snapshot.data() ?? const <String, dynamic>{};
    final storedEmail = data['email'] as String? ?? cleanEmail;
    final hasVisibility =
        data['profileVisibility'] == 'public' ||
        data['profileVisibility'] == 'private';
    if (storedEmail != cleanEmail || !hasVisibility) {
      await reference.update({
        'email': cleanEmail,
        if (!hasVisibility)
          'profileVisibility': PrivateProfileSettings.defaultProfileVisibility,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
    return PrivateProfileSettings.fromData({
      ...data,
      'email': cleanEmail,
      if (!hasVisibility)
        'profileVisibility': PrivateProfileSettings.defaultProfileVisibility,
    });
  }

  @override
  Future<void> setProfileVisibility({
    required String uid,
    required String email,
    required bool isPublic,
  }) async {
    final cleanEmail = email.trim();
    if (cleanEmail.isEmpty) {
      throw StateError('Doğrulanmış hesap e-postası bulunamadı.');
    }

    final privateReference = _privateReference(uid);
    final profileReference = _profileReference(uid);
    final snapshots = await Future.wait<DocumentSnapshot<Map<String, dynamic>>>(
      [privateReference.get(), profileReference.get()],
    );
    final privateSnapshot = snapshots[0];
    final profileSnapshot = snapshots[1];
    final visibility = isPublic ? 'public' : 'private';
    final batch = _firestore.batch();
    if (privateSnapshot.exists) {
      batch.update(privateReference, {
        'email': cleanEmail,
        'profileVisibility': visibility,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } else {
      batch.set(privateReference, {
        'uid': uid,
        'email': cleanEmail,
        'profileVisibility': visibility,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
    if (profileSnapshot.exists) {
      batch.update(profileReference, {
        'profileVisibility': visibility,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
  }

  Future<String> _currentVisibility(String uid) async {
    final privateSnapshot = await _privateReference(uid).get();
    final data = privateSnapshot.data();
    if (data?['profileVisibility'] == 'private') return 'private';
    return PrivateProfileSettings.defaultProfileVisibility;
  }
}
