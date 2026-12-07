import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kqw_app/core/api_client.dart';
import 'package:kqw_app/core/api/team_api.dart';

import 'support/fake_http_adapter.dart';

/// 后端 `GET /team/upgrade-prompt` 在「没有待定冻结奖励 / 已升级 / 没房间」时
/// 返回的是 **200 空体**（Nest 对 `return null` 的响应），不是 `{"...": null}`。
///
/// 空体落到 dio 手里是空字符串，若直接 `as Map<String, dynamic>?` 会抛
/// `TypeError`，调用方（升级邀请消息）只会走到通用 catch，用户看到
/// 「加载升级信息失败，请稍后重试」——消息本身是过期的，本该提示「已失效」。
void main() {
  late ApiClient client;
  late TeamApi api;

  setUp(() {
    client = ApiClient()..accessToken = 'token';
    client.dio.httpClientAdapter = FakeAdapter(
      (options, attempt) async => ResponseBody.fromString(
        '',
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      ),
    );
    api = TeamApi(client: client);
  });

  test('线上真实形态：200 空体且没有 content-type，同样解析成 null', () async {
    final bare = ApiClient()..accessToken = 'token';
    bare.dio.httpClientAdapter = FakeAdapter(
      (options, attempt) async => ResponseBody.fromString('', 200),
    );

    expect(await bare.get<Map<String, dynamic>?>('/team/upgrade-prompt'), isNull);
    expect(await TeamApi(client: bare).upgradePrompt(), isNull);
  });

  test('接口返回空体：upgradePrompt() 解析成 null，不抛类型错误', () async {
    final prompt = await api.upgradePrompt();
    expect(prompt, isNull);
  });

  test('接口返回空体：可空返回类型统一按 null 处理', () async {
    final json = await client.get<Map<String, dynamic>?>('/team/upgrade-prompt');
    expect(json, isNull);
  });

  test('接口返回空体：非空返回类型仍按契约不符抛 ApiException', () async {
    await expectLater(
      () => client.get<Map<String, dynamic>>('/team/upgrade-prompt'),
      throwsA(isA<ApiException>().having(
        (e) => e.message,
        'message',
        contains('服务端未返回数据'),
      )),
    );
  });
}
