import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kqw_app/core/localization.dart';

/// 钉住全局中文本地化配置：输入框长按/选中弹出的系统菜单、
/// 日期选择器、返回提示都必须是中文，否则 App 全中文里突然冒出英文 Copy / Paste。
void main() {
  testWidgets('Material 内置文案走中文：复制 / 粘贴 / 全选', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        locale: kAppLocale,
        supportedLocales: kSupportedLocales,
        localizationsDelegates: kLocalizationsDelegates,
        home: Scaffold(body: TextField()),
      ),
    );
    await tester.pumpAndSettle();

    final l10n = MaterialLocalizations.of(tester.element(find.byType(TextField)));
    expect(l10n.copyButtonLabel, '复制');
    expect(l10n.pasteButtonLabel, '粘贴');
    expect(l10n.selectAllButtonLabel, '全选');
  });
}
