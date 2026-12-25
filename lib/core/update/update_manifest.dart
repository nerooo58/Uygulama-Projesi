class UpdateManifest {
  const UpdateManifest({
    required this.packageName,
    required this.version,
    required this.versionCode,
    required this.minimumSupportedVersionCode,
    required this.apkUrl,
    required this.sha256,
    required this.releaseNotes,
  });

  final String packageName;
  final String version;
  final int versionCode;
  final int minimumSupportedVersionCode;
  final Uri apkUrl;
  final String sha256;
  final String releaseNotes;

  factory UpdateManifest.fromJson(Map<String, dynamic> json) {
    final packageName = json['packageName'];
    final version = json['version'];
    final versionCode = json['versionCode'];
    final minimumCode = json['minimumSupportedVersionCode'];
    final apkUrlValue = json['apkUrl'];
    final sha256Value = json['sha256'];
    final releaseNotesValue = json['releaseNotes'];

    if (packageName is! String || packageName.isEmpty) {
      throw const FormatException('packageName alanı eksik veya geçersiz.');
    }
    if (version is! String || version.isEmpty) {
      throw const FormatException('version alanı eksik veya geçersiz.');
    }
    if (versionCode is! int || versionCode < 1) {
      throw const FormatException('versionCode pozitif bir tam sayı olmalıdır.');
    }
    if (minimumCode is! int || minimumCode < 1 || minimumCode > versionCode) {
      throw const FormatException(
        'minimumSupportedVersionCode, 1 ile versionCode arasında olmalıdır.',
      );
    }
    if (apkUrlValue is! String) {
      throw const FormatException('apkUrl alanı eksik.');
    }
    final apkUrl = Uri.tryParse(apkUrlValue);
    if (apkUrl == null || apkUrl.scheme != 'https' || apkUrl.host.isEmpty) {
      throw const FormatException('APK bağlantısı geçerli bir HTTPS adresi olmalıdır.');
    }
    if (sha256Value is! String || !RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(sha256Value)) {
      throw const FormatException('sha256, 64 karakterlik onaltılık değer olmalıdır.');
    }
    if (releaseNotesValue != null && releaseNotesValue is! String) {
      throw const FormatException('releaseNotes metin olmalıdır.');
    }

    return UpdateManifest(
      packageName: packageName,
      version: version,
      versionCode: versionCode,
      minimumSupportedVersionCode: minimumCode,
      apkUrl: apkUrl,
      sha256: sha256Value.toLowerCase(),
      releaseNotes: releaseNotesValue as String? ?? '',
    );
  }

  bool requiresMandatoryUpdate(int installedVersionCode) =>
      installedVersionCode < minimumSupportedVersionCode;

  bool hasNewerVersion(int installedVersionCode) =>
      installedVersionCode < versionCode;

  Map<String, dynamic> toJson() => {
    'packageName': packageName,
    'version': version,
    'versionCode': versionCode,
    'minimumSupportedVersionCode': minimumSupportedVersionCode,
    'apkUrl': apkUrl.toString(),
    'sha256': sha256,
    'releaseNotes': releaseNotes,
  };
}
