import 'package:cloud_firestore/cloud_firestore.dart';

class ProfileRecord {
  const ProfileRecord({
    required this.uid,
    required this.displayName,
    this.username,
    this.bio = '',
    this.avatarPath,
    this.coverPath,
    this.usernameChangedAt,
  });

  final String uid;
  final String displayName;
  final String? username;
  final String bio;
  final String? avatarPath;
  final String? coverPath;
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
        avatarPath: data['avatarPath'] as String?,
        coverPath: data['coverPath'] as String?,
        usernameChangedAt: _dateTimeFrom(data['usernameChangedAt']),
      );

  static DateTime? _dateTimeFrom(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return null;
  }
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
