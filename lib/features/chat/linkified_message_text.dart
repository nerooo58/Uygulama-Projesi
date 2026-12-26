import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../core/navigation/external_link_launcher.dart';
import '../../core/theme/premium_theme.dart';

typedef ExternalUrlOpener = Future<void> Function(
  BuildContext context,
  String url,
);

class LinkifiedTextSegment {
  const LinkifiedTextSegment({required this.text, this.url});

  final String text;
  final String? url;

  bool get isLink => url != null;
}

class LinkifiedMessageText extends StatefulWidget {
  const LinkifiedMessageText({
    required this.text,
    required this.style,
    this.linkColor = PremiumTheme.cyan,
    this.onOpenUrl,
    super.key,
  });

  final String text;
  final TextStyle style;
  final Color linkColor;
  final ExternalUrlOpener? onOpenUrl;

  static final RegExp _urlRegex = RegExp(
    r'https?://[^\s<>()\[\]{}"\x27]+',
    caseSensitive: false,
  );

  static List<LinkifiedTextSegment> parseSegments(String input) {
    if (input.isEmpty) {
      return const <LinkifiedTextSegment>[];
    }

    final segments = <LinkifiedTextSegment>[];
    var cursor = 0;

    for (final match in _urlRegex.allMatches(input)) {
      if (match.start > cursor) {
        segments.add(
          LinkifiedTextSegment(text: input.substring(cursor, match.start)),
        );
      }

      var rawUrl = match.group(0)!;
      var suffix = '';

      while (rawUrl.isNotEmpty) {
        final lastChar = rawUrl.substring(rawUrl.length - 1);
        final isTrailingPunctuation =
            lastChar == '.' ||
            lastChar == ',' ||
            lastChar == ';' ||
            lastChar == ':' ||
            lastChar == '!' ||
            lastChar == '?' ||
            lastChar == ')';
        if (!isTrailingPunctuation) {
          break;
        }
        if (lastChar == ')') {
          final opens = '('.allMatches(rawUrl).length;
          final closes = ')'.allMatches(rawUrl).length;
          if (closes <= opens) {
            break;
          }
        }
        suffix = '$lastChar$suffix';
        rawUrl = rawUrl.substring(0, rawUrl.length - 1);
      }

      final safeUri = ExternalLinkLauncher.parseSafeWebUri(rawUrl);
      if (safeUri != null) {
        segments.add(
          LinkifiedTextSegment(text: rawUrl, url: safeUri.toString()),
        );
      } else {
        segments.add(LinkifiedTextSegment(text: rawUrl));
      }

      if (suffix.isNotEmpty) {
        segments.add(LinkifiedTextSegment(text: suffix));
      }
      cursor = match.end;
    }

    if (cursor < input.length) {
      segments.add(LinkifiedTextSegment(text: input.substring(cursor)));
    }

    return segments;
  }

  @override
  State<LinkifiedMessageText> createState() => _LinkifiedMessageTextState();
}

class _LinkifiedMessageTextState extends State<LinkifiedMessageText> {
  final List<TapGestureRecognizer> _recognizers = <TapGestureRecognizer>[];

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  void _disposeRecognizers() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();
  }

  void _handleLinkTap(String url) {
    final customOpener = widget.onOpenUrl;
    if (customOpener != null) {
      unawaited(customOpener(context, url));
      return;
    }
    unawaited(ExternalLinkLauncher.openUrlWithFeedback(context, url));
  }

  @override
  Widget build(BuildContext context) {
    _disposeRecognizers();
    final segments = LinkifiedMessageText.parseSegments(widget.text);
    final hasLinks = segments.any((segment) => segment.isLink);
    if (!hasLinks) {
      return Text(widget.text, style: widget.style);
    }

    final linkStyle = widget.style.copyWith(
      color: widget.linkColor,
      decoration: TextDecoration.underline,
      decorationColor: widget.linkColor,
      fontWeight: FontWeight.w600,
    );

    return Text.rich(
      TextSpan(
        style: widget.style,
        children: [
          for (final segment in segments)
            if (segment.isLink)
              TextSpan(
                text: segment.text,
                style: linkStyle,
                recognizer: () {
                  final recognizer = TapGestureRecognizer()
                    ..onTap = () => _handleLinkTap(segment.url!);
                  _recognizers.add(recognizer);
                  return recognizer;
                }(),
              )
            else
              TextSpan(text: segment.text),
        ],
      ),
    );
  }
}
