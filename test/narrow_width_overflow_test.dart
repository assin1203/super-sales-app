import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_http_adapter.dart';
import 'support/memory_secure_store.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kqw_app/core/api/user_api.dart';
import 'package:kqw_app/core/api_client.dart';
import 'package:kqw_app/core/app_router.dart';
import 'package:kqw_app/core/auth_provider.dart';
import 'package:kqw_app/core/theme.dart';

/// 窄宽度（360dp，最小常见手机 / 真机逻辑宽度）布局溢出检测。
///
/// 逐个渲染每个页面，整页滚动触发懒加载内容，捕获所有
/// `RenderFlex overflowed` 异常（含完整肇事组件树）。
/// 首页轮播含定时器动画，故全程使用有限次 pump + drag，
/// 不用 pumpAndSettle（会因轮播持续排帧而超时）。
void main() {
  const narrow = Size(360, 740);

  bool isOverflow(FlutterErrorDetails d) =>
      d.exception.toString().toLowerCase().contains('overflowed');

  /// 捕获 [body] 期间上报的全部 FlutterErrorDetails。
  /// （takeException 只带短消息，这里能拿到完整组件树。）
  Future<List<FlutterErrorDetails>> captureErrors(
    WidgetTester tester,
    Future<void> Function() body,
  ) async {
    final captured = <FlutterErrorDetails>[];
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      captured.add(details);
      // 非溢出错误走原流程（记入 binding，随后 takeException 清掉）
      if (!isOverflow(details)) previous?.call(details);
    };
    try {
      await body();
    } finally {
      FlutterError.onError = previous;
    }
    while (tester.takeException() != null) {}
    return captured;
  }

  /// 从屏幕下半固定点向上滚动 6 次，触发列表懒加载
  Future<void> scrollThrough(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.dragFrom(const Offset(180, 600), const Offset(0, -400));
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  void expectNoOverflow(String route, List<FlutterErrorDetails> errors) {
    final overflows = errors.where(isOverflow).toList();
    final others = errors.where((d) => !isOverflow(d)).toList();
    if (others.isNotEmpty) {
      // 非溢出异常单独打印，不阻断本测试（可能是 mock/网络相关）
      debugPrint('[non-overflow @ $route]\n'
          '${others.map((d) => d.exception).join('\n---\n')}');
    }
    expect(
      overflows,
      isEmpty,
      reason: '窄宽度($route) 检测到溢出：\n'
          '${overflows.map((d) => d.toString()).join('\n---\n')}',
    );
  }

  /// 渲染 App 壳并返回 router。
  ///
  /// [loggedIn] 为 true 时用打桩客户端构造已登录态：/profile 这类页面有入口
  /// 守卫，未登录会被 redirect 弹回登录页，滚的就不是目标页了（溢出检测变
  /// 假阳性）。受守卫的页面必须传 true。
  Future<GoRouter> pumpApp(WidgetTester tester, {bool loggedIn = true}) async {
    SharedPreferences.setMockInitialValues(loggedIn
        ? {
            'kqw.access_token': 'test-access',
            'kqw.refresh_token': 'test-refresh',
            'kqw.user':
                '{"id":"1","phone":"13800000001","nickname":"测试用户","level":1}',
          }
        : {});
    // auth 自身的 /user/me 校验走打桩，不在测试里发真实请求
    final client = ApiClient();
    client.dio.httpClientAdapter = FakeAdapter((options, attempt) async {
      if (options.path == '/user/me') {
        return jsonResponse(
          {'id': '1', 'phone': '13800000001', 'nickname': '测试用户', 'level': 1},
          200,
        );
      }
      return jsonResponse({'code': 10100, 'message': '登录已失效'}, 401);
    });
    final auth = AuthProvider(
      client: client,
      users: UserApi(client: client),
      secureStore: MemorySecureStore(),
    );
    await auth.init();
    final router = appRouter(auth);
    await tester.pumpWidget(
      ChangeNotifierProvider<AuthProvider>.value(
        value: auth,
        child: MaterialApp.router(theme: kqwTheme, routerConfig: router),
      ),
    );
    await tester.pump();
    await tester.pump();
    return router;
  }

  final routes = [
    '/',
    '/mall',
    '/me',
    '/team',
    '/tasks',
    '/points',
    '/points/transfer',
    '/points-flow',
    '/orders',
    '/addresses',
    '/referral',
    '/profile',
    '/machines',
    '/machine/add',
    '/machine/apply',
    '/forgot-password',
    '/settings',
    '/trade-password',
    '/phone/rebind',
    '/my-team',
    '/room/1',
  ];

  for (final route in routes) {
    testWidgets('窄宽度 $route 无溢出', (tester) async {
      tester.view.physicalSize = narrow;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final errors = await captureErrors(tester, () async {
        // 清单里全是需要登录态的页面：未登录时会被守卫弹回登录页，滚的是登录页
        final router = await pumpApp(tester, loggedIn: true);
        if (route != '/') {
          router.go(route);
          await tester.pump();
          // 断言真的停在目标路由：被 redirect 走时这里先失败，不会滚一遍登录页
          // 然后报「无溢出」的假阳性
          expect(router.routerDelegate.currentConfiguration.uri.path, route,
              reason: '$route 被重定向了，溢出检测测到的不是目标页');
        }
        await scrollThrough(tester);
      });
      expectNoOverflow(route, errors);
    });
  }

  testWidgets('窄宽度 /login 无溢出', (tester) async {
    tester.view.physicalSize = narrow;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({});
    final auth = AuthProvider(secureStore: MemorySecureStore()); // 未登录 → 初始页 /login
    await auth.init();
    final errors = await captureErrors(tester, () async {
      await tester.pumpWidget(
        ChangeNotifierProvider<AuthProvider>.value(
          value: auth,
          child: MaterialApp.router(theme: kqwTheme, routerConfig: appRouter(auth)),
        ),
      );
      await tester.pump();
      await tester.pump();
      await scrollThrough(tester);
    });
    expectNoOverflow('/login', errors);
  });
}
