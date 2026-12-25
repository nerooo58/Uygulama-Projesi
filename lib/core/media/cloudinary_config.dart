/// Cloudinary configuration sourced exclusively from compile-time `--dart-define` values.
///
/// No API secret is ever stored or embedded in the client APK.
abstract final class CloudinaryConfig {
  static const String cloudName = String.fromEnvironment(
    'CLOUDINARY_CLOUD_NAME',
  );
  static const String uploadPreset = String.fromEnvironment(
    'CLOUDINARY_UPLOAD_PRESET',
  );

  static const String chatFolder = 'enano/chat_24h';
  static const String profileFolder = 'enano/profiles';
  static const String notConfiguredMessage =
      'Fotoğraf servisi henüz yapılandırılmadı.';
  static const int maxUrlLength = 512;

  static bool get isConfigured =>
      hasValidConfig(cloudName: cloudName, uploadPreset: uploadPreset);

  static bool hasValidConfig({
    required String cloudName,
    required String uploadPreset,
  }) => cloudName.trim().isNotEmpty && uploadPreset.trim().isNotEmpty;

  static Uri uploadUriFor(String resolvedCloudName) => Uri.https(
    'api.cloudinary.com',
    '/v1_1/${resolvedCloudName.trim()}/image/upload',
  );

  static bool isValidCloudinaryUrl(String? rawUrl) {
    final trimmed = rawUrl?.trim() ?? '';
    if (trimmed.isEmpty || trimmed.length > maxUrlLength) {
      return false;
    }
    if (!trimmed.startsWith('https://res.cloudinary.com/')) {
      return false;
    }
    final uri = Uri.tryParse(trimmed);
    if (uri == null) return false;
    return uri.scheme == 'https' &&
        uri.host == 'res.cloudinary.com' &&
        uri.pathSegments.length >= 2 &&
        uri.pathSegments.every((segment) => segment.isNotEmpty);
  }
}
