import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kqw_app/core/migration_gift_prompt.dart';
import 'package:kqw_app/core/models/user_info.dart';
import 'package:kqw_app/core/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

UserInfo _user({String id = '7', int level = 2, int regSource = 2}) => UserInfo(
      id: id,
      phone: '13800000007',
      level: level,
      regSource: regSource,
    );

/// 挂一个按钮触发弹窗，模拟启动/登录后的调用点
Widget _host(UserInfo? user) => MaterialApp(
      theme: kqwTheme,
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => MigrationGiftPrompt.maybeShow(context, user),
              child: const Text('触发'),
            ),
          ),
        ),
      ),
    );

Future<void> _trigger(WidgetTester tester) async {
  await tester.tap(find.text('触发'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('L2 迁移用户弹出礼包提示，点同意后不再弹', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final user = _user();

    await tester.pumpWidget(_host(user));
    await _trigger(tester);

    expect(find.text('系统迁移礼包'), findsOneWidget);
    expect(find.textContaining('200 升级礼包'), findsOneWidget);
    expect(find.textContaining('补交 200 积分'), findsOneWidget);

    await tester.tap(find.text('同意'));
    await tester.pumpAndSettle();

    expect(find.text('系统迁移礼包'), findsNothing);
    expect(await MigrationGiftPrompt.hasAcked(user.id), isTrue);

    // 同一个人再触发（等价于下次冷启动）不再弹
    await _trigger(tester);
    expect(find.text('系统迁移礼包'), findsNothing);
  });

  testWidgets('自主注册用户不弹', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_host(_user(regSource: 1)));
    await _trigger(tester);
    expect(find.text('系统迁移礼包'), findsNothing);
  });

  testWidgets('L1 迁移用户不弹', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_host(_user(level: 1)));
    await _trigger(tester);
    expect(find.text('系统迁移礼包'), findsNothing);
  });

  testWidgets('未登录不弹', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_host(null));
    await _trigger(tester);
    expect(find.text('系统迁移礼包'), findsNothing);
  });

  testWidgets('本机换账号登录，新用户仍会弹', (tester) async {
    // 已同意的用户 id 是 9，当前登录用户是 7
    SharedPreferences.setMockInitialValues({
      MigrationGiftPrompt.ackedUserIdKey: '9',
    });
    await tester.pumpWidget(_host(_user()));
    await _trigger(tester);
    expect(find.text('系统迁移礼包'), findsOneWidget);
  });

  testWidgets('点遮罩/返回关闭不算同意，下次启动仍弹', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final user = _user();

    await tester.pumpWidget(_host(user));
    await _trigger(tester);
    expect(find.text('系统迁移礼包'), findsOneWidget);

    // 系统返回键关掉弹窗
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pop();
    await tester.pumpAndSettle();

    expect(find.text('系统迁移礼包'), findsNothing);
    expect(await MigrationGiftPrompt.hasAcked(user.id), isFalse);

    await _trigger(tester);
    expect(find.text('系统迁移礼包'), findsOneWidget);
  });

  test('regSource 随用户快照落盘与读回', () {
    final user = _user();
    expect(UserInfo.fromJson(user.toJson()).regSource, 2);
    // 旧版本缓存的快照没有该字段，按自主注册（1）兜底
    final legacy = UserInfo.fromJson({'id': '7', 'phone': '13800000007', 'level': 2});
    expect(legacy.regSource, 1);
  });
}
