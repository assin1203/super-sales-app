import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kqw_app/core/models/team_room.dart';
import 'package:kqw_app/core/widgets/crown_icon.dart';
import 'package:kqw_app/features/team/room_detail_view.dart';

/// 皇冠图片资源的查找器：按资产名匹配 Image，不数框架内部的绘制节点
Finder _crownImage(CrownTone tone) => find.byWidgetPredicate((w) =>
    w is Image &&
    w.image is AssetImage &&
    (w.image as AssetImage).assetName == tone.assetName);

/// 座位板（参考图样式）：已占位是直接浮在红底上的头像 + 贡献值胶囊 + 姓名 /
/// 号码 / 入房时间（不套卡片），空位是白色虚线圆 + 圆内「空位」，两者在形状与内容上区分。
void main() {
  /// 1 个本人占位（seat 1，队长）+ 6 个空位（seat 2~7），覆盖 1+2+4 布局
  TeamRoom buildRoom({bool selfOnSeat1 = true, String contribution = '0'}) =>
      TeamRoom.fromJson({
        'id': '1',
        'roomNo': '1001',
        'status': 1,
        'statusName': '进行中',
        'round': 1,
        'level': 2,
        'memberCount': 1,
        'rewardPool': '100',
        'myPosition': selfOnSeat1 ? 1 : null,
        'positions': [
          {
            'seatNo': 1,
            'userId': '7',
            'nickname': '张三',
            'phone': '13812348001',
            'contribution': contribution,
            'joinedAt': '2026-11-20T10:00:00',
            'isLeader': true,
            'isSelf': selfOnSeat1,
          },
          for (var seat = 2; seat <= 7; seat++) {'seatNo': seat, 'userId': null},
        ],
      });

  Future<void> pumpRoom(WidgetTester tester, TeamRoom room) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(child: RoomDetailView(room: room)),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('空位与已占位座位同时存在时，样式与文案都不同', (tester) async {
    await pumpRoom(tester, buildRoom(contribution: '2'));

    // 已占位：姓名、号码、入房时间，没有空位标记
    expect(find.text('张三'), findsOneWidget);
    expect(find.text('13812348001'), findsOneWidget); // 本人明文
    expect(find.text('2026-11-20 10:00:00'), findsOneWidget);
    expect(find.text('队长'), findsOneWidget);

    // 空位 6 个：每个都是虚线圆，圆内写「空位」，不再有座位图标与第二行说明
    // 只数我们自己画的虚线圆环（框架内部也注册了一个 CustomPaint）
    expect(
      find.byWidgetPredicate((w) =>
          w is CustomPaint &&
          '${w.painter.runtimeType}'.contains('DashedCircle')),
      findsNWidgets(6),
    );
    expect(find.text('空位'), findsNWidgets(6));
    expect(find.text('待入座'), findsNothing);
    expect(find.byIcon(Icons.event_seat_outlined), findsNothing);

    // 已占位：黄色贡献值胶囊（左侧皇冠图标 + 贡献值数字），半压头像下缘
    expect(find.text('贡献值2'), findsOneWidget);
    expect(find.byKey(const ValueKey('crown.contribution')), findsOneWidget);
    // 胶囊里是深棕实心皇冠图片资源；队长头顶另有一顶金色皇冠
    expect(_crownImage(CrownTone.brown), findsOneWidget);
    expect(_crownImage(CrownTone.gold), findsOneWidget);

    // 空位不展示姓名/号码/时间这类成员信息
    expect(find.text('成员'), findsNothing);
  });

  testWidgets('贡献值为 0 的座位不显示贡献值胶囊', (tester) async {
    await pumpRoom(tester, buildRoom());

    expect(find.text('贡献值0'), findsNothing);
    expect(find.byKey(const ValueKey('crown.contribution')), findsNothing);
    // 队长皇冠与胶囊无关，仍然戴在头上
    expect(_crownImage(CrownTone.gold), findsOneWidget);
  });

  testWidgets('本人座位用更粗的白描边，其他人 2px', (tester) async {
    Finder avatarBorder(double width) => find.byWidgetPredicate((w) {
          if (w is! Container) return false;
          final deco = w.decoration;
          if (deco is! BoxDecoration) return false;
          final border = deco.border;
          return border is Border &&
              border.top.width == width &&
              border.top.color == Colors.white;
        });

    await pumpRoom(tester, buildRoom());
    expect(avatarBorder(3), findsOneWidget); // 本人
    expect(avatarBorder(2), findsNothing); // 房间内没有其他人

    // 换成他人占位：描边回到 2px
    await pumpRoom(tester, buildRoom(selfOnSeat1: false));
    expect(avatarBorder(2), findsOneWidget);
    expect(avatarBorder(3), findsNothing);
    // 他人占位号码脱敏
    expect(find.text('138****8001'), findsOneWidget);
  });

  testWidgets('系统大字号（2.0 倍）下座位板不溢出', (tester) async {
    tester.view.physicalSize = const Size(360, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
        child: Scaffold(
          body: SingleChildScrollView(child: RoomDetailView(room: buildRoom())),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // 空位圆内的「空位」放大后整体缩放，且都在位
    expect(find.text('空位'), findsNWidgets(6));
    expect(tester.takeException(), isNull);
  });
}
