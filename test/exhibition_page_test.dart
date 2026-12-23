import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kqw_app/core/api/merchant_api.dart';
import 'package:kqw_app/core/api_client.dart';
import 'package:kqw_app/core/auth_provider.dart';
import 'package:kqw_app/core/theme.dart';
import 'package:kqw_app/pages/exhibition_detail_page.dart';
import 'package:kqw_app/pages/exhibition_page.dart';

import 'support/fake_http_adapter.dart';
import 'support/memory_secure_store.dart';

void main() {
  Future<void> pumpUntilLoaded(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  ({MerchantApi api, FakeAdapter adapter}) buildApi() {
    final client = ApiClient();
    final adapter = FakeAdapter((options, attempt) async {
      switch (options.path) {
        case '/merchants':
          return jsonResponse({
            'list': [
              {
                'id': '1',
                'name': '老王便利店',
                'logo': '',
                'category': '零售',
                'description': '<p>社区便利店，<b>日用百货</b>齐全</p>',
                'address': '沈阳市和平区南京街 1 号',
                'contactName': '王老板',
                'contactPhone': '13800001111',
                'sort': 1,
              },
              {
                'id': '2',
                'name': '小张餐厅',
                'logo': '',
                'category': '餐饮',
                'description': '',
                'address': '沈阳市沈河区中街 2 号',
                'contactName': '',
                'contactPhone': '',
                'sort': 2,
              },
            ],
            'total': 2,
            'pageNum': 1,
            'pageSize': 20,
          }, 200);
        case '/merchants/1':
          return jsonResponse({
            'id': '1',
            'name': '老王便利店',
            'logo': '',
            'category': '零售',
            'description': '<p>社区便利店，<b>日用百货</b>齐全</p>',
            'address': '沈阳市和平区南京街 1 号',
            'contactName': '王老板',
            'contactPhone': '13800001111',
            'products': [
              {
                'id': 'p1',
                'name': '欧洁洗衣液',
                'cover': '',
                'pricePoints': '15',
                'detail': '500ml',
              },
            ],
            'messages': [
              {
                'id': 'm1',
                'merchantId': '1',
                'userId': '2',
                'userName': '李四',
                'content': '营业到几点？',
                'createdAt': '2026-12-16T02:00:00Z',
              },
            ],
          }, 200);
        case '/merchants/1/messages':
          final data = (options.data as Map).cast<String, dynamic>();
          return jsonResponse({
            'id': 'm2',
            'merchantId': '1',
            'userId': '1',
            'userName': '张三',
            'content': data['content'],
            'createdAt': '2026-12-17T02:00:00Z',
          }, 200);
      }
      return jsonResponse({'code': 10400, 'message': '不存在'}, 404);
    });
    client.dio.httpClientAdapter = adapter;
    return (api: MerchantApi(client: client), adapter: adapter);
  }

  testWidgets('超级展位列表展示所有商家，点击进入商家详情', (tester) async {
    final built = buildApi();
    final router = GoRouter(
      initialLocation: '/exhibition',
      routes: [
        GoRoute(
          path: '/exhibition',
          builder: (c, s) => ExhibitionPage(api: built.api),
        ),
        GoRoute(
          path: '/exhibition/:id',
          builder: (c, s) => ExhibitionDetailPage(
            merchantId: s.pathParameters['id']!,
            api: built.api,
          ),
        ),
      ],
    );
    await tester.pumpWidget(MaterialApp.router(
      theme: kqwTheme,
      routerConfig: router,
    ));
    await pumpUntilLoaded(tester);

    expect(find.text('老王便利店'), findsOneWidget);
    expect(find.text('小张餐厅'), findsOneWidget);
    expect(find.text('零售'), findsOneWidget);
    expect(find.text('餐饮'), findsOneWidget);
    expect(find.text('2 家'), findsOneWidget);

    await tester.tap(find.text('老王便利店'));
    await tester.pumpAndSettle();
    expect(find.text('商家信息'), findsOneWidget);
  });

  testWidgets('商家详情展示基础信息、商品和留言，并可提交新留言', (tester) async {
    final built = buildApi();
    SharedPreferences.setMockInitialValues({
      'kqw.user': jsonEncode({
        'id': '1',
        'phone': '13800000001',
        'nickname': null,
        'level': 1,
      }),
    });
    final auth = AuthProvider(secureStore: MemorySecureStore());
    await auth.init();

    await tester.pumpWidget(ChangeNotifierProvider<AuthProvider>.value(
      value: auth,
      child: MaterialApp(
        theme: kqwTheme,
        home: ExhibitionDetailPage(merchantId: '1', api: built.api),
      ),
    ));
    await pumpUntilLoaded(tester);

    expect(find.text('老王便利店'), findsWidgets);
    expect(find.text('社区便利店，日用百货齐全'), findsOneWidget);
    expect(find.text('王老板'), findsOneWidget);
    // 联系电话中间四位打码，不展示完整号码
    expect(find.text('138****1111'), findsOneWidget);
    expect(find.text('13800001111'), findsNothing);
    expect(find.text('沈阳市和平区南京街 1 号'), findsOneWidget);
    expect(find.text('欧洁洗衣液'), findsOneWidget);
    expect(find.text('15 积分'), findsOneWidget);

    // 别人的留言内容按字数打 * 号，不展示原文
    await tester.scrollUntilVisible(find.text('******'), 200,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('******'), findsOneWidget);
    expect(find.text('营业到几点？'), findsNothing);

    await tester.scrollUntilVisible(find.text('提交留言'), 200,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.byType(TextField));
    await tester.enterText(find.byType(TextField), '请问可以送货吗？');
    await tester.tap(find.text('提交留言'));
    await tester.pumpAndSettle();

    final submits = built.adapter.requests
        .where((r) => r.path == '/merchants/1/messages')
        .toList();
    expect(submits, hasLength(1));
    final body = (submits.single.data as Map).cast<String, dynamic>();
    expect(body['content'], '请问可以送货吗？');
    expect(find.text('请问可以送货吗？'), findsOneWidget);
  });
}
