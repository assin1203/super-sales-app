import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kqw_app/core/robot_chat_api.dart';
import 'package:kqw_app/pages/robot_chat_page.dart';

import 'support/fake_http_adapter.dart';

/// 本地机器人客服（ai-customer-service）客户端与整页会话。
///
/// 响应外壳 `{code, message, data}`：code=0 成功；对话答案在 data.answer，
/// handoff=true 表示知识库外拒答（话术里带「联系管理员」）。
void main() {
  RobotChatApi apiWith(FakeAdapter adapter) => RobotChatApi(
        dio: Dio(BaseOptions(baseUrl: 'http://test.local'))
          ..httpClientAdapter = adapter,
      );

  Map<String, dynamic> chatData({String? answer}) => {
        'code': 0,
        'message': 'ok',
        'data': {
          'sessionId': 's1',
          'answer': answer ?? '退款审核通过后 3 个工作日内原路退回。\n来源：《退款与售后政策》',
          'handoff': false,
          'sources': [
            {'title': '退款与售后政策', 'score': 0.71},
          ],
        },
      };

  test('chat 解析答案与来源', () async {
    final api = apiWith(FakeAdapter((options, _) async {
      expect(options.path, '/api/chat');
      return jsonResponse(chatData(), 200);
    }));

    final res = await api.chat(sessionId: 's1', message: '退款几天到账？');
    expect(res.answer, contains('3 个工作日'));
    expect(res.handoff, isFalse);
    expect(res.sources, ['退款与售后政策']);
  });

  test('知识库外拒答：handoff=true 原样带出', () async {
    final api = apiWith(FakeAdapter((options, _) async {
      return jsonResponse({
        'code': 0,
        'message': 'ok',
        'data': {
          'sessionId': 's1',
          'answer': '抱歉，这个问题不在我的知识库范围内……请联系管理员处理。',
          'handoff': true,
          'sources': [],
        },
      }, 200);
    }));

    final res = await api.chat(sessionId: 's1', message: '今天股票行情');
    expect(res.handoff, isTrue);
    expect(res.answer, contains('联系管理员'));
  });

  test('非 0 code 与连接失败都转成可展示的 RobotChatException', () async {
    final busy = apiWith(FakeAdapter((options, _) async =>
        jsonResponse({'code': 50001, 'message': '服务繁忙'}, 500)));
    await expectLater(
      busy.chat(sessionId: 's1', message: 'hi'),
      throwsA(isA<RobotChatException>()
          .having((e) => e.message, 'message', '服务繁忙')),
    );

    final down = apiWith(FakeAdapter((options, _) async {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
        message: 'no network',
      );
    }));
    await expectLater(
      down.chat(sessionId: 's1', message: 'hi'),
      throwsA(isA<RobotChatException>()
          .having((e) => e.message, 'message', contains('连不上客服服务'))),
    );
  });

  testWidgets('整页会话：发问上屏并展示服务回答', (tester) async {
    final api = apiWith(FakeAdapter((options, _) async {
      if (options.path == '/api/chat') return jsonResponse(chatData(), 200);
      return jsonResponse({'code': 50001, 'message': '服务繁忙'}, 500);
    }));

    await tester.pumpWidget(MaterialApp(
      home: RobotChatPage(sessionId: 's1', api: api),
    ));
    // 页面标题 + 开场问候
    expect(find.text('智能助手'), findsOneWidget);
    expect(find.textContaining('智能助手，有问题直接问我'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '退款几天到账？');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();
    // 用户气泡与服务回答气泡都在
    expect(find.text('退款几天到账？'), findsOneWidget);
    expect(find.textContaining('3 个工作日'), findsOneWidget);
  });

  testWidgets('服务不可达：错误作为机器人气泡展示，不崩页', (tester) async {
    final api = apiWith(FakeAdapter((options, _) async {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
        message: 'no network',
      );
    }));

    await tester.pumpWidget(MaterialApp(
      home: RobotChatPage(sessionId: 's1', api: api),
    ));
    await tester.enterText(find.byType(TextField), '在吗');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();
    expect(find.textContaining('连不上客服服务'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('消息区自动定位到最新回复，不留在顶部', (tester) async {
    // 长回答把内容撑出视口，才能验证「跟到最新」而不是巧合停在底部
    final longAnswer = List.filled(24, '退款审核通过后 3 个工作日内原路退回。').join('\n');
    final api = apiWith(FakeAdapter(
        (options, _) async => jsonResponse(chatData(answer: longAnswer), 200)));

    await tester.pumpWidget(MaterialApp(
      home: RobotChatPage(sessionId: 's1', api: api),
    ));
    await tester.enterText(find.byType(TextField), '退款几天到账？');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();

    final scrollable = tester.state<ScrollableState>(find.descendant(
      of: find.byKey(const ValueKey('robot-messages')),
      matching: find.byType(Scrollable),
    ));
    expect(scrollable.position.maxScrollExtent, greaterThan(0),
        reason: '长回答应超出视口');
    expect(scrollable.position.pixels,
        moreOrLessEquals(scrollable.position.maxScrollExtent, epsilon: 1));
  });
}
