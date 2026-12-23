import 'package:flutter_test/flutter_test.dart';
import 'package:uygulama_projesi/core/update/update_manifest.dart';

void main() {
  final valid = <String, dynamic>{
    'packageName': 'com.nerooo58.mobileapp',
    'version': '0.1.0',
    'versionCode': 4,
    'minimumSupportedVersionCode': 3,
    'apkUrl': 'https://github.com/nerooo58/Uygulama-Projesi/releases/download/v0.1.0/app-release.apk',
    'sha256': List.filled(64, 'a').join(),
    'releaseNotes': 'İlk sürüm',
  };

  test('parses manifest and enforces minimum supported version', () {
    final manifest = UpdateManifest.fromJson(valid);
    expect(manifest.hasNewerVersion(2), isTrue);
    expect(manifest.requiresMandatoryUpdate(2), isTrue);
    expect(manifest.requiresMandatoryUpdate(3), isFalse);
  });

  test('rejects invalid hashes and non-HTTPS URLs', () {
    expect(
      () => UpdateManifest.fromJson({...valid, 'sha256': 'bad'}),
      throwsFormatException,
    );
    expect(
      () => UpdateManifest.fromJson({...valid, 'apkUrl': 'http://example.com/app.apk'}),
      throwsFormatException,
    );
  });

  test('rejects minimum version above latest version code', () {
    expect(
      () => UpdateManifest.fromJson({...valid, 'minimumSupportedVersionCode': 5}),
      throwsFormatException,
    );
  });
}
