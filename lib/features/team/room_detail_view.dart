import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/models/team_room.dart';
import '../../core/widgets/crown_icon.dart';

/// 参考图红底：中心偏亮的深红径向渐变，白色成员卡片浮在红底上
const RadialGradient _redBoardGradient = RadialGradient(
  center: Alignment(0, -0.6),
  radius: 1.15,
  colors: [Color(0xFFE53935), Color(0xFFB71C1C), Color(0xFF7A0E12)],
);

/// 房间详情视图（FR-10.3：1+2+4 布局、权重展示）：
/// 渐变表头（房间号 / 状态 / 轮次 / 等级 / 奖池 / 人数）+ 座位板。
///
/// 房间详情页与「我的团队」页共用同一套渲染，避免两处各写一份座位布局。
class RoomDetailView extends StatelessWidget {
  const RoomDetailView({super.key, required this.room});

  final TeamRoom room;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _roomHeader(room),
        const SizedBox(height: 12),
        _seatBoard(room),
      ],
    );
  }

  Widget _roomHeader(TeamRoom room) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: _redBoardGradient,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Text('房间 ${room.roomNo}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w700)),
              ),
              const SizedBox(width: 8),
              // 已结束的房间挂金色皇冠徽章：一眼能看出这是打完并分过奖励的房间
              if (room.status == 2)
                _crownStatusBadge(room.statusName.isEmpty ? '已结束' : room.statusName)
              else
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    room.statusName.isEmpty ? '未知状态' : room.statusName,
                    style: const TextStyle(color: Colors.white, fontSize: 11),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          // 四个指标各占 1/4 宽：大字号时文字在各自格子里换行，不会横向溢出
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _headerMetric('第 ${room.round} 轮', '当前轮次')),
              Expanded(child: _headerMetric(room.levelLabel, '房间等级')),
              Expanded(child: _headerMetric(room.rewardPool, '奖池积分')),
              Expanded(child: _headerMetric('${room.memberCount}', '在座人数')),
            ],
          ),
        ],
      ),
    );
  }

  /// 已结束房间的状态徽章：金色底 + 小皇冠，和筹备中/进行中的灰色徽章区分开
  Widget _crownStatusBadge(String statusName) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFFFE9A8), Color(0xFFFFC93C)],
        ),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF8A5A00), width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CrownIcon(
            key: ValueKey('crown.room'),
            size: 12,
            tone: CrownTone.cream,
          ),
          const SizedBox(width: 3),
          Text(
            statusName,
            style: const TextStyle(
              color: Color(0xFF6B3E00),
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _headerMetric(String value, String label) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(value,
            style: const TextStyle(
                color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600)),
        const SizedBox(height: 2),
        Text(label,
            style: const TextStyle(color: Colors.white70, fontSize: 11)),
      ],
    );
  }

  /// 座位区（参考图样式）：整块红底渐变画布，成员不套卡片，头像与文字直接浮在红底上；
  /// 1+2+4 三排、头像同尺寸（参考图），队长位独占第一排居中。
  Widget _seatBoard(TeamRoom room) {
    return Container(
      width: double.infinity,
      // 顶部留白要够斜戴皇冠向上溢出的高度
      padding: const EdgeInsets.fromLTRB(6, 30, 6, 18),
      decoration: BoxDecoration(
        gradient: _redBoardGradient,
        borderRadius: BorderRadius.circular(16),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // 参考图三排头像同尺寸；4 座一排时按列宽收窄，避免头像互相顶到
          final columnWidth = (constraints.maxWidth - 24) / 4;
          final diameter = math.max(28.0, math.min(84.0, columnWidth - 12));
          return Column(
            children: [
              _seatRow(room, 1, 1, diameter), // 第 1 行：1 人（队长位）
              const SizedBox(height: 20),
              _seatRow(room, 2, 2, diameter), // 第 2 行：2 人
              const SizedBox(height: 20),
              _seatRow(room, 4, 4, diameter), // 第 3 行：4 人
            ],
          );
        },
      ),
    );
  }

  /// 取从 [start] 起的 [count] 个座位（按 seatNo 排序，空位也渲染）
  Widget _seatRow(TeamRoom room, int start, int count, double diameter) {
    final seats = room.positions
        .where((p) => p.seatNo >= start && p.seatNo < start + count)
        .toList()
      ..sort((a, b) => a.seatNo.compareTo(b.seatNo));
    if (seats.isEmpty) {
      return const SizedBox.shrink();
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: seats
          .map((seat) => Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: _seatTile(room, seat, diameter),
                ),
              ))
          .toList(),
    );
  }

  /// 皇冠斜戴角（弧度，偏离正上）：底座弧与圆形头像同心贴合
  static const double _crownTilt = 0.42;

  /// 皇冠画布底弧中点在画布中心下方的比例（512 画布约 130px）
  static const double _crownBaseLever = 130 / 512;

  /// 按圆形头像几何反推皇冠 widget 左上角：底弧中点先落在圆周上
  /// （偏离正上 [_crownTilt]），再减去旋转后的「画布中心→底弧中点」向量。
  /// 按方形包围盒角定位会让皇冠浮在圆外的角隙上，圆头像不兼容。
  Offset _crownTopLeft(double diameter, double size) {
    final r = diameter / 2;
    final rim = Offset(
      r + r * math.sin(_crownTilt),
      r - r * math.cos(_crownTilt),
    );
    final lever = size * _crownBaseLever;
    final center = Offset(
      rim.dx + lever * math.sin(_crownTilt),
      rim.dy - lever * math.cos(_crownTilt),
    );
    return Offset(center.dx - size / 2, center.dy - size / 2);
  }

  /// 已占座位（参考图布局）：头像与文字直接浮在红底上——圆形头像、皇冠斜戴
  /// 骑圆边、贡献值胶囊压头像下缘（贡献值为 0 不显示）、昵称（+队长标签）、
  /// 脱敏手机号、入房时间；窄列时时间按空格换行成「日期/时间」两行，不缩字号。
  /// 已结束房间里「最先拿到贡献值」的人戴奖励皇冠；队长同时是此人时只留一顶。
  Widget _seatTile(TeamRoom room, RoomPosition seat, double diameter) {
    if (!seat.occupied) return _emptySeat(diameter);
    final contribution = int.tryParse(seat.contribution) ?? 0;
    final avatarUrl = (seat.avatar ?? '').trim();
    final crowned = room.isFirstContributor(seat);
    // 预留半个胶囊高：胶囊半压头像下缘，没胶囊的座位昵称起始线也保持一致
    const pillOverhang = 10.0;
    // 皇冠上屏尺寸单一来源：队长 0.50、奖励得主 0.56，定位几何随尺寸缩放
    final crownSize = diameter * (crowned ? 0.56 : 0.50);
    final crownOffset = (crowned || seat.isLeader)
        ? _crownTopLeft(diameter, crownSize)
        : Offset.zero;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: diameter + pillOverhang,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.topCenter,
            children: [
              Container(
                width: diameter,
                height: diameter,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  // 白底头像：空头像也是白色圆底，和参考图一致
                  color: Colors.white,
                  border: Border.all(
                    // 纯白描边：头像叠在红底上仍有一圈轮廓，本人再粗一档
                    color: Colors.white,
                    width: seat.isSelf ? 3 : 2,
                  ),
                  image: avatarUrl.isEmpty
                      ? null
                      : DecorationImage(
                          image: NetworkImage(avatarUrl),
                          fit: BoxFit.cover,
                        ),
                ),
                child: avatarUrl.isEmpty
                    ? Icon(Icons.person,
                        color: Colors.black26, size: diameter * 0.5)
                    : null,
              ),
              if (crowned || seat.isLeader)
                Positioned(
                  // 圆头像兼容：底弧中点骑在圆周上、弧带与头像圆同心，
                  // 不再按方形包围盒右上角定位（会浮在圆外角隙）
                  left: crownOffset.dx,
                  top: crownOffset.dy,
                  child: Transform.rotate(
                    angle: _crownTilt,
                    child: CrownIcon(
                      key: ValueKey(crowned ? 'crown.reward' : 'crown.leader'),
                      size: crownSize,
                    ),
                  ),
                ),
              if (contribution > 0)
                Positioned(
                  // 胶囊骑在头像下缘：底对齐预留区底，即半压在头像上
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: diameter + 20),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 2.5),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFC93C),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.white, width: 1),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const CrownIcon(
                                key: ValueKey('crown.contribution'),
                                size: 12,
                                tone: CrownTone.brown,
                              ),
                              const SizedBox(width: 3),
                              Text(
                                '贡献值$contribution',
                                style: const TextStyle(
                                  fontSize: 12,
                                  height: 1.2,
                                  color: Color(0xFF6B3E00),
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                seat.displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (seat.isLeader) ...[
              const SizedBox(width: 3),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFE0B2),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: const Text('队长',
                    style: TextStyle(fontSize: 9.5, color: Color(0xFFB25E00))),
              ),
            ],
          ],
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            seat.phoneText.isEmpty ? '—' : seat.phoneText,
            maxLines: 1,
            style: const TextStyle(
              color: Color(0xD9FFFFFF),
              fontSize: 11.5,
            ),
          ),
        ),
        const SizedBox(height: 1),
        // 窄列按空格自动换行成「日期/时间」两行，不把整行缩到看不清
        Text(
          seat.joinedAtText.isEmpty ? '入房时间未知' : seat.joinedAtText,
          maxLines: 2,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white70,
            fontSize: 10.5,
            height: 1.3,
          ),
        ),
      ],
    );
  }

  /// 空位（参考图样式）：白色虚线描边圆 + 圆内居中「空位」。
  /// 成员已不套卡片，空位圆直接居中在列里，与上一排头像左对齐
  Widget _emptySeat(double diameter) {
    return Center(
      child: SizedBox(
        width: diameter,
        height: diameter,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const CustomPaint(
              painter:
                  _DashedCirclePainter(color: Colors.white70, strokeWidth: 2),
            ),
            Center(
              child: Padding(
                // 留出圆环空间，大字号时「空位」整体缩放，不会溢出圆外
                padding: EdgeInsets.all(diameter * 0.18),
                child: const FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '空位',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 虚线圆环：空位用虚线描边，和已占位座位的实心头像拉开区分
class _DashedCirclePainter extends CustomPainter {
  const _DashedCirclePainter({required this.color, required this.strokeWidth});

  final Color color;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    final radius = size.shortestSide / 2 - strokeWidth / 2;
    final rect =
        Rect.fromCircle(center: size.center(Offset.zero), radius: radius);
    const dashCount = 14; // 实线段数量，段与段之间留白
    const step = 2 * math.pi / dashCount;
    for (var i = 0; i < dashCount; i++) {
      canvas.drawArc(rect, i * step, step * 0.55, false, paint);
    }
  }

  @override
  bool shouldRepaint(_DashedCirclePainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.strokeWidth != strokeWidth;
}
