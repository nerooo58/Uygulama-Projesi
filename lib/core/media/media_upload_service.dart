import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

import 'cloudinary_config.dart';

enum PhotoPickSource { gallery, camera }

class PickedPhotoData {
  const PickedPhotoData({
    required this.bytes,
    required this.filename,
    required this.extension,
  });

  final Uint8List bytes;
  final String filename;
  final String extension;

  int get sizeBytes => bytes.length;
}

class MediaUploadException implements Exception {
  const MediaUploadException(this.message, {this.code});

  final String message;
  final String? code;

  String get diagnosticMessage {
    final trimmedCode = code?.trim();
    if (trimmedCode == null || trimmedCode.isEmpty) {
      return message;
    }
    if (message.contains('(Kod:')) {
      return message;
    }
    return '$message (Kod: $trimmedCode)';
  }

  @override
  String toString() => diagnosticMessage;
}

abstract interface class MediaUploadDataSource {
  bool get isConfigured;

  Future<PickedPhotoData?> pickPhoto(PhotoPickSource source);

  Future<String> uploadPhoto({
    required PickedPhotoData photo,
    required String folder,
  });

  Future<String?> pickAndUploadPhoto({
    required PhotoPickSource source,
    required String folder,
  });
}

class MediaUploadService implements MediaUploadDataSource {
  MediaUploadService({
    http.Client? httpClient,
    ImagePicker? picker,
    Future<PickedPhotoData?> Function(PhotoPickSource source)? pickerOverride,
    String? cloudNameOverride,
    String? uploadPresetOverride,
  }) : _httpClient = httpClient ?? http.Client(),
       _picker = picker,
       _pickerOverride = pickerOverride,
       _cloudName = cloudNameOverride ?? CloudinaryConfig.cloudName,
       _uploadPreset = uploadPresetOverride ?? CloudinaryConfig.uploadPreset;

  static const int maxFileSizeBytes = 5 * 1024 * 1024;
  static const double maxImageDimension = 1600;
  static const int imageQuality = 82;
  static const Set<String> allowedExtensions = <String>{
    'jpg',
    'jpeg',
    'png',
    'webp',
  };

  final http.Client _httpClient;
  final ImagePicker? _picker;
  final Future<PickedPhotoData?> Function(PhotoPickSource source)?
  _pickerOverride;
  final String _cloudName;
  final String _uploadPreset;

  @override
  bool get isConfigured => CloudinaryConfig.hasValidConfig(
    cloudName: _cloudName,
    uploadPreset: _uploadPreset,
  );

  static String? extractAllowedExtension({
    required String filename,
    String? mimeType,
  }) {
    final cleanName = filename.trim().toLowerCase();
    final dotIndex = cleanName.lastIndexOf('.');
    if (dotIndex != -1 && dotIndex < cleanName.length - 1) {
      final ext = cleanName.substring(dotIndex + 1);
      if (allowedExtensions.contains(ext)) {
        return ext;
      }
      return null;
    }
    final cleanMime = mimeType?.trim().toLowerCase() ?? '';
    return switch (cleanMime) {
      'image/jpeg' || 'image/jpg' => 'jpg',
      'image/png' => 'png',
      'image/webp' => 'webp',
      _ => null,
    };
  }

  static void validatePhoto(PickedPhotoData photo) {
    final ext = photo.extension.trim().toLowerCase();
    if (!allowedExtensions.contains(ext)) {
      throw const MediaUploadException(
        'Yalnızca JPG, JPEG, PNG veya WEBP fotoğraf seçebilirsiniz.',
        code: 'unsupported-format',
      );
    }
    if (photo.bytes.isEmpty) {
      throw const MediaUploadException(
        'Seçilen fotoğraf okunamadı.',
        code: 'empty-file',
      );
    }
    if (photo.bytes.length > maxFileSizeBytes) {
      throw const MediaUploadException(
        'Fotoğraf boyutu en fazla 5 MB olabilir.',
        code: 'file-too-large',
      );
    }
  }

  static String formatSizeLabel(int byteCount) {
    if (byteCount >= 1024 * 1024) {
      final mb = byteCount / (1024 * 1024);
      return '${mb.toStringAsFixed(1)} MB';
    }
    final kb = (byteCount / 1024).ceil();
    return '$kb KB';
  }

