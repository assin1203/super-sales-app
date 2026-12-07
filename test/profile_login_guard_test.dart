import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kqw_app/core/api/user_api.dart';
import 'package:kqw_app/core/api_client.dart';
import 'package:kqw_app/core/app_router.dart';
import 'package:kqw_app/core/auth_provider.dart';
import 'package:kqw_app/core/theme.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_http_adapter.dart';
import 'support/memory_secure_store.dart';

/// 修改头像/资料的登录守卫：
/// 未登录进不去资料页；登录过期（10100 / 刷新失败清会话）要提示并回登录页。
AuthProvider _authWith(FakeAdapter adapter) {
  final client = ApiClient();
  client.dio.httpClientAdapter = adapter;
  return AuthProvider(
    client: client,
    users: UserApi(client: client),
    secureStore: MemorySecureStore(),
  );
}

const _meJson = {
  'id': '1',
  'phone': '13800000001',
  'nickname': '旧昵称',
  'level': 1,
};

/// 已登录的本地快照（init 会把明文 token 迁移进内存安全存储）
const _sessionPrefs = {
  'kqw.access_token': 'stale-access',
  'kqw.refresh_token': 'stale-refresh',
  'kqw.user': '{"id":"1","phone":"13800000001","nickname":"旧昵称","level":1}',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<GoRouter> pumpApp(WidgetTester tester, AuthProvider auth) async {
    final router = appRouter(auth);
    await tester.pumpWidget(
      ChangeNotifierProvider<AuthProvider>.value(
        value: auth,
        child: MaterialApp.router(theme: kqwTheme, routerConfig: router),
      ),
    );
    await tester.pump();
    return router;
  }

  testWidgets('未登录进入 /profile 被弹回登录页', (tester) async {
    SharedPreferences.setMockInitialValues({});
    // 不调 init()：默认构造即未登录，避免 testWidgets 里等平台通道
    final auth = AuthProvider(secureStore: MemorySecureStore());
    final router = await pumpApp(tester, auth);

    router.go('/profile');
    await tester.pump(); // 路由 redirect 直接落登录页，资料页不会构建
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('修改个人资料'), findsNothing);
    expect(find.text('超级展业'), findsOneWidget);
  });

  testWidgets('未登录点「我的」头部去登录页而非资料页', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final auth = AuthProvider(secureStore: MemorySecureStore());
    final router = await pumpApp(tester, auth);

    router.go('/me');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.text('未登录'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('修改个人资料'), findsNothing);
    expect(find.text('超级展业'), findsOneWidget);
  });

  testWidgets('保存时登录已过期：清会话、提示并回登录页', (tester) async {
    SharedPreferences.setMockInitialValues(_sessionPrefs);
    final adapter = FakeAdapter((options, attempt) async {
      if (options.path == '/user/me') return jsonResponse(_meJson, 200);
      // 资料保存与 refresh 一律 401：服务端判会话失效
      return jsonResponse({'code': 10100, 'message': '登录已失效'}, 401);
    });
    final auth = _authWith(adapter);
    await auth.init();
    final router = await pumpApp(tester, auth);

    router.go('/profile');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('修改个人资料'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '新昵称');
    await tester.pump();
    await tester.tap(find.text('保存'));
    // 401 → 刷新失败清会话 → 提示并 go('/login')，再等退场动画结束移除资料页
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    expect(auth.loggedIn, isFalse);
    expect(adapter.countOf('/user/profile'), 1);
    expect(adapter.countOf('/user/refresh'), 1, reason: '刷新只尝试一次，不递归');
    expect(find.text('修改个人资料'), findsNothing);
    expect(find.text('登录已过期，请重新登录'), findsOneWidget);
    expect(find.text('超级展业'), findsOneWidget);
  });

  testWidgets('页内会话过期：路由守卫自动弹回登录页', (tester) async {
    SharedPreferences.setMockInitialValues(_sessionPrefs);
    final adapter = FakeAdapter((options, attempt) async {
      if (options.path == '/user/me') return jsonResponse(_meJson, 200);
      return jsonResponse({'code': 10100, 'message': '登录已失效'}, 401);
    });
    final auth = _authWith(adapter);
    await auth.init();
    final router = await pumpApp(tester, auth);

    router.go('/profile');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // 模拟会话在页内失效被清（如后台刷新失败）：
    // auth 是路由 refreshListenable，/profile 的 redirect 随即弹回登录页
    await auth.logout();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('修改个人资料'), findsNothing);
    expect(find.text('超级展业'), findsOneWidget);
  });
}
