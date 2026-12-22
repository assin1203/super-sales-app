import 'package:flutter/material.dart';

/// 富文本内容块：一段纯文本或一张图片
class HtmlContentBlock {
  const HtmlContentBlock.text(this.text) : imageUrl = null;

  const HtmlContentBlock.image(this.imageUrl) : text = null;

  final String? text;
  final String? imageUrl;

  bool get isImage => imageUrl != null;
}

final RegExp _imgTagPattern =
    RegExp(r'<img\b[^>]*>', caseSensitive: false, dotAll: true);
final RegExp _imgSrcPattern = RegExp(
  r'''src\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))''',
  caseSensitive: false,
);

/// 解析后台富文本（常见 HTML 片段）为文本段落与图片 URL 列表。
///
/// 只处理展示需要的子集：保留文字、换行与 `<img>` 图片，剥离其它标签与样式。
List<HtmlContentBlock> parseHtmlBlocks(String html) {
  if (html.trim().isEmpty) return const [];
  final blocks = <HtmlContentBlock>[];
  var last = 0;
  for (final match in _imgTagPattern.allMatches(html)) {
    if (match.start > last) {
      final text = _htmlToPlainText(html.substring(last, match.start));
      if (text.isNotEmpty) blocks.add(HtmlContentBlock.text(text));
    }
    final tag = match.group(0) ?? '';
    final src = _imgSrcPattern.firstMatch(tag);
    final url =
        (src?.group(1) ?? src?.group(2) ?? src?.group(3) ?? '').trim();
    if (url.isNotEmpty) {
      blocks.add(HtmlContentBlock.image(_decodeHtmlEntities(url)));
    }
    last = match.end;
  }
  if (last < html.length) {
    final text = _htmlToPlainText(html.substring(last));
    if (text.isNotEmpty) blocks.add(HtmlContentBlock.text(text));
  }
  return blocks;
}

/// 富文本 → 纯文本（列表摘要 / 搜索展示用，忽略图片）
String plainTextFromHtml(String html) {
  return parseHtmlBlocks(html)
      .where((b) => !b.isImage)
      .map((b) => b.text ?? '')
      .where((t) => t.isNotEmpty)
      .join('\n');
}

String _htmlToPlainText(String raw) {
  var text = raw
      .replaceAll(RegExp(r'<\s*br\s*/?\s*>', caseSensitive: false), '\n')
      .replaceAll(
        RegExp(r'</\s*(p|div|li|h[1-6]|tr)\s*>', caseSensitive: false),
        '\n',
      )
      .replaceAll(
        RegExp(r'<\s*(p|div|li|h[1-6]|tr)\b[^>]*>', caseSensitive: false),
        '',
      )
      .replaceAll(RegExp(r'<[^>]*>', dotAll: true), '');
  text = _decodeHtmlEntities(text);
  text = text
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceAll(RegExp(r'[ \t\f\v]+'), ' ')
      .replaceAll(RegExp(r' *\n *'), '\n')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n');
  return text.trim();
}

const Map<String, String> _htmlEntities = {
  'nbsp': ' ',
  'amp': '&',
  'lt': '<',
  'gt': '>',
  'quot': '"',
  'apos': "'",
};

String _decodeHtmlEntities(String input) {
  return input.replaceAllMapped(
    RegExp(r'&(#x?[0-9a-fA-F]+|[a-zA-Z]+);'),
    (m) {
      final name = m.group(1) ?? '';
      if (name.startsWith('#x') || name.startsWith('#X')) {
        final code = int.tryParse(name.substring(2), radix: 16);
        return code != null && code > 0 ? String.fromCharCode(code) : m.group(0)!;
      }
      if (name.startsWith('#')) {
        final code = int.tryParse(name.substring(1));
        return code != null && code > 0 ? String.fromCharCode(code) : m.group(0)!;
      }
      return _htmlEntities[name.toLowerCase()] ?? m.group(0)!;
    },
  );
}

/// 渲染后台富文本：文本段落 + 自适应宽度图片
class HtmlContentView extends StatelessWidget {
  const HtmlContentView({
    super.key,
    required this.html,
    this.textStyle,
    this.imageSpacing = 8,
  });

  final String html;
  final TextStyle? textStyle;
  final double imageSpacing;

  @override
  Widget build(BuildContext context) {
    final blocks = parseHtmlBlocks(html);
    if (blocks.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < blocks.length; i++) ...[
          if (i > 0) SizedBox(height: imageSpacing),
          if (blocks[i].isImage)
            _HtmlImage(url: blocks[i].imageUrl!)
          else
            Text(
              blocks[i].text ?? '',
              style: textStyle,
            ),
        ],
      ],
    );
  }
}

class _HtmlImage extends StatelessWidget {
  const _HtmlImage({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    Widget placeholder(IconData icon) => Container(
          width: double.infinity,
          height: 120,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: const Color(0xFFF7F8FA),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: const Color(0xFFB0B8C4)),
        );

    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Image.network(
        url,
        width: double.infinity,
        fit: BoxFit.fitWidth,
        errorBuilder: (_, __, ___) =>
            placeholder(Icons.broken_image_outlined),
        loadingBuilder: (context, child, progress) {
          if (progress == null) return child;
          return placeholder(Icons.image_outlined);
        },
      ),
    );
  }
}
