import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kqw_app/core/auth_provider.dart';
import 'package:kqw_app/pages/apply_machine_page.dart';

import 'support/memory_secure_store.dart';

/// 带登录态：本人号码 13800002222，昵称张三（无 token 时 init 不会发网络请求；
/// 安全存储注入内存实现，避免 testWidgets 的 fake async 里 await 平台通道死锁）
Future<AuthProvider> _loggedInAuth() async {
  SharedPreferences.setMockInitialValues({
    'kqw.user': '{"id":"1","phone":"13800002222","nickname":"张三","level":1}',
  });
  final auth = AuthProvider(secureStore: MemorySecureStore());
  await auth.init();
  return auth;
}

Future<void> _openPage(WidgetTester tester, AuthProvider auth) async {
  // 表单项多：默认 800x600 会把提交按钮挤出构建范围，先放大视口
  tester.view.physicalSize = const Size(1080, 2600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ChangeNotifierProvider<AuthProvider>.value(
      value: auth,
      child: const MaterialApp(home: ApplyMachinePage()),
    ),
  );
  await tester.pumpAndSettle();
}

/// 手机号输入框：表单项顺序为 联系人姓名 → 手机号
EditableText _phoneField(WidgetTester tester) => tester.widget<EditableText>(
      find.descendant(
        of: find.byType(TextFormField).at(1),
        matching: find.byType(EditableText),
      ),
    );

void main() {
  testWidgets('自己使用：手机号带出本人号码并锁定，不允许修改', (tester) async {
    await _openPage(tester, await _loggedInAuth());

    expect(_phoneField(tester).controller.text, '13800002222');
    expect(_phoneField(tester).readOnly, isTrue, reason: '自己用只能是本人账号号码');
    expect(find.byIcon(Icons.lock_outline), findsOneWidget);
    expect(find.text('本人账号号码，不可修改；为他人申请请切换「他人使用」'),
        findsOneWidget);
  });

  testWidgets('切他人使用可改号，切回自己使用强制还原本人号码', (tester) async {
    await _openPage(tester, await _loggedInAuth());

    await tester.tap(find.text('他人使用'));
    await tester.pumpAndSettle();
    expect(_phoneField(tester).readOnly, isFalse);
    expect(_phoneField(tester).controller.text, isEmpty, reason: '不带出本人号码');

    await tester.enterText(find.byType(TextFormField).at(1), '13900001111');
    await tester.pump();
    expect(_phoneField(tester).controller.text, '13900001111');

    await tester.tap(find.text('自己使用'));
    await tester.pumpAndSettle();
    expect(_phoneField(tester).readOnly, isTrue);
    expect(_phoneField(tester).controller.text, '13800002222',
        reason: '手填的他人号码不能留在自己使用里');
  });

  testWidgets('联系人姓名自己使用时仍可修改', (tester) async {
    await _openPage(tester, await _loggedInAuth());

    await tester.enterText(find.byType(TextFormField).at(0), '李四');
    await tester.pump();
    expect(
      tester
          .widget<EditableText>(find.descendant(
            of: find.byType(TextFormField).at(0),
            matching: find.byType(EditableText),
          ))
          .controller
          .text,
      '李四',
    );
  });
}
