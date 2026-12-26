import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class ExternalLinkOpenResult {
  const ExternalLinkOpenResult({
    required this.opened,
    this.errorMessage,
  });

  const ExternalLinkOpenResult.success()
    : opened = true,
      errorMessage = null;

  final bool opened;
  final String? errorMessage;
}

abstract final class ExternalLinkLauncher {
  static const MethodChannel _channel = MethodChannel(
    'com.nerooo58.mobileapp/external_links',
  );

  /// Only `http://` and `https://` links with a valid host are allowed.
  static Uri? parseSafeWebUri(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) {
      return null;
    }
    final uri = Uri.tryParse(trimmed);
    if (uri == null) {
      return null;
    }
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') {
      return null;
    }
    if (!uri.hasAuthority || uri.host.trim().isEmpty) {
      return null;
    }
    return uri;
  }

  static Future<ExternalLinkOpenResult> openUrl(
    String rawUrl, {
    MethodChannel? channelOverride,
  }) async {
    final safeUri = parseSafeWebUri(rawUrl);
    if (safeUri == null) {
      return const ExternalLinkOpenResult(
        opened: false,
        errorMessage: 'Yalnızca geçerli http:// veya https:// bağlantıları açılabilir.',
      );
    }

    final channel = channelOverride ?? _channel;
    try {
      final result = await channel.invokeMethod<bool>(
        'openExternalUrl',
        <String, Object?>{'url': safeUri.toString()},
      );
      if (result == true) {
        return const ExternalLinkOpenResult.success();
      }
      return const ExternalLinkOpenResult(
        opened: false,
        errorMessage: 'Bağlantı harici tarayıcıda açılamadı.',
      );
    } on PlatformException catch (error) {
      final message = error.message?.trim();
      return ExternalLinkOpenResult(
        opened: false,
        errorMessage: (message != null && message.isNotEmpty)
            ? '$message (Kod: ${error.code})'
            : 'Bağlantı harici tarayıcıda açılamadı (Kod: ${error.code}).',
      );
    } on MissingPluginException {
      return const ExternalLinkOpenResult(
        opened: false,
        errorMessage: 'Bağlantı açma bu platformda desteklenmiyor.',
      );
    } catch (_) {
      return const ExternalLinkOpenResult(
        opened: false,
        errorMessage: 'Bağlantı açılırken beklenmeyen bir hata oluştu.',
      );
    }
  }

  static Future<void> openUrlWithFeedback(
    BuildContext context,
    String rawUrl, {
    MethodChannel? channelOverride,
  }) async {
    final result = await openUrl(rawUrl, channelOverride: channelOverride);
    if (!result.opened && context.mounted) {
      final messenger = ScaffoldMessenger.maybeOf(context);
      if (messenger != null) {
        messenger.hideCurrentSnackBar();
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              result.errorMessage ?? 'Bağlantı harici tarayıcıda açılamadı.',
            ),
          ),
        );
      }
    }
  }
}
