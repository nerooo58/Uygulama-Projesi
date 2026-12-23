import 'dart:developer' as developer;
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/firestore/firestore_paths.dart';
import 'profile_model.dart';

enum ProfileImageKind { avatar, cover }

class ProfileRepository {
  ProfileRepository({
    FirebaseFirestore? firestore,
    FirebaseStorage? storage,
    FirebaseFunctions? functions,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _storage = storage ?? FirebaseStorage.instance,
       _functions =
           functions ?? FirebaseFunctions.instanceFor(region: 'europe-west3');

  final FirebaseFirestore _firestore;
  final FirebaseStorage _storage;
  final FirebaseFunctions _functions;

  DocumentReference<Map<String, dynamic>> _profileReference(String uid) =>
      _firestore.doc(FirestorePaths.publicProfile(uid));

  DocumentReference<Map<String, dynamic>> _privateReference(String uid) =>
      _firestore.doc(FirestorePaths.privateUser(uid));

  Stream<ProfileRecord?> watchProfile(String uid) =>
      _profileReference(uid).snapshots().map(ProfileRecord.fromSnapshot);

  Future<ProfileRecord?> getProfile(String uid) async =>
      ProfileRecord.fromSnapshot(await _profileReference(uid).get());

  Future<void> saveProfileFields({
    required String uid,
    required String displayName,
    required String bio,
  }) async {
    final cleanName = displayName.trim();
    final cleanBio = bio.trim();
    if (cleanName.isEmpty || cleanName.length > 48) {
      throw ArgumentError('Görünen ad 1-48 karakter arasında olmalıdır.');
    }
    if (cleanBio.length > 160) {
      throw ArgumentError('Biyografi en fazla 160 karakter olabilir.');
    }

    final reference = _profileReference(uid);
    final existing = await reference.get();
    final fields = <String, Object?>{
      'displayName': cleanName,
      'bio': cleanBio,
      'updatedAt': FieldValue.serverTimestamp(),
    };

    if (existing.exists) {
      await reference.update(fields);
    } else {
      await reference.set({
        'uid': uid,
        ...fields,
        'createdAt': FieldValue.serverTimestamp(),
      });
    }
  }

  Future<DateTime?> claimUsername(String rawUsername) async {
    final requested = rawUsername.trim().replaceFirst(RegExp(r'^@'), '');
    final callable = _functions.httpsCallable('claimUsername');
    final result = await callable.call<Map<String, dynamic>>({
      'username': requested,
    });
    final nextChangeAt = result.data['nextChangeAt'];
    if (nextChangeAt is String) return DateTime.tryParse(nextChangeAt);
    return null;
  }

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

  Future<void> uploadProfileImage({
    required String uid,
    required ProfileImageKind kind,
    required XFile image,
  }) async {
    final data = await image.readAsBytes();
    if (data.isEmpty) throw ArgumentError('Seçilen görsel boş.');

    final contentType = _contentTypeFor(image);
    if (contentType == null) {
      throw ArgumentError('JPEG, PNG veya WebP biçiminde bir görsel seçin.');
    }
    final maxBytes = kind == ProfileImageKind.avatar
        ? 5 * 1024 * 1024
        : 8 * 1024 * 1024;
    if (data.lengthInBytes > maxBytes) {
      final maxMiB = kind == ProfileImageKind.avatar ? 5 : 8;
      throw ArgumentError('Görsel boyutu $maxMiB MiB sınırını aşıyor.');
    }

    final assetType = kind == ProfileImageKind.avatar ? 'avatar' : 'cover';
    final field = kind == ProfileImageKind.avatar ? 'avatarPath' : 'coverPath';
    final newPath =
        'users/$uid/profile/$assetType/${DateTime.now().microsecondsSinceEpoch}';
    final reference = _storage.ref(newPath);
    final profileReference = _profileReference(uid);
    final profileSnapshot = await profileReference.get();
    if (!profileSnapshot.exists) {
      throw StateError(
        'Önce görünen adınızı kaydedin, ardından görsel yükleyin.',
      );
    }
    final oldPath = profileSnapshot.data()?[field] as String?;

    try {
      await reference.putData(data, SettableMetadata(contentType: contentType));
      await profileReference.update({
        field: newPath,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {
      try {
        await reference.delete();
      } on FirebaseException {
        // Best-effort cleanup; preserve the original upload/update failure.
      }
      rethrow;
    }

    if (oldPath != null && oldPath != newPath) {
      await _deleteStorageObjectBestEffort(oldPath);
    }
  }

  Future<void> removeProfileImage({
    required String uid,
    required ProfileImageKind kind,
  }) async {
    final field = kind == ProfileImageKind.avatar ? 'avatarPath' : 'coverPath';
    final reference = _profileReference(uid);
    final snapshot = await reference.get();
    final oldPath = snapshot.data()?[field] as String?;
    if (!snapshot.exists || oldPath == null || oldPath.isEmpty) return;

    await reference.update({
      field: FieldValue.delete(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    await _deleteStorageObjectBestEffort(oldPath);
  }

  Future<Uint8List?> loadImage(String path, {required int maxBytes}) async {
    try {
      return await _storage.ref(path).getData(maxBytes);
    } on FirebaseException {
      rethrow;
    }
  }

  Future<void> _deleteStorageObjectBestEffort(String path) async {
    try {
      await _storage.ref(path).delete();
    } catch (error, stackTrace) {
      developer.log(
        'Profile image cleanup failed after the profile change was saved.',
        name: 'enano.profile',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  String? _contentTypeFor(XFile image) {
    final supplied = image.mimeType?.toLowerCase();
    if (supplied == 'image/jpeg' ||
        supplied == 'image/png' ||
        supplied == 'image/webp') {
      return supplied;
    }

    final name = image.name.toLowerCase();
    if (name.endsWith('.jpg') || name.endsWith('.jpeg')) return 'image/jpeg';
    if (name.endsWith('.png')) return 'image/png';
    if (name.endsWith('.webp')) return 'image/webp';
    return null;
  }
}