  @override
  Future<PickedPhotoData?> pickPhoto(PhotoPickSource source) async {
    final override = _pickerOverride;
    if (override != null) {
      final picked = await override(source);
      if (picked != null) {
        validatePhoto(picked);
      }
      return picked;
    }

    final picker = _picker ?? ImagePicker();
    final XFile? file = await picker.pickImage(
      source: source == PhotoPickSource.camera
          ? ImageSource.camera
          : ImageSource.gallery,
      maxWidth: maxImageDimension,
      maxHeight: maxImageDimension,
      imageQuality: imageQuality,
    );
    if (file == null) return null;

    final name = file.name.trim().isNotEmpty ? file.name.trim() : 'photo.jpg';
    final ext = extractAllowedExtension(
      filename: name,
      mimeType: file.mimeType,
    );
    if (ext == null) {
      throw const MediaUploadException(
        'Yalnızca JPG, JPEG, PNG veya WEBP fotoğraf seçebilirsiniz.',
        code: 'unsupported-format',
      );
    }

    final bytes = await file.readAsBytes();
    final data = PickedPhotoData(bytes: bytes, filename: name, extension: ext);
    validatePhoto(data);
    return data;
  }

  @override
  Future<String> uploadPhoto({
    required PickedPhotoData photo,
    required String folder,
  }) async {
    if (!isConfigured) {
      throw const MediaUploadException(
        CloudinaryConfig.notConfiguredMessage,
        code: 'cloudinary-not-configured',
      );
    }
    validatePhoto(photo);

    final safeFilename = photo.filename.trim().isEmpty
        ? 'upload.${photo.extension}'
        : photo.filename.trim();
    final request =
        http.MultipartRequest('POST', CloudinaryConfig.uploadUriFor(_cloudName))
          ..fields['upload_preset'] = _uploadPreset.trim()
          ..fields['folder'] = folder.trim()
          ..files.add(
            http.MultipartFile.fromBytes(
              'file',
              photo.bytes,
              filename: safeFilename,
            ),
          );

    try {
      final streamed = await _httpClient
          .send(request)
          .timeout(const Duration(seconds: 25));
      final body = await streamed.stream.bytesToString();
      if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
        String serverMsg = '';
        try {
          final parsed = jsonDecode(body);
          if (parsed is Map && parsed['error'] is Map) {
            final errMap = parsed['error'] as Map;
            final rawMsg = errMap['message'];
            if (rawMsg is String && rawMsg.trim().isNotEmpty) {
              serverMsg = rawMsg.trim();
            }
          }
        } catch (_) {}
        throw MediaUploadException(
          serverMsg.isEmpty
              ? 'Fotoğraf yüklenemedi (HTTP ${streamed.statusCode}).'
              : 'Fotoğraf yüklenemedi: $serverMsg',
          code: 'http-${streamed.statusCode}',
        );
      }

      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        throw const MediaUploadException(
          'Fotoğraf servisinden geçersiz yanıt alındı.',
          code: 'invalid-response',
        );
      }
      final secureUrl = decoded['secure_url'] as String?;
      if (!CloudinaryConfig.isValidCloudinaryUrl(secureUrl)) {
        throw const MediaUploadException(
          'Yüklenen fotoğraf adresi doğrulanamadı.',
          code: 'invalid-url',
        );
      }
      return secureUrl!.trim();
    } on MediaUploadException {
      rethrow;
    } catch (_) {
      throw const MediaUploadException(
        'Fotoğraf yüklenirken bağlantı hatası oluştu.',
        code: 'network-error',
      );
    }
  }

  @override
  Future<String?> pickAndUploadPhoto({
    required PhotoPickSource source,
    required String folder,
  }) async {
    if (!isConfigured) {
      throw const MediaUploadException(
        CloudinaryConfig.notConfiguredMessage,
        code: 'cloudinary-not-configured',
      );
    }
    final picked = await pickPhoto(source);
    if (picked == null) return null;
    return uploadPhoto(photo: picked, folder: folder);
  }
}
