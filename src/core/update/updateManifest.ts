export interface UpdateManifest {
  packageName: string;
  version: string;
  versionCode: number;
  minimumSupportedVersionCode: number;
  apkUrl: string;
  sha256: string;
  releaseNotes: string;
}

const SHA256_REGEX = /^[a-fA-F0-9]{64}$/;

export function parseUpdateManifest(json: Record<string, unknown>): UpdateManifest {
  const packageName = json.packageName;
  const version = json.version;
  const versionCode = json.versionCode;
  const minimumCode = json.minimumSupportedVersionCode;
  const apkUrlValue = json.apkUrl;
  const sha256Value = json.sha256;
  const releaseNotesValue = json.releaseNotes;

  if (typeof packageName !== 'string' || packageName.length === 0) {
    throw new Error('packageName alanı eksik veya geçersiz.');
  }
  if (typeof version !== 'string' || version.length === 0) {
    throw new Error('version alanı eksik veya geçersiz.');
  }
  if (typeof versionCode !== 'number' || !Number.isInteger(versionCode) || versionCode < 1) {
    throw new Error('versionCode pozitif bir tam sayı olmalıdır.');
  }
  if (
    typeof minimumCode !== 'number' ||
    !Number.isInteger(minimumCode) ||
    minimumCode < 1 ||
    minimumCode > versionCode
  ) {
    throw new Error(
      'minimumSupportedVersionCode, 1 ile versionCode arasında olmalıdır.',
    );
  }
  if (typeof apkUrlValue !== 'string') {
    throw new Error('apkUrl alanı eksik.');
  }
  let parsedUrl: URL;
  try {
    parsedUrl = new URL(apkUrlValue);
  } catch {
    throw new Error('APK bağlantısı geçerli bir HTTPS adresi olmalıdır.');
  }
  if (parsedUrl.protocol !== 'https:' || !parsedUrl.hostname) {
    throw new Error('APK bağlantısı geçerli bir HTTPS adresi olmalıdır.');
  }
  if (typeof sha256Value !== 'string' || !SHA256_REGEX.test(sha256Value)) {
    throw new Error('sha256, 64 karakterlik onaltılık değer olmalıdır.');
  }
  if (releaseNotesValue !== undefined && releaseNotesValue !== null && typeof releaseNotesValue !== 'string') {
    throw new Error('releaseNotes metin olmalıdır.');
  }

  return {
    packageName,
    version,
    versionCode,
    minimumSupportedVersionCode: minimumCode,
    apkUrl: parsedUrl.toString(),
    sha256: sha256Value.toLowerCase(),
    releaseNotes: typeof releaseNotesValue === 'string' ? releaseNotesValue : '',
  };
}

export function requiresMandatoryUpdate(
  manifest: UpdateManifest,
  installedVersionCode: number,
): boolean {
  return installedVersionCode < manifest.minimumSupportedVersionCode;
}

export function hasNewerVersion(
  manifest: UpdateManifest,
  installedVersionCode: number,
): boolean {
  return installedVersionCode < manifest.versionCode;
}
