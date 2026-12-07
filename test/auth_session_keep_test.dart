import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kqw_app/core/api/user_api.dart';
import 'package:kqw_app/core/api_client.dart';
import 'package:kqw_app/core/auth_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_http_adapter.dart';
import 'support/memory_secure_store.dart';

/// 「升级 / 重启后不要求重新登录」的回归用例。
///
/// 背景：服务端 refresh 是「单会话 + 重用检测」——同一个旧 refresh 被并发轮换
/// 会判定 token 盗用并作废整个会话。历史实现里 `AuthProvider` 启动时会自己
/// `POST /user/refresh` 轮换，与首屏请求的 401 刷新撞在一起，于是装完新包一打开
/// 就被踢下线。这里锁定两条约束：
///   1. 启动校验不主动轮换（只打 `GET /user/me`）；
///   2. 轮换必须单飞，网络错误不清本地登录态。
const _userJson = {'id': '90', 'phone': '13800000000', 'nickname': '测试', 'level': 1};

const _loginError = {'code': 10100, 'message': '未登录或登录已失效，请重新登录'};
const _refreshError = {'code': 10102, 'message': '登录凭证无效，请重新登录'};

({ApiClient client, AuthProvider provider}) _build(
  FakeAdapter adapter,
  MemorySecureStore store,
) {
  final client = ApiClient();
  client.dio.httpClientAdapter = adapter;
  final provider = AuthProvider(
    client: client,
    users: UserApi(client: client),
    secureStore: store,
  );
  return (client: client, provider: provider);
}

MemorySecureStore _loggedInStore() => MemorySecureStore({
      'kqw.access_token': 'old-access',
      'kqw.refresh_token': 'old-refresh',
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('启动校验只打 /user/me，不主动轮换 refresh', () async {
    final adapter = FakeAdapter((options, attempt) async {
      if (options.path == '/user/me') return jsonResponse(_userJson, 200);
      return jsonResponse({'path': options.path}, 200);
    });
    final store = _loggedInStore();
    final (:client, :provider) = _build(adapter, store);

    await provider.init();
    await pumpEventQueue();

    expect(provider.loggedIn, isTrue);
    expect(adapter.countOf('/user/me'), 1);
    expect(adapter.countOf('/user/refresh'), 0,
        reason: '启动时轮换会与首屏 401 刷新并发，命中服务端重用检测后整会话作废');
    expect(store.values['kqw.refresh_token'], 'old-refresh', reason: '没有轮换就不该换令牌');
    expect(client.accessToken, 'old-access');
  });

  test('access 过期：401 触发轮换一次、重放成功，登录态保持', () async {
    final adapter = FakeAdapter((options, attempt) async {
      if (options.path == '/user/refresh') {
        return jsonResponse(
          {'accessToken': 'new-access', 'refreshToken': 'new-refresh', 'expiresAt': 0},
          200,
        );
      }
      if (options.headers['Authorization'] == 'Bearer new-access') {
        return jsonResponse(_userJson, 200);
      }
      return jsonResponse(_loginError, 401);
    });
    final store = _loggedInStore();
    final (:client, :provider) = _build(adapter, store);

    await provider.init();
    await pumpEventQueue();

    expect(adapter.countOf('/user/refresh'), 1, reason: '整个启动过程只轮换一次');
    expect(adapter.countOf('/user/me'), 2, reason: '首发 401 + 刷新后重放');
    expect(provider.loggedIn, isTrue);
    expect(client.accessToken, 'new-access');
    expect(store.values['kqw.refresh_token'], 'new-refresh');
  });

  test('启动校验与业务请求并发 401 时仍只轮换一次', () async {
    final adapter = FakeAdapter((options, attempt) async {
      if (options.path == '/user/refresh') {
        // 让轮换耗时更久，确保业务请求确实撞在刷新窗口里
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return jsonResponse(
          {'accessToken': 'new-access', 'refreshToken': 'new-refresh', 'expiresAt': 0},
          200,
        );
      }
      if (options.headers['Authorization'] == 'Bearer new-access') {
        return jsonResponse(_userJson, 200);
      }
      return jsonResponse(_loginError, 401);
    });
    final store = _loggedInStore();
    final (:client, :provider) = _build(adapter, store);

    await provider.init();
    await Future.wait([
      client.get<Map<String, dynamic>>('/team/rooms'),
      client.get<Map<String, dynamic>>('/team/wait-queue'),
    ]);
    await pumpEventQueue();

    expect(adapter.countOf('/user/refresh'), 1, reason: '并发调用必须共用同一次轮换');
    expect(provider.loggedIn, isTrue);
  });

  test('refresh 被判失效（10102）才清会话', () async {
    final adapter = FakeAdapter((options, attempt) async {
      if (options.path == '/user/refresh') return jsonResponse(_refreshError, 401);
      return jsonResponse(_loginError, 401);
    });
    final store = _loggedInStore();
    final (:client, :provider) = _build(adapter, store);

    await provider.init();
    await pumpEventQueue();

    expect(provider.loggedIn, isFalse);
    expect(client.accessToken, isNull);
    expect(store.values, isEmpty, reason: '本地令牌一并清理');
  });

  test('刷新时网络不通不清会话（弱网不该被踢下线）', () async {
    final adapter = FakeAdapter((options, attempt) async {
      if (options.path == '/user/refresh') {
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
          message: 'no network',
        );
      }
      return jsonResponse(_loginError, 401);
    });
    final store = _loggedInStore();
    final (:client, :provider) = _build(adapter, store);

    await provider.init();
    await pumpEventQueue();

    expect(provider.loggedIn, isTrue, reason: 'ApiException(-1) 保留登录态等下次请求重试');
    expect(store.values['kqw.refresh_token'], 'old-refresh');
    expect(client.accessToken, 'old-access');
  });
}
