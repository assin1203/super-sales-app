import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:kqw_app/core/api_client.dart';
import 'package:kqw_app/core/auth_provider.dart';
import 'package:kqw_app/core/theme.dart';
import 'package:kqw_app/features/mall/mall_tab.dart';

import 'support/memory_secure_store.dart';

/// 打桩的 HTTP 适配器：按 path 返回预置 JSON，并记录每次请求。
class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);

  final FutureOr<ResponseBody> Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];

  List<RequestOptions> forPath(String path) =>
      requests.where((r) => r.uri.path == path).toList();

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object payload, {int status = 200}) =>
    ResponseBody.fromString(
      jsonEncode(payload),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

Map<String, dynamic> _product({
  required bool virtual,
  int stock = 10,
  int? limitPerUser,
}) =>
    {
      'id': '501',
      'name': virtual ? '会员月卡' : '定制水杯',
      'pricePoints': 100,
      'stock': stock,
      'minLevel': 0,
      'deliveryType': virtual ? 2 : 1,
      'status': 1,
      if (limitPerUser != null) 'limitPerUser': limitPerUser,
      'limitPeriod': 'LIFETIME',
    };

Map<String, dynamic> _address() => {
      'id': '3001',
      'receiver': '张三',
      'phone': '13800000001',
      'province': '广东省',
      'city': '深圳市',
      'district': '南山区',
      'detail': '科技园 1 号',
      'isDefault': true,
    };

/// 挂载商城页；GoRouter 不参与，本组用例不点「去添加」。
/// [addressGate] 不为空时，地址簿请求会挂起直到它完成，用于复现「地址还没回来」的窗口。
Future<_FakeAdapter> _pumpMall(
  WidgetTester tester, {
  required bool virtual,
  required List<Map<String, dynamic>> addresses,
  Future<void>? addressGate,
  String points = '1000',
  int stock = 10,
  int? limitPerUser,
}) async {
  final adapter = _FakeAdapter((options) {
    switch (options.uri.path) {
      case '/mall/products':
        return _json([
          _product(virtual: virtual, stock: stock, limitPerUser: limitPerUser)
        ]);
      case '/user/points':
        return _json({
          'balance': points,
          'frozen': '0',
          'totalEarned': points,
          'totalSpent': '0',
          'level': 1,
        });
      case '/user/addresses':
        if (addressGate != null) {
          return addressGate.then((_) => _json({'items': addresses}));
        }
        return _json({'items': addresses});
      case '/mall/exchange':
        return _json({
          'orderId': '9001',
          'orderNo': 'EX20261121001',
          'pointsCost': '100',
          'pointsBalance': '900',
          'status': 0,
          'statusName': '待发货',
          'deliveryType': virtual ? 2 : 1,
        });
    }
    return _json({'code': 40400, 'message': '未打桩：${options.uri.path}'},
        status: 404);
  });

  api.dio.options.baseUrl = 'http://test.local';
  api.dio.httpClientAdapter = adapter;

  // 默认 800x600 视口下商品卡片的「兑换」按钮在折叠线以下，
  // 会被判定为不可点击（警告而非报错），这里加高画布。
  await tester.binding.setSurfaceSize(const Size(400, 1200));
  addTearDown(() => tester.binding.setSurfaceSize(null));

  // 不调 init()：它会 await 平台通道，在 fake async 里永不完成；
  // 商城页只读 level 与 tradePasswordSet，未登录态即可满足。
  final auth = AuthProvider(secureStore: MemorySecureStore());
  await tester.pumpWidget(
    ChangeNotifierProvider<AuthProvider>.value(
      value: auth,
      child: MaterialApp(theme: kqwTheme, home: const MallTab()),
    ),
  );
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
  return adapter;
}

void main() {
  testWidgets('实物商品没有收货地址：引导去添加，且不发兑换请求', (tester) async {
    final adapter = await _pumpMall(
      tester,
      virtual: false,
      addresses: const [],
    );

    await tester.tap(find.text('兑换'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    expect(find.text('还没有收货地址'), findsOneWidget);
    expect(find.text('去添加'), findsOneWidget);

    // 取消后不应提交兑换（后端会以「实物商品必须选择收货地址」拒绝）
    await tester.tap(find.text('取消'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(adapter.forPath('/mall/exchange'), isEmpty);

    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('实物商品有默认地址：弹窗展示地址，兑换请求带上 addressId', (tester) async {
    final adapter = await _pumpMall(
      tester,
      virtual: false,
      addresses: [_address()],
    );

    await tester.tap(find.text('兑换'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    // 确认弹窗里能直接看到默认地址，并给出更换入口
    expect(find.text('兑换「定制水杯」'), findsOneWidget);
    expect(find.text('张三 138****0001'), findsOneWidget);
    expect(find.text('更换'), findsOneWidget);

    await tester.tap(find.text('确认'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    final exchanges = adapter.forPath('/mall/exchange');
    expect(exchanges, hasLength(1));
    expect((exchanges.single.data as Map)['addressId'], '3001');

    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('地址请求未返回时连点「兑换」：只弹一个确认框，只提交一次', (tester) async {
    final gate = Completer<void>();
    final adapter = await _pumpMall(
      tester,
      virtual: false,
      addresses: [_address()],
      addressGate: gate.future,
    );

    await tester.tap(find.text('兑换'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    // 地址还在路上：按钮已进入忙碌态，兑换文案被 loading 取代
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('兑换'), findsNothing);
    expect(adapter.forPath('/user/addresses'), hasLength(1));

    // 忙碌期间的第二次点击不再进流程：不会有第二个地址请求
    await tester.tap(find.byType(FilledButton), warnIfMissed: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(adapter.forPath('/user/addresses'), hasLength(1));

    gate.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    // 只有一个确认弹窗，不会叠两层
    expect(find.text('兑换「定制水杯」'), findsOneWidget);

    await tester.tap(find.text('确认'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    final exchanges = adapter.forPath('/mall/exchange');
    expect(exchanges, hasLength(1));
    expect((exchanges.single.data as Map)['addressId'], '3001');

    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('虚拟权益不需要地址：不请求地址簿，兑换不带 addressId', (tester) async {
    final adapter = await _pumpMall(
      tester,
      virtual: true,
      addresses: [_address()],
    );

    await tester.tap(find.text('兑换'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    expect(find.text('兑换「会员月卡」'), findsOneWidget);
    expect(find.text('更换'), findsNothing);
    expect(adapter.forPath('/user/addresses'), isEmpty);

    await tester.tap(find.text('确认'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    final exchanges = adapter.forPath('/mall/exchange');
    expect(exchanges, hasLength(1));
    expect((exchanges.single.data as Map).containsKey('addressId'), isFalse);

    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('虚拟权益可选数量：按件数提交 buyCount，总额同步变化', (tester) async {
    final adapter = await _pumpMall(
      tester,
      virtual: true,
      addresses: [_address()],
    );

    await tester.tap(find.text('兑换'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    // 默认 1 件，点两下「增加」变 3 件
    expect(find.textContaining('共 100 积分'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.add_circle_outline));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.add_circle_outline));
    await tester.pump();
    expect(find.textContaining('共 300 积分'), findsOneWidget);

    await tester.tap(find.text('确认'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    final exchanges = adapter.forPath('/mall/exchange');
    expect(exchanges, hasLength(1));
    expect((exchanges.single.data as Map)['buyCount'], 3);

    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('数量上限取可用积分：买不起的件数加不上去', (tester) async {
    // 单价 100、余额 250 → 最多 2 件（库存 10 不是瓶颈）
    final adapter = await _pumpMall(
      tester,
      virtual: true,
      addresses: const [],
      points: '250',
    );

    await tester.tap(find.text('兑换'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    final plus = find.widgetWithIcon(IconButton, Icons.add_circle_outline);
    await tester.tap(plus);
    await tester.pump();
    await tester.tap(plus);
    await tester.pump();
    await tester.tap(plus);
    await tester.pump();

    // 停在 2 件：总额 200 积分，「增加」已禁用
    expect(find.textContaining('共 200 积分'), findsOneWidget);
    expect(tester.widget<IconButton>(plus).onPressed, isNull);

    await tester.tap(find.text('取消'));
    await tester.pump();
    expect(adapter.forPath('/mall/exchange'), isEmpty);

    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('库存为 0：卡片显示已售罄且点不进兑换流程', (tester) async {
    final adapter = await _pumpMall(
      tester,
      virtual: true,
      addresses: const [],
      stock: 0,
    );

    expect(find.text('已售罄'), findsOneWidget);
    expect(find.text('兑换'), findsNothing);

    await tester.tap(find.text('已售罄'), warnIfMissed: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    expect(find.text('兑换「会员月卡」'), findsNothing);
    expect(adapter.forPath('/mall/exchange'), isEmpty);

    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('每人限购件数封顶：步进器停在限购数', (tester) async {
    final adapter = await _pumpMall(
      tester,
      virtual: true,
      addresses: const [],
      limitPerUser: 2,
    );

    await tester.tap(find.text('兑换'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    final plus = find.widgetWithIcon(IconButton, Icons.add_circle_outline);
    await tester.tap(plus);
    await tester.pump();
    await tester.tap(plus);
    await tester.pump();
    await tester.tap(plus);
    await tester.pump();

    // 限购 2 件：加不上去，总额仍 200 积分
    expect(find.textContaining('共 200 积分'), findsOneWidget);
    expect(tester.widget<IconButton>(plus).onPressed, isNull);

    await tester.tap(find.text('取消'));
    await tester.pump();
    expect(adapter.forPath('/mall/exchange'), isEmpty);

    await tester.pump(const Duration(seconds: 4));
  });
}
