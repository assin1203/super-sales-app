import 'package:flutter_test/flutter_test.dart';

import 'package:kqw_app/core/html_content.dart';

void main() {
  test('富文本解析：保留段落换行、图片与 HTML 实体，剥离标签样式', () {
    const html =
        '<p>第一段<br>换行</p>'
        '<img src="https://example.com/a.jpg" style="max-width:100%;">'
        '<span style="font-family: sans-serif;">第二段 &amp; 文字</span>';

    final blocks = parseHtmlBlocks(html);

    expect(blocks, hasLength(3));
    expect(blocks[0].text, '第一段\n换行');
    expect(blocks[1].isImage, isTrue);
    expect(blocks[1].imageUrl, 'https://example.com/a.jpg');
    expect(blocks[2].text, '第二段 & 文字');
    expect(plainTextFromHtml('<span>我我dssd</span><img src="x">'), '我我dssd');
  });
}
