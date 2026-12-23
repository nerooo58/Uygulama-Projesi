import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uygulama_projesi/features/profile/profile_model.dart';

void main() {
  group('PrivateProfileSettings', () {
    test('defaults missing visibility to private', () {
      final settings = PrivateProfileSettings.fromData(const {
        'email': 'owner@example.com',
      });
      expect(settings.email, 'owner@example.com');
      expect(settings.isPublic, isFalse);
    });

    test('recognizes public visibility only when explicitly set', () {
      expect(
        PrivateProfileSettings.fromData(const {
          'profileVisibility': 'public',
        }).isPublic,
        isTrue,
      );
      expect(
        PrivateProfileSettings.fromData(const {
          'profileVisibility': 'unexpected',
        }).isPublic,
        isFalse,
      );
    });
  });

  test('parses optional profile data without inventing user values', () {
    final profile = ProfileRecord.fromData('uid-1', {
      'displayName': 'Ada',
      'username': 'ada',
      'bio': 'Hello',
      'usernameChangedAt': Timestamp.fromDate(DateTime.utc(2026, 1, 1)),
    });

    expect(profile.uid, 'uid-1');
    expect(profile.displayName, 'Ada');
    expect(profile.avatarPath, isNull);
    expect(profile.coverPath, isNull);
    expect(profile.usernameChangedAt?.toUtc(), DateTime.utc(2026, 1, 1));
  });
}
