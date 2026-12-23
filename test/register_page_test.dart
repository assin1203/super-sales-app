import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kqw_app/core/api/user_api.dart';
import 'package:kqw_app/core/api_client.dart';
import 'package:kqw_app/core/auth_provider.dart';
import 'package:kqw_app/core/slider_captcha.dart';
import 'package:kqw_app/core/theme.dart';
import 'package:kqw_app/pages/login_page.dart';
import 'package:kqw_app/pages/register_page.dart';

import 'support/fake_http_adapter.dart';
import 'support/memory_secure_store.dart';

/// 注册页：推广码必填、注册成功自动登录、已注册/推广码无效留在本页
void main() {
  final calls = <RequestOptions>[];

  FakeAdapter okAdapter() => FakeAdapter((options, attempt) async {
        calls.add(options);
        if (options.path == '/user/register') {
          return jsonResponse({
            'user': {'id': '9', 'phone': '13800000009', 'nickname': '李四', 'level': 1},
            'inviteCode': 'NEWCODE8',
          }, 201);
        }
        if (options.path == '/common/sms/send') {
          return jsonResponse({'expireSeconds': 300}, 200);
        }
        if (options.path == '/user/login') {
          return jsonResponse({
            'accessToken': 'access-token',
            'refreshToken': 'refresh-token',
            'user': {'id': '9', 'phone': '13800000009', 'nickname': '李四', 'level': 1},
          }, 200);
        }
        return jsonResponse({'code': 40400, 'message': '未打桩的请求'}, 404);
      });

  setUp(() {
    calls.clear();
    api.dio.httpClientAdapter = okAdapter();
  });

  Future<AuthProvider> pumpRegister(WidgetTester tester) async {
    // 注册表单比默认 800x600 视口高，放大视口避免按钮在屏幕外
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({});
    final auth = AuthProvider(
      client: api,
      users: UserApi(client: api),
      secureStore: MemorySecureStore(),
    );
    final router = GoRouter(
      initialLocation: '/register',
      routes: [
        GoRoute(path: '/register', builder: (_, __) => RegisterPage(userApi: UserApi(client: api))),
        GoRoute(path: '/login', builder: (_, __) => const Scaffold(body: Text('登录页'))),
        GoRoute(path: '/', builder: (_, __) => const Scaffold(body: Text('首页'))),
      ],
    );
    await tester.pumpWidget(ChangeNotifierProvider<AuthProvider>.value(
      value: auth,
      child: MaterialApp.router(theme: kqwTheme, routerConfig: router),
    ));
    await tester.pumpAndSettle();
    return auth;
  }

  /// 滑块是自绘拼图，测试里直接触发它的通过回调，等价于用户拖到位
  Future<void> passCaptcha(WidgetTester tester) async {
    final captcha = tester.widget<SliderCaptcha>(find.byType(SliderCaptcha));
    captcha.onComplete?.call();
    await tester.pumpAndSettle();
  }

  /// 表单顺序：手机号 / 短信验证码 / 密码 / 确认密码 / 推广码
  Future<void> fillForm(
    WidgetTester tester, {
    String phone = '13800000009',
    String code = '123456',
    String password = 'Passw0rd',
    String? confirm,
    String invite = 'k7qx2m9a',
  }) async {
    await tester.enterText(find.byType(TextFormField).at(0), phone);
    await tester.enterText(find.byType(TextFormField).at(1), code);
    await tester.enterText(find.byType(TextFormField).at(2), password);
    await tester.enterText(find.byType(TextFormField).at(3), confirm ?? password);
    await tester.enterText(find.byType(TextFormField).at(4), invite);
    await tester.pumpAndSettle();
  }

  Future<void> tapSubmit(WidgetTester tester) async {
    await tester.tap(find.text('注册并登录'));
    await tester.pumpAndSettle();
  }

  testWidgets('推广码为空：被表单校验拦下，一条注册请求都不发', (tester) async {
    await pumpRegister(tester);
    await fillForm(tester, invite: '');
    await passCaptcha(tester);
    await tapSubmit(tester);

    expect(find.text('请填写推广码'), findsOneWidget);
    expect(calls.where((c) => c.path == '/user/register'), isEmpty);
    // 仍停在注册页，没进首页
    expect(find.text('首页'), findsNothing);
  });

  testWidgets('推广码小写 + 前后空格：注册请求仍带大写码，成功后自动登录进首页', (tester) async {
    final auth = await pumpRegister(tester);
    await fillForm(tester, invite: ' k7qx2m9a ');
    await passCaptcha(tester);
    await tapSubmit(tester);

    final reg = calls.where((c) => c.path == '/user/register').toList();
    expect(reg, hasLength(1));
    expect((reg.single.data as Map)['inviteCode'], 'K7QX2M9A');
    expect((reg.single.data as Map)['phone'], '13800000009');
    expect((reg.single.data as Map)['code'], '123456');

    // 注册接口不签发 token：随后用同一组凭证静默登录
    final login = calls.where((c) => c.path == '/user/login').toList();
    expect(login, hasLength(1));
    expect((login.single.data as Map)['password'], 'Passw0rd');
    expect(auth.loggedIn, isTrue);
    expect(find.text('首页'), findsOneWidget);
  });

  testWidgets('手机号已注册：展示服务端文案并留在注册页，不自动登录', (tester) async {
    await pumpRegister(tester);
    api.dio.httpClientAdapter = FakeAdapter((options, attempt) async {
      calls.add(options);
      if (options.path == '/user/register') {
        return jsonResponse({'code': 40901, 'message': '该手机号已注册'}, 409);
      }
      return jsonResponse({'code': 40400, 'message': '未打桩的请求'}, 404);
    });

    await fillForm(tester);
    await passCaptcha(tester);
    await tapSubmit(tester);

    expect(find.text('该手机号已注册'), findsOneWidget);
    expect(calls.where((c) => c.path == '/user/login'), isEmpty);
    expect(find.text('首页'), findsNothing);
  });

  testWidgets('推广码无效：展示服务端文案，不发起登录', (tester) async {
    await pumpRegister(tester);
    api.dio.httpClientAdapter = FakeAdapter((options, attempt) async {
      calls.add(options);
      if (options.path == '/user/register') {
        return jsonResponse({'code': 40001, 'message': '推广码无效'}, 400);
      }
      return jsonResponse({'code': 40400, 'message': '未打桩的请求'}, 404);
    });

    await fillForm(tester);
    await passCaptcha(tester);
    await tapSubmit(tester);

    expect(find.text('推广码无效'), findsOneWidget);
    expect(calls.where((c) => c.path == '/user/login'), isEmpty);
  });

  testWidgets('两次密码不一致：校验拦下，不发注册请求', (tester) async {
    await pumpRegister(tester);
    await fillForm(tester, confirm: 'Passw0rd2');
    await passCaptcha(tester);
    await tapSubmit(tester);

    expect(find.text('两次输入的密码不一致'), findsOneWidget);
    expect(calls.where((c) => c.path == '/user/register'), isEmpty);
  });

  testWidgets('验证码为空：被表单校验拦下，一条注册请求都不发', (tester) async {
    await pumpRegister(tester);
    await fillForm(tester, code: '');
    await passCaptcha(tester);
    await tapSubmit(tester);

    expect(find.text('请输入短信验证码'), findsOneWidget);
    expect(calls.where((c) => c.path == '/user/register'), isEmpty);
  });

  testWidgets('验证码不足 6 位：被表单校验拦下', (tester) async {
    await pumpRegister(tester);
    await fillForm(tester, code: '123');
    await passCaptcha(tester);
    await tapSubmit(tester);

    expect(find.text('请输入 6 位数字验证码'), findsOneWidget);
    expect(calls.where((c) => c.path == '/user/register'), isEmpty);
  });

  testWidgets('获取验证码：调 /common/sms/send 并进入 60s 倒计时，结束后恢复可点', (tester) async {
    await pumpRegister(tester);
    await tester.enterText(find.byType(TextFormField).at(0), '13800000009');
    await tester.pumpAndSettle();

    await tester.tap(find.text('获取验证码'));
    // 倒计时是周期 Timer，不能 pumpAndSettle（会一路把倒计时跑完）；逐帧等异步响应
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    final sent = calls.where((c) => c.path == '/common/sms/send').toList();
    expect(sent, hasLength(1));
    expect((sent.single.data as Map)['phone'], '13800000009');
    expect(find.text('59s 后重发'), findsOneWidget);

    // 走完剩余 59s：倒计时归零、Timer 自行取消，按钮恢复「获取验证码」
    await tester.pump(const Duration(seconds: 59));
    expect(find.text('获取验证码'), findsOneWidget);
  });

  testWidgets('登录页有「立即注册」入口', (tester) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final auth = AuthProvider(secureStore: MemorySecureStore());
    final router = GoRouter(
      initialLocation: '/login',
      routes: [
        GoRoute(path: '/login', builder: (_, __) => const LoginPage()),
        GoRoute(path: '/register', builder: (_, __) => const RegisterPage()),
      ],
    );
    await tester.pumpWidget(ChangeNotifierProvider<AuthProvider>.value(
      value: auth,
      child: MaterialApp.router(theme: kqwTheme, routerConfig: router),
    ));
    await tester.pumpAndSettle();

    expect(find.text('还没有账号？立即注册'), findsOneWidget);
    await tester.tap(find.text('还没有账号？立即注册'));
    await tester.pumpAndSettle();
    expect(find.text('注册并登录'), findsOneWidget);
    expect(find.text('推广码（必填）'), findsOneWidget);
  });
}
