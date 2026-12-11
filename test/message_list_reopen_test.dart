import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kqw_app/core/api_client.dart';
import 'package:kqw_app/core/app_router.dart';
import 'package:kqw_app/core/auth_provider.dart';
import 'package:kqw_app/core/theme.dart';

import 'support/memory_secure_store.dart';

/// 桩消息列表 / 详情 / 未读数：详情接口一打开就把这条当作已读，
/// 用来验证「看过的消息还能再次点进去看」。
class _MessageAdapter implements HttpClientAdapter {
  _MessageAdapter({this.read = false}) : unread = read ? 0 : 1;

  bool read;

  /// 后端未读数：详情被打开后归零
  int unread;

  final List<RequestOptions> requests = [];

  Map<String, dynamic> get _message => {
        'id': '9',
        'type': 'SYSTEM',
        'typeName': '系统通知',
        'title': '系统维护通知',
        'content': '今晚 23:00 停机维护，请提前处理订单',
        'read': read,
        'createdAt': DateTime(2026, 11, 21, 9).toIso8601String(),
      };

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final headers = {Headers.contentTypeHeader: [Headers.jsonContentType]};
    final path = options.path;

    if (path.endsWith('/message/list')) {
      return ResponseBody.fromString(
        jsonEncode({
          'list': [_message],
          'total': 1,
          'pageNum': 1,
          'pageSize': 20,
          'unread': unread,
        }),
        200,
        headers: headers,
      );
    }
    if (path.endsWith('/message/unread-count')) {
      return ResponseBody.fromString(jsonEncode({'unread': unread}), 200, headers: headers);
    }
    if (path.endsWith('/message/9')) {
      // 打开详情即已读（与后端 detail 接口一致）
      read = true;
      unread = 0;
      return ResponseBody.fromString(jsonEncode(_message), 200, headers: headers);
    }
    return ResponseBody.fromString(
      jsonEncode({'message': 'not stubbed'}),
      500,
      headers: headers,
    );
  }

  @override
  void close({bool force = false}) {}
}

_MessageAdapter _useAdapter(WidgetTester tester, _MessageAdapter adapter) {
  tester.view.physicalSize = const Size(1080, 2600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final original = api.dio.httpClientAdapter;
  api.dio.httpClientAdapter = adapter;
  addTearDown(() => api.dio.httpClientAdapter = original);
  return adapter;
}

Future<void> _pumpMessages(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({
    'kqw.access_token': 'test-access',
    'kqw.refresh_token': 'test-refresh',
    'kqw.user': jsonEncode({'id': '1', 'phone': '13800000001', 'nickname': null, 'level': 1}),
  });
  final auth = AuthProvider(secureStore: MemorySecureStore());
  await auth.init();

  final router = appRouter(auth);
  router.go('/messages');
  await tester.pumpWidget(
    ChangeNotifierProvider<AuthProvider>.value(
      value: auth,
      child: MaterialApp.router(theme: kqwTheme, routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('已读消息仍能点进详情', (tester) async {
    _useAdapter(tester, _MessageAdapter(read: true));
    await _pumpMessages(tester);

    expect(find.text('系统维护通知'), findsOneWidget);
    await tester.tap(find.text('系统维护通知'));
    await tester.pumpAndSettle();

    expect(find.text('消息详情'), findsOneWidget);
    expect(find.text('今晚 23:00 停机维护，请提前处理订单'), findsWidgets);
  });

  testWidgets('未读筛选里读完消息不消失，未读数归零还能再点开', (tester) async {
    _useAdapter(tester, _MessageAdapter());
    await _pumpMessages(tester);
    expect(find.text('未读 1'), findsOneWidget);

    // 切到「未读」筛选
    await tester.tap(find.text('未读 1'));
    await tester.pumpAndSettle();
    expect(find.text('系统维护通知'), findsOneWidget);

    await tester.tap(find.text('系统维护通知'));
    await tester.pumpAndSettle();
    expect(find.text('消息详情'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();

    // 已读后仍留在列表里，可以直接再点进去看
    expect(find.text('系统维护通知'), findsOneWidget, reason: '读过的消息不该从列表消失');
    expect(find.text('未读 1'), findsNothing, reason: '未读数已按后端刷新为 0');

    await tester.tap(find.text('系统维护通知'));
    await tester.pumpAndSettle();
    expect(find.text('消息详情'), findsOneWidget, reason: '已读消息可以再次进入详情');
  });
}
