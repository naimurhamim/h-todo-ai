import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme/app_tokens.dart';

/// Displays selectable text where `http(s)://` and `www.` links are highlighted and tappable.
class LinkifiedText extends StatefulWidget {
  const LinkifiedText({
    super.key,
    required this.text,
    this.style,
    this.onOpenUrl,
  });

  final String text;
  final TextStyle? style;
  final Future<void> Function(String url)? onOpenUrl;

  static final RegExp _urlPattern = RegExp(
    r'((?:https?:\/\/|www\.)[^\s<>"\)]+)',
    caseSensitive: false,
  );

  static String _trimTrailingPunctuation(String raw) {
    var s = raw;
    while (s.isNotEmpty) {
      final last = s[s.length - 1];
      if (last == '.' ||
          last == ',' ||
          last == ';' ||
          last == ':' ||
          last == '!' ||
          last == '?' ||
          last == ']' ||
          last == ')') {
        s = s.substring(0, s.length - 1);
      } else {
        break;
      }
    }
    return s;
  }

  static List<String> extractUrls(String text) {
    final results = <String>[];
    for (final m in _urlPattern.allMatches(text)) {
      final cleaned = _trimTrailingPunctuation(m.group(0) ?? '');
      if (cleaned.isNotEmpty) {
        results.add(cleaned);
      }
    }
    return results;
  }

  static Uri? resolveUri(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return null;
    final withScheme = trimmed.toLowerCase().startsWith('http://') ||
            trimmed.toLowerCase().startsWith('https://')
        ? trimmed
        : 'https://$trimmed';
    return Uri.tryParse(withScheme);
  }

  @override
  State<LinkifiedText> createState() => _LinkifiedTextState();
}

class _LinkifiedTextState extends State<LinkifiedText> {
  final List<TapGestureRecognizer> _recognizers = [];

  @override
  void dispose() {
    _clearRecognizers();
    super.dispose();
  }

  void _clearRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  Future<void> _openLink(String url) async {
    if (widget.onOpenUrl != null) {
      await widget.onOpenUrl!(url);
      return;
    }
    final uri = LinkifiedText.resolveUri(url);
    if (uri == null) return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      // Safely ignore if no browser/handler exists.
    }
  }

  @override
  Widget build(BuildContext context) {
    _clearRecognizers();
    final colors = context.appColors;
    final baseStyle = widget.style ?? Theme.of(context).textTheme.bodyMedium;
    final text = widget.text;
    final matches = LinkifiedText._urlPattern.allMatches(text).toList();

    if (matches.isEmpty) {
      return SelectableText(text, style: baseStyle);
    }

    final spans = <InlineSpan>[];
    var cursor = 0;

    for (final match in matches) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, match.start)));
      }
      final raw = match.group(0) ?? '';
      final url = LinkifiedText._trimTrailingPunctuation(raw);
      final trailing = raw.substring(url.length);

      if (url.isNotEmpty) {
        final recognizer = TapGestureRecognizer()..onTap = () => _openLink(url);
        _recognizers.add(recognizer);
        spans.add(
          TextSpan(
            text: url,
            recognizer: recognizer,
            style: baseStyle?.copyWith(
              color: colors.primary,
              decoration: TextDecoration.underline,
              decorationColor: colors.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
        );
      }
      if (trailing.isNotEmpty) {
        spans.add(TextSpan(text: trailing));
      }
      cursor = match.end;
    }

    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor)));
    }

    return SelectableText.rich(
      TextSpan(style: baseStyle, children: spans),
    );
  }
}
