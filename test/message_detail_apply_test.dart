import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kqw_app/core/api_client.dart';
import 'package:kqw_app/core/theme.dart';
import 'package:kqw_app/pages/message_detail_page.dart';

/// 打桩的 HTTP 适配器：只回 `/message/:id`
class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.payload);

  final Map<String, dynamic> payload;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      jsonEncode(payload),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// 装机申请消息正文：与详情卡片逐项重复的那段通知文字
const _notifyContent =
    '15604049718（15604049718）提交了装机申请，单号 POS20261121135215KOU82MU3；'
    '使用人 张老师；地区 山西省阳泉市郊区；提交时间 2026-11-21 13:52，请打开 App 查看详情。';

Map<String, dynamic> _applyDetail() => {
      'id': '9',
      'type': 'TEAM_MACHINE_APPLY',
      'typeName': '装机申请',
      'title': '有新的装机申请',
      'content': _notifyContent,
      'read': false,
      'createdAt': DateTime(2026, 11, 21, 21, 52).toIso8601String(),
      'apply': {
        'applyId': '7001',
        'requestNo': 'POS20261121135215KOU82MU3',
        'statusName': '待处理',
        'contactName': '张老师',
        'phone': '15604049718',
        'merchantName': '',
        'region': '山西省阳泉市郊区',
        'address': '公开课我们',
        'machineNo': '',
        'brand': '',
        'typeName': '',
        'submittedAt': '2026-11-21T13:52:00.000Z',
        'applicant': {'nickname': '15604049718', 'phone': '15604049718', 'level': 0},
      },
    };

Map<String, dynamic> _systemDetail() => {
      'id': '10',
      'type': 'SYSTEM',
      'typeName': '系统通知',
      'title': '系统维护通知',
      'content': '今晚 22:00 起停机维护约 30 分钟。',
      'read': false,
      'createdAt': DateTime(2026, 11, 21, 9).toIso8601String(),
      'apply': null,
    };

Future<void> _pumpDetail(WidgetTester tester, Map<String, dynamic> payload) async {
  final adapter = _FakeAdapter(payload);
  api.dio.options.baseUrl = 'http://test.local';
  api.dio.httpClientAdapter = adapter;

  await tester.pumpWidget(
    MaterialApp(
      theme: kqwTheme,
      home: MessageDetailPage(messageId: '${payload['id']}'),
    ),
  );
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

void main() {
  testWidgets('装机申请消息：正文与卡片重复，不再渲染那段通知文字', (tester) async {
    await _pumpDetail(tester, _applyDetail());

    // 卡片在
    expect(find.text('装机申请信息'), findsOneWidget);
    expect(find.text('POS20261121135215KOU82MU3'), findsOneWidget);
    expect(find.text('张老师'), findsOneWidget);
    expect(find.text('山西省阳泉市郊区'), findsOneWidget);

    // 重复正文没了
    expect(find.textContaining('请打开 App 查看详情'), findsNothing);
    expect(find.textContaining('提交了装机申请'), findsNothing);
  });

  testWidgets('没有关联申请的消息：正文照常显示', (tester) async {
    await _pumpDetail(tester, _systemDetail());

    expect(find.text('系统维护通知'), findsOneWidget);
    expect(find.text('今晚 22:00 起停机维护约 30 分钟。'), findsOneWidget);
    expect(find.text('装机申请信息'), findsNothing);
  });
}
