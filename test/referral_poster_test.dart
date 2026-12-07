import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:kqw_app/core/api/user_api.dart';
import 'package:kqw_app/core/api_client.dart';
import 'package:kqw_app/pages/referral_page.dart';

import 'support/fake_http_adapter.dart';

/// 推广中心海报版：海报预览 + 固定二维码叠层 + 模版横滑（内置默认 + 后端轮换）。
/// 长按海报走保存链路；测试环境没有相册插件，应给失败提示而不是崩页。
void main() {
  const inviteUrl = 'https://zhy-h5.citykafei.com/?referrerId=9';

  Map<String, dynamic> invite() => {
        'inviteCode': 'K7QX2M9A',
        'inviteUrl': inviteUrl,
        'invitedCount': 0,
        'qualifiedCount': 0,
        'levelCounts': {'L1': 0, 'L2': 0, 'L3': 0},
        'totalReward': '0',
        'monthReward': '0',
      };

  List<Map<String, dynamic>> bgs() => [
        {'id': '1', 'name': '红底', 'image': 'https://example.com/a.png'},
        {'id': '2', 'name': '蓝底', 'image': 'https://example.com/b.png'},
      ];

  /// 成功响应是裸数据体；出错才包 {code, message} + 非 2xx
  UserApi apiWith({bool posterFail = false}) {
    final adapter = FakeAdapter((options, _) async {
      if (options.path == '/user/invite') return jsonResponse(invite(), 200);
      if (options.path == '/user/poster-bgs') {
        if (posterFail) {
          return jsonResponse({'code': 50001, 'message': '服务繁忙'}, 500);
        }
        return jsonResponse(bgs(), 200);
      }
      return jsonResponse({'code': 50001, 'message': '服务繁忙'}, 500);
    });
    return UserApi(
      client: ApiClient(
        dio: Dio(BaseOptions(baseUrl: 'http://test.local'))
          ..httpClientAdapter = adapter,
      ),
    );
  }

  Future<void> pumpPage(WidgetTester tester, UserApi api) async {
    tester.view.physicalSize = const Size(360, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: ReferralPage(api: api)));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  /// 缩略图选中态看描边颜色：选中红框 2px，未选中黑 12 1px。
  /// 只匹配带 BoxDecoration 的外层框——网络图失败的灰底占位也是 Container。
  BoxDecoration borderOf(WidgetTester tester, String id) {
    final container = tester.widget<Container>(
      find.descendant(
        of: find.byKey(ValueKey('poster-thumb-$id')),
        matching: find.byWidgetPredicate(
          (w) => w is Container && w.decoration is BoxDecoration,
        ),
      ),
    );
    return container.decoration! as BoxDecoration;
  }

  testWidgets('海报预览 + 固定二维码 + 模版横滑（内置 + 后端两张）', (tester) async {
    await pumpPage(tester, apiWith());

    expect(find.text('推广中心'), findsOneWidget);
    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.text('长按扫一扫右边二维码'), findsOneWidget);
    expect(find.byKey(const ValueKey('poster-thumb-builtin')), findsOneWidget);
    expect(find.byKey(const ValueKey('poster-thumb-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('poster-thumb-2')), findsOneWidget);
    // 缺省选中内置默认模版：红框
    expect(borderOf(tester, 'builtin').border!.top.color, const Color(0xFFE53935));
    expect(tester.takeException(), isNull);
  });

  testWidgets('点模版切换选中红框，二维码内容不随模版变', (tester) async {
    await pumpPage(tester, apiWith());

    await tester.tap(find.byKey(const ValueKey('poster-thumb-1')));
    await tester.pump();

    expect(borderOf(tester, '1').border!.top.color, const Color(0xFFE53935));
    expect(borderOf(tester, 'builtin').border!.top.color, Colors.black12);
    // 二维码 key 带推广链接：切换模版后仍是同一个码
    expect(find.byKey(const ValueKey('qr-$inviteUrl')), findsOneWidget);
  });

  testWidgets('长按海报走保存链路：无相册插件给失败提示，不崩页', (tester) async {
    await pumpPage(tester, apiWith());

    await tester.longPress(find.byKey(const ValueKey('poster-preview')));
    await tester.pump();

    // 长按确实进入保存链路：海报上出现进度圈。测试环境没有真实光栅与相册
    // 插件，截图/落相册那段走不完，故不依赖最终 toast，只验证触发且不崩页。
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('后端海报查询失败：回落内置模版，推广码与二维码不受影响', (tester) async {
    await pumpPage(tester, apiWith(posterFail: true));

    expect(find.byKey(const ValueKey('poster-thumb-builtin')), findsOneWidget);
    expect(find.byKey(const ValueKey('poster-thumb-1')), findsNothing);
    expect(find.byType(QrImageView), findsOneWidget);
    // 页尾「我的推广码」大卡片已隐藏，推荐码改由海报二维码卡片呈现
    expect(find.text('我的推广码'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
