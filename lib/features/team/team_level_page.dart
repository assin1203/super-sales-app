import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/team_api.dart';
import '../../core/api_client.dart';
import '../../core/models/team_room.dart';
import '../../core/theme.dart';
import '../../core/widgets/async_view.dart';
import 'room_detail_view.dart';

/// 单个档位（L1 / L2 / 其他）的房间列表页。
///
/// 从「我的团队」页的档位入口进入：最上是「我筹备中的房间」，
/// 下面「已结束」按结束时间倒序（接口未下发结束时间时按 id 倒序，
/// 近似最近结束在前）。进行中（status=1）的房间不在此页展示。
class TeamLevelPage extends StatefulWidget {
  const TeamLevelPage({
    super.key,
    required this.level,
    required this.title,
    this.initialRooms = const [],
    this.api,
  });

  /// 房间档位：1 = L1、2 = L2、null = 未定级房间的兜底档位「其他」
  final int? level;

  /// 标题（带上线昵称，如 `L1 张三`）
  final String title;

  /// 上一页已加载的房间：先渲染再刷新，避免进页白屏或重复请求
  final List<TeamRoom> initialRooms;

  /// 便于测试注入，缺省用全局 [teamApi]
  final TeamApi? api;

  @override
  State<TeamLevelPage> createState() => _TeamLevelPageState();
}

class _TeamLevelPageState extends State<TeamLevelPage> {
  late List<TeamRoom> _rooms = widget.initialRooms;
  bool _loading = false;
  String? _error;

  TeamApi get _api => widget.api ?? teamApi;

  /// 档位匹配：`level == null` 的是兜底档位「其他」，收未定级与 L1/L2 之外的房间，
  /// 避免自己的房间在有数据的页面上凭空消失。
  bool _matches(int? roomLevel) => widget.level == null
      ? (roomLevel != 1 && roomLevel != 2)
      : roomLevel == widget.level;

  Future<void> _load() async {
    setState(() {
      _loading = _rooms.isEmpty;
      _error = null;
    });
    try {
      final page = await _api.rooms(pageSize: 100);
      if (!mounted) return;
      setState(() {
        _rooms = page.items;
        _error = null;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _rooms = const [];
        _error = e.displayMessage;
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<TeamRoom> get _preparing => _rooms
      .where((r) => r.status == 0 && _matches(r.level))
      .toList()
    ..sort((a, b) => b.idValue.compareTo(a.idValue));

  List<TeamRoom> get _ended => _rooms
      .where((r) => r.status == 2 && _matches(r.level))
      .toList()
    ..sort(_compareEnded);

  @override
  Widget build(BuildContext context) {
    final preparing = _preparing;
    final ended = _ended;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: RefreshIndicator(
        onRefresh: _load,
        child: AsyncStateView(
          loading: _loading,
          error: _error,
          isEmpty: preparing.isEmpty && ended.isEmpty,
          onRetry: _load,
          emptyText: '这个档位还没有房间',
          emptyIcon: Icons.meeting_room_outlined,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _sectionTitle('我筹备中的房间', preparing.length),
              if (preparing.isEmpty)
                _sectionEmpty('暂无筹备中的房间')
              else
                for (final room in preparing) ...[
                  _roomBlock(room),
                  const SizedBox(height: 12),
                ],
              const SizedBox(height: 4),
              _sectionTitle('已结束', ended.length),
              if (ended.isEmpty)
                _sectionEmpty('暂无已结束的房间')
              else
                for (final room in ended) ...[
                  _roomBlock(room, ended: true),
                  const SizedBox(height: 12),
                ],
            ],
          ),
        ),
      ),
    );
  }

  /// 已结束房间排序：有结束时间按结束时间倒序；缺时间的一律沉底，
  /// 同组内按 id 倒序（归档不改 id，id 越大创建越晚，近似最近结束在前）。
  int _compareEnded(TeamRoom a, TeamRoom b) {
    final at = a.endedAt;
    final bt = b.endedAt;
    if (at != null && bt != null) {
      final byTime = bt.compareTo(at);
      if (byTime != 0) return byTime;
    } else if (at != null) {
      return -1;
    } else if (bt != null) {
      return 1;
    }
    return b.idValue.compareTo(a.idValue);
  }

  Widget _sectionTitle(String text, int count) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Container(
            width: 3,
            height: 14,
            decoration: BoxDecoration(
              color: kqwPrimary,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 6),
          Text(text,
              style: const TextStyle(
                  fontSize: 15, fontWeight: FontWeight.w700)),
          const SizedBox(width: 6),
          Text('$count',
              style: const TextStyle(fontSize: 12, color: Colors.black45)),
        ],
      ),
    );
  }

  Widget _sectionEmpty(String text) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(vertical: 20),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.grey.shade100,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(text,
          style: const TextStyle(fontSize: 12, color: Colors.black38)),
    );
  }

  /// 一间房：整张卡片就是详情（表头 + 1+2+4 座位图），点开进单页详情。
  /// 已结束的房间补一行结束时间。
  Widget _roomBlock(TeamRoom room, {bool ended = false}) {
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/room/${room.id}'),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              RoomDetailView(room: room),
              if (ended) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    const Icon(Icons.play_circle_outline,
                        size: 14, color: Colors.black38),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        room.startedAtText.isEmpty
                            ? '开始时间未记录'
                            : '开始于 ${room.startedAtText}',
                        style: const TextStyle(
                            fontSize: 11.5, color: Colors.black45),
                      ),
                    ),
                    const Text('查看详情',
                        style: TextStyle(fontSize: 11.5, color: kqwPrimary)),
                    const Icon(Icons.chevron_right,
                        size: 16, color: kqwPrimary),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    const Icon(Icons.event_available,
                        size: 14, color: Colors.black38),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        room.endedAtText.isEmpty
                            ? '完成时间未记录'
                            : '完成于 ${room.endedAtText}',
                        style: const TextStyle(
                            fontSize: 11.5, color: Colors.black45),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
