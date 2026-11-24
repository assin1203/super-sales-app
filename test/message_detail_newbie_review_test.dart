import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kqw_app/core/api_client.dart';
import 'package:kqw_app/core/theme.dart';
import 'package:kqw_app/pages/message_detail_page.dart';

/// 打桩的 HTTP 适配器：GET `/message/:id` 回详情，POST `/pos/newbie/review` 回审核结果
class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter({required this.detail, Map<String, dynamic>? reviewResult})
      : reviewResult = reviewResult ??
            const {
              'sn': 'SN-A',
              'action': 'approve',
              'settled': true,
              'role': 'installer',
              'message': '已达标通过，奖励积分按规则发放',
            };

  final Map<String, dynamic> detail;
  final Map<String, dynamic> reviewResult;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final isReview = options.method == 'POST' && options.path.contains('/pos/newbie/review');
    return ResponseBody.fromString(
      jsonEncode(isReview ? reviewResult : detail),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// 达标申请消息正文：与详情卡片逐项重复的那段通知文字
const _notifyContent =
    '机身编号 SN-A 的机器（小李家便利店）提交了达标申请，累计流水 1280.00 / 门槛 1000.00，'
    '请打开 App 查看详情。';

Map<String, dynamic> _newbieDetail({
  bool canReview = true,
  String status = 'pending',
  String statusName = '待处理',
}) =>
    {
      'id': '11',
      'type': 'NEWBIE_SUBMIT',
      'typeName': '达标申请',
      'title': '有新的达标申请',
      'content': _notifyContent,
      'read': false,
      'createdAt': DateTime(2026, 11, 20, 18).toIso8601String(),
      'newbie': {
        'sn': 'SN-A',
        'model': 'LK-8800',
        'merchantName': '小李家便利店',
        'amount': '1280.00',
        'target': '1000.00',
        'dueAt': '2026-11-26T09:00:00.000Z',
        'submittedAt': '2026-11-20T09:00:00.000Z',
        'qualifiedAt': null,
        'rejectReason': null,
        'myRole': 'installer',
        'status': status,
        'statusName': statusName,
        'canReview': canReview,
      },
    };

Future<_FakeAdapter> _pumpDetail(
  WidgetTester tester,
  Map<String, dynamic> payload,
) async {
  final adapter = _FakeAdapter(detail: payload);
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
  return adapter;
}

/// 等弹窗 / 请求的异步与动画落地
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  testWidgets('达标申请消息：卡片字段齐全，重复正文不再渲染', (tester) async {
    await _pumpDetail(tester, _newbieDetail());

    expect(find.text('达标申请信息'), findsOneWidget);
    expect(find.text('SN-A'), findsOneWidget);
    expect(find.text('小李家便利店'), findsOneWidget);
    expect(find.text('¥1280.00 / 门槛 ¥1000.00'), findsOneWidget);
    expect(find.text('待处理'), findsOneWidget);

    // 与卡片重复的通知正文没了
    expect(find.textContaining('请打开 App 查看详情'), findsNothing);
    expect(find.textContaining('提交了达标申请'), findsNothing);

    // 有处理权 → 两个按钮都在
    expect(find.text('通过达标'), findsOneWidget);
    expect(find.text('驳回'), findsOneWidget);
  });

  testWidgets('通过达标：确认后提交 approve，不带 reason', (tester) async {
    final adapter = await _pumpDetail(tester, _newbieDetail());

    await tester.tap(find.text('通过达标'));
    await _settle(tester);
    expect(find.text('通过后立即达标并发放奖励，不再等待对方确认。确认通过？'), findsOneWidget);

    await tester.tap(find.text('确认通过'));
    await _settle(tester);

    final posts = adapter.requests.where((r) => r.method == 'POST').toList();
    expect(posts, hasLength(1));
    expect(posts.single.path, '/pos/newbie/review');
    expect(posts.single.data, {'sn': 'SN-A', 'action': 'approve'});
    expect(find.text('已达标通过，奖励积分按规则发放'), findsOneWidget);
  });

  testWidgets('驳回：原因未填不提交，填了才发 reject + reason', (tester) async {
    final adapter = await _pumpDetail(tester, _newbieDetail());

    await tester.tap(find.text('驳回'));
    await _settle(tester);
    expect(find.text('驳回达标申请'), findsOneWidget);

    // 空原因点确认：报错且不发请求
    await tester.tap(find.text('确认驳回'));
    await _settle(tester);
    expect(find.text('请填写驳回原因'), findsOneWidget);
    expect(adapter.requests.where((r) => r.method == 'POST'), isEmpty);

    await tester.enterText(find.byType(TextField), '流水未达门槛');
    await tester.tap(find.text('确认驳回'));
    await _settle(tester);

    final posts = adapter.requests.where((r) => r.method == 'POST').toList();
    expect(posts, hasLength(1));
    expect(posts.single.path, '/pos/newbie/review');
    expect(posts.single.data, {'sn': 'SN-A', 'action': 'reject', 'reason': '流水未达门槛'});
  });

  testWidgets('已处理（无处理权）：只展示状态，不给按钮', (tester) async {
    await _pumpDetail(
      tester,
      _newbieDetail(canReview: false, status: 'qualified', statusName: '已达标'),
    );

    expect(find.text('达标申请信息'), findsOneWidget);
    expect(find.text('已达标'), findsOneWidget);
    expect(find.text('通过达标'), findsNothing);
    expect(find.text('驳回'), findsNothing);
  });
}
