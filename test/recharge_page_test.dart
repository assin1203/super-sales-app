import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kqw_app/core/api/recharge_api.dart';
import 'package:kqw_app/core/api_client.dart';
import 'package:kqw_app/core/theme.dart';
import 'package:kqw_app/pages/recharge_page.dart';

import 'support/fake_http_adapter.dart';

void main() {
  Future<void> pumpUntilLoaded(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  ({RechargeApi api, FakeAdapter adapter}) buildApi() {
    final client = ApiClient();
    final adapter = FakeAdapter((options, attempt) async {
      switch (options.path) {
        case '/recharge/templates':
          return jsonResponse({
            'list': [
              {
                'id': '1',
                'templateName': '模板A',
                'customer': 10.0,
                'l1': 5.5,
                'l2': 2.0,
                'l3': 1.0,
                'teamLeader': 0.5,
              },
              {
                'id': '2',
                'templateName': '模板B',
                'customer': 50,
                'l1': 0,
                'l2': 0,
                'l3': 0,
                'teamLeader': 0,
              },
            ],
            'total': 2,
          }, 200);
        case '/recharge/member':
          return jsonResponse({
            'id': '2',
            'phone': options.queryParameters['phone'],
            'nickname': '张三',
            'level': 2,
            'isRechargeUser': false,
          }, 200);
        case '/recharge/submit':
          final data = (options.data as Map).cast<String, dynamic>();
          return jsonResponse({
            'recordId': '1',
            'bizNo': data['requestNo'],
            'targetUserId': '2',
            'phone': data['phone'],
            'amount': '${data['amount']}.00',
            'points': '${data['amount']}.00',
            'templateName': '${data['templateName'] ?? ''}',
            'customer': {'rate': data['customer'], 'points': '10.00'},
            'referrer': {
              'userId': '3',
              'level': 1,
              'rate': data['l1'],
              'points': '5.00',
            },
            'teamLeader': null,
            'replayed': false,
          }, 200);
      }
      return jsonResponse({'code': 10400, 'message': '不存在'}, 404);
    });
    client.dio.httpClientAdapter = adapter;
    return (api: RechargeApi(client: client), adapter: adapter);
  }

  Finder fieldWithLabel(String label) => find.byWidgetPredicate(
        (w) =>
            w is TextField &&
            (w.decoration?.labelText ?? '').startsWith(label),
      );

  Finder fieldWithHint(String hint) => find.byWidgetPredicate(
        (w) => w is TextField && (w.decoration?.hintText ?? '') == hint,
      );

  testWidgets('充值页展示充值奖励模板，选择模板自动带出比例', (tester) async {
    final built = buildApi();
    await tester.pumpWidget(MaterialApp(
      theme: kqwTheme,
      home: RechargePage(api: built.api),
    ));
    await pumpUntilLoaded(tester);

    expect(find.text('会员手机号'), findsOneWidget);
    expect(find.text('充值积分'), findsOneWidget);
    expect(fieldWithHint('请输入充值积分'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '查询'), findsNothing);
    expect(find.text('充值奖励模板'), findsOneWidget);
    expect(find.text('模板A'), findsOneWidget);
    expect(find.text('客户 10%'), findsOneWidget);
    expect(find.text('L0 5.5%'), findsOneWidget);
    expect(find.text('L1 2%'), findsOneWidget);
    expect(find.text('L2 1%'), findsOneWidget);
    expect(find.text('团队长 0.5%'), findsOneWidget);
    expect(find.text('模板B'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '确认充值'), findsOneWidget);

    expect(find.byIcon(Icons.check_circle), findsNothing);
    await tester.tap(find.text('模板A'));
    await tester.pump();
    expect(find.byIcon(Icons.check_circle), findsOneWidget);

    await tester.scrollUntilVisible(find.text('奖励比例配置'), 200,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.text('奖励比例配置'));
    await tester.pump();
    expect(find.textContaining('客户所得比例'), findsOneWidget);
    expect(find.textContaining('L0比例'), findsOneWidget);
    expect(find.textContaining('L1比例'), findsOneWidget);
    expect(find.textContaining('L2比例'), findsOneWidget);
    expect(find.text('团队长比例'), findsOneWidget);
    expect(find.text('10'), findsOneWidget);
    expect(find.text('5.5'), findsOneWidget);
    expect(find.text('0.5'), findsOneWidget);
    expect(find.text('比例合计：19%'), findsOneWidget);
  });

  testWidgets('比例合计超过 100% 时阻止提交', (tester) async {
    final built = buildApi();
    await tester.pumpWidget(MaterialApp(
      theme: kqwTheme,
      home: RechargePage(api: built.api),
    ));
    await pumpUntilLoaded(tester);

    await tester.enterText(find.byType(TextField).first, '13800000001');
    await tester.enterText(fieldWithHint('请输入充值积分'), '100');
    await tester.pump();
    await tester.tap(find.text('模板A'));
    await tester.pump();

    await tester.scrollUntilVisible(fieldWithLabel('客户所得比例'), 200,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(fieldWithLabel('客户所得比例'));
    await tester.pump();
    await tester.enterText(fieldWithLabel('客户所得比例'), '100');
    await tester.pump();
    expect(find.text('比例合计：109%（不能超过 100%）'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, '确认充值'));
    await tester.pumpAndSettle();
    expect(find.text('分配比例合计不能超过 100%'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    expect(
      built.adapter.requests.where((r) => r.path == '/recharge/submit'),
      isEmpty,
    );
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });

  testWidgets('确认充值未填手机号时提示', (tester) async {
    final built = buildApi();
    await tester.pumpWidget(MaterialApp(
      theme: kqwTheme,
      home: RechargePage(api: built.api),
    ));
    await pumpUntilLoaded(tester);

    await tester.tap(find.widgetWithText(FilledButton, '确认充值'));
    await tester.pumpAndSettle();
    expect(find.text('请输入正确的11位手机号'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });

  testWidgets('确认充值未填充值积分时提示', (tester) async {
    final built = buildApi();
    await tester.pumpWidget(MaterialApp(
      theme: kqwTheme,
      home: RechargePage(api: built.api),
    ));
    await pumpUntilLoaded(tester);

    await tester.enterText(find.byType(TextField).first, '13800000001');
    await tester.tap(find.widgetWithText(FilledButton, '确认充值'));
    await tester.pumpAndSettle();
    expect(find.text('请填写充值积分'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });

  testWidgets('确认充值校验必填比例，按手机号查询并提交充值', (tester) async {
    final built = buildApi();
    await tester.pumpWidget(MaterialApp(
      theme: kqwTheme,
      home: RechargePage(api: built.api),
    ));
    await pumpUntilLoaded(tester);

    await tester.enterText(find.byType(TextField).first, '13800000001');
    await tester.enterText(fieldWithHint('请输入充值积分'), '100');
    await tester.pump();
    await tester.tap(find.text('模板A'));
    await tester.pump();
    expect(find.byIcon(Icons.check_circle), findsOneWidget);

    await tester.scrollUntilVisible(fieldWithLabel('L0比例'), 200,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(fieldWithLabel('L0比例'));
    await tester.pump();
    // 清空必填项 L0，验证必填拦截
    await tester.enterText(fieldWithLabel('L0比例'), '');
    await tester.tap(find.widgetWithText(FilledButton, '确认充值'));
    await tester.pumpAndSettle();
    expect(find.text('请填写L0比例'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    await tester.enterText(fieldWithLabel('L0比例'), '5');
    await tester.tap(find.widgetWithText(FilledButton, '确认充值'));
    await tester.pumpAndSettle();

    // 确认弹窗：手机号/昵称/积分/模板，比例默认隐藏
    expect(find.byType(AlertDialog), findsOneWidget);
    final dialog = find.byType(AlertDialog);
    expect(find.descendant(of: dialog, matching: find.text('13800000001')),
        findsOneWidget);
    expect(
        find.descendant(of: dialog, matching: find.text('张三')), findsOneWidget);
    expect(find.descendant(of: dialog, matching: find.text('100 积分')),
        findsOneWidget);
    expect(find.descendant(of: dialog, matching: find.text('模板A')),
        findsOneWidget);
    expect(find.descendant(of: dialog, matching: find.text('比例信息')),
        findsOneWidget);
    expect(find.descendant(of: dialog, matching: find.text('客户所得比例')),
        findsNothing);

    await tester.tap(find.text('比例信息'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: dialog, matching: find.text('客户所得比例')),
        findsOneWidget);
    expect(find.descendant(of: dialog, matching: find.text('10%')),
        findsOneWidget);
    expect(find.descendant(of: dialog, matching: find.text('5%')),
        findsOneWidget);
    expect(find.descendant(of: dialog, matching: find.text('2%')),
        findsOneWidget);
    expect(find.descendant(of: dialog, matching: find.text('1%')),
        findsOneWidget);
    expect(find.descendant(of: dialog, matching: find.text('0.5%')),
        findsOneWidget);

    // 点击确认提交充值
    await tester.tap(find.text('确认'));
    await tester.pumpAndSettle();

    final submits = built.adapter.requests
        .where((r) => r.path == '/recharge/submit')
        .toList();
    expect(submits, hasLength(1));
    final body = (submits.single.data as Map).cast<String, dynamic>();
    expect(body['phone'], '13800000001');
    expect(body['amount'], 100);
    expect(body['customer'], 10.0);
    expect(body['l0'], 5.0);
    expect(body['l1'], 2.0);
    expect(body['l2'], 1.0);
    expect(body['teamLeader'], 0.5);
    expect(body['templateName'], '模板A');
    expect(body['requestNo'], isA<String>());
    expect((body['requestNo'] as String).isNotEmpty, isTrue);

    expect(find.text('充值成功'), findsOneWidget);
    expect(find.text('10% · 10.00 积分'), findsOneWidget);
    expect(find.text('直接推荐人(L1)'), findsOneWidget);
    await tester.tap(find.text('我知道了'));
    await tester.pumpAndSettle();
  });
}
