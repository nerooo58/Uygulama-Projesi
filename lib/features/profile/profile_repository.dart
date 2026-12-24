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
  ) => _firestore.doc('usernameReservations/$username');

  @override
  Stream<ProfileRecord?> watchProfile(String uid) =>
      _profileReference(uid).snapshots().map(ProfileRecord.fromSnapshot);

  @override
  Future<ProfileRecord?> getProfile(String uid) async =>
      ProfileRecord.fromSnapshot(await _profileReference(uid).get());

  @override
  Future<void> saveProfile({
    required String uid,
    required String displayName,
    required String bio,
    required String? username,
    required String avatarCharacter,
    required String avatarBackground,
    required String avatarPattern,
    required String profileBadge,
  }) async {
    final cleanName = displayName.trim();
    final cleanBio = bio.trim();
    final cleanUsername = ProfileUsernamePolicy.normalize(username);
    if (cleanName.isEmpty || cleanName.length > 48) {
      throw ArgumentError('Görünen ad 1-48 karakter arasında olmalıdır.');
    }
    if (cleanBio.length > 160) {
      throw ArgumentError('Biyografi en fazla 160 karakter olabilir.');
    }
    if (cleanUsername != null &&
        !ProfileUsernamePolicy.isValid(cleanUsername)) {
      throw ArgumentError(
        'Kullanıcı adı 3-24 karakter olmalı; ayrılmış veya geçersiz ad kullanılamaz.',
      );
    }
    if (!ProfileAvatarCatalog.containsSelection(
      character: avatarCharacter,
      background: avatarBackground,
      pattern: avatarPattern,
      badge: profileBadge,
    )) {
      throw ArgumentError('Avatar seçimi desteklenmiyor.');
    }

    final profileReference = _profileReference(uid);
    final snapshot = await profileReference.get();
    final existing = snapshot.data() ?? const <String, dynamic>{};
    final currentUsername = existing['username'] as String?;
    if (currentUsername != null && cleanUsername == null) {
      throw ArgumentError('Kullanıcı adı kaldırılamaz; başka bir ad seçin.');
    }
    if (currentUsername != null &&
        !ProfileUsernamePolicy.isValid(currentUsername)) {
      throw StateError(
        'Kayıtlı kullanıcı adı biçimi güvenli biçimde değiştirilemiyor.',
      );
    }

    final usernameChanged =
        cleanUsername != null && cleanUsername != currentUsername;
    final fields = <String, Object?>{
      'displayName': cleanName,
      'bio': cleanBio,
      'avatarCharacter': avatarCharacter,
      'avatarBackground': avatarBackground,
      'avatarPattern': avatarPattern,
      'profileBadge': profileBadge,
      'updatedAt': FieldValue.serverTimestamp(),
    };
    if (cleanUsername != null) fields['username'] = cleanUsername;
    if (usernameChanged) {
      fields['usernameChangedAt'] = FieldValue.serverTimestamp();
    }

    final batch = _firestore.batch();
    if (snapshot.exists) {
      batch.update(profileReference, fields);
    } else {
      batch.set(profileReference, {
        'uid': uid,
        ...fields,
        'createdAt': FieldValue.serverTimestamp(),
      });
    }

    if (usernameChanged) {
      final reservation = _usernameReservationReference(cleanUsername);
      batch.set(reservation, {
        'uid': uid,
        'claimedAt': FieldValue.serverTimestamp(),
        'releasedAt': null,
        // Kept null during rollout for compatibility with existing reservations
        // written by the earlier callable implementation.
        'reusableAt': null,
      });
      if (currentUsername != null) {
        batch.update(_usernameReservationReference(currentUsername), {
          'releasedAt': FieldValue.serverTimestamp(),
        });
      }
    }

    await batch.commit();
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
        'profileVisibility': 'private',
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      return PrivateProfileSettings(email: cleanEmail, isPublic: false);
    }

    final data = snapshot.data() ?? const <String, dynamic>{};
    final storedEmail = data['email'] as String? ?? cleanEmail;
    if (storedEmail != cleanEmail) {
      await reference.update({
        'email': cleanEmail,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
    return PrivateProfileSettings.fromData({...data, 'email': cleanEmail});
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

    final reference = _privateReference(uid);
    final snapshot = await reference.get();
    final visibility = isPublic ? 'public' : 'private';
    if (snapshot.exists) {
      await reference.update({
        'email': cleanEmail,
        'profileVisibility': visibility,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } else {
      await reference.set({
        'uid': uid,
        'email': cleanEmail,
        'profileVisibility': visibility,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
  }
}
