import 'package:flutter/material.dart';

import '../../core/api/team_api.dart';
import '../../core/api_client.dart';
import '../../core/models/page_result.dart';
import '../../core/models/room_package.dart';
import '../../core/models/team_room.dart';
import '../../core/theme.dart';
import '../../core/widgets/async_view.dart';
import 'enter_room_flow.dart';
import 'entry_fee_gate.dart';
import 'team_level_page.dart';

/// 团队页档位入口：按房间等级（`TeamRoom.level`，即入房档位）分组。
///
/// [level] 为 null 的是兜底入口「其他」：房间未定级（`level == null`）或档位
/// 不是 L1/L2 时，避免自己的房间从入口里凭空消失。
class _RoomTab {
  const _RoomTab(this.label, this.level);

  final String label;
  final int? level;

  bool matches(int? roomLevel) =>
      level == null ? (roomLevel != 1 && roomLevel != 2) : roomLevel == level;
}

const List<_RoomTab> _baseTabs = [_RoomTab('L1', 1), _RoomTab('L2', 2)];
const _RoomTab _otherTab = _RoomTab('其他', null);

/// 我的团队：档位入口列表（L1 / L2 / 其他），点一个进该档位自己的房间页
/// （[TeamLevelPage]），页内再点房间进 `/room/:id` 详情。
///
/// 数据源 `GET /team/rooms`（我占过位或我当队长的房间）与
/// `GET /team/wait-queue`（候补队列，全档位共用，留在本页最下方）。
class TeamTab extends StatefulWidget {
  const TeamTab({super.key, this.api});

  /// 便于测试注入，缺省用全局 [teamApi]
  final TeamApi? api;

  @override
  State<TeamTab> createState() => _TeamTabState();
}

class _TeamTabState extends State<TeamTab> {
  List<TeamRoom> _rooms = const [];
  List<WaitQueueItem> _waitQueue = const [];

  /// 入房档位（礼包）列表：档位入口标题取这里的礼包名（如「基础房」）
  List<RoomPackage> _packages = const [];
  bool _loading = true;
  String? _error;

  List<_RoomTab> _specs = _baseTabs;

  TeamApi get _api => widget.api ?? teamApi;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      // 三只请求并行发出；pageSize 顶到后端上限，房间总量不大。
      // 用 Future.wait 而非裸的并发 await：任一失败时另一只的异常也已被
      // 内部接管，不会逃逸成 uncaught async error。
      // 礼包名只用于入口标题：首次加载拉一次，之后下拉刷新复用；
      // 拉不到就退回 L1/L2，不拖垮整页
      final packagesFuture = _packages.isEmpty
          ? _api.roomPackages().catchError((Object _) => const <RoomPackage>[])
          : Future<List<RoomPackage>>.value(_packages);
      final results = await Future.wait<Object>([
        _api.rooms(pageSize: 100),
        _api.waitQueue(),
        packagesFuture,
      ]);
      final page = results[0] as PageResult<TeamRoom>;
      final queue = results[1] as List<WaitQueueItem>;
      final packages = results[2] as List<RoomPackage>;
      if (!mounted) return;
      setState(() {
        _rooms = page.items;
        _waitQueue = queue;
        _packages = packages;
        _error = null;
        _syncSpecs(page.items);
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _rooms = const [];
        _waitQueue = const [];
        _error = e.displayMessage;
        _syncSpecs(const []);
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 出现非 L1/L2 的房间时补一个「其他」入口，其余情况保持两个。
  void _syncSpecs(List<TeamRoom> rooms) {
    _specs = rooms.any((r) => r.level != 1 && r.level != 2)
        ? const [..._baseTabs, _otherTab]
        : _baseTabs;
  }

  /// 入口文字：礼包名（`GET /team/room-packages` 的 name，如「基础房」），
  /// 不再拼接上线昵称；拿不到礼包名时退回纯 `L1` / `L2`，「其他」档位固定「其他」。
  String _tabLabel(_RoomTab spec) {
    final level = spec.level;
    // 「其他」是没有对应礼包的兜底入口：未知 code 的礼包 roomLevel 也是 null，
    // 不能让它靠 null == null 抢到这个入口的标题
    if (level == null) return spec.label;
    final name = _packages
        .where((p) => p.roomLevel == level)
        .map((p) => p.name.trim())
        .firstWhere((n) => n.isNotEmpty, orElse: () => '');
    return name.isEmpty ? spec.label : name;
  }

  /// 选档位后调 `POST /team/rooms/enter`；成功后刷新列表把新房间带出来。
  /// 团队页不拉积分总览，余额传 null（不展示当前积分，以后端判定为准）。
  Future<void> _enterRoom() async {
    final result = await pickPackageAndEnter(context);
    if (result == null || !mounted) return;
    _load();
  }

  /// 进某个档位的房间页：带上已加载的房间，先渲染再刷新，避免进页白屏。
  ///
  /// L1 就是 200 档：老系统迁移过来的欠费会员先过一道补缴校验，
  /// 没补缴就停在弹窗，补完才能查看该档团队。
  Future<void> _openLevel(_RoomTab spec) async {
    if (spec.level == 1) {
      final allowed = await ensureEntryFeePaid(context, api: widget.api);
      if (!allowed || !mounted) return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TeamLevelPage(
          level: spec.level,
          title: _tabLabel(spec),
          initialRooms: _rooms,
          api: widget.api,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('我的团队'),
        actions: [
          TextButton(
            onPressed: _enterRoom,
            child: const Text(
              '进入房间',
              style: TextStyle(fontSize: 14, color: kqwPrimary),
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: AsyncStateView(
          loading: _loading,
          error: _error,
          isEmpty: _rooms.isEmpty && _waitQueue.isEmpty,
          onRetry: _load,
          emptyText: '还没有加入团队，达标后在队列中自动组队',
          emptyIcon: Icons.groups_outlined,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _sectionTitle('我的档位', _specs.length),
              for (final spec in _specs) ...[
                _levelEntry(spec),
                const SizedBox(height: 10),
              ],
              if (_waitQueue.isNotEmpty) ...[
                const SizedBox(height: 4),
                _waitQueueCard(),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// 一个档位入口：礼包名（如「基础房」）+ 筹备中/已结束数量，点开进该档位的房间页。
  Widget _levelEntry(_RoomTab spec) {
    final preparing =
        _rooms.where((r) => r.status == 0 && spec.matches(r.level)).length;
    final ended =
        _rooms.where((r) => r.status == 2 && spec.matches(r.level)).length;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _openLevel(spec),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: kqwPrimary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(_specIcon(spec), size: 20, color: kqwPrimary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_tabLabel(spec),
                        style: const TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w600),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 3),
                    Text('筹备中 $preparing · 已结束 $ended',
                        style: const TextStyle(
                            fontSize: 12, color: Colors.black45)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, size: 20, color: Colors.black26),
            ],
          ),
        ),
      ),
    );
  }

  IconData _specIcon(_RoomTab spec) => switch (spec.level) {
        1 => Icons.looks_one_outlined,
        2 => Icons.looks_two_outlined,
        _ => Icons.more_horiz,
      };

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

  Widget _waitQueueCard() {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.hourglass_bottom, size: 18, color: kqwPrimary),
                const SizedBox(width: 6),
                const Text('候补队列',
                    style:
                        TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                const Spacer(),
                Text('${_waitQueue.length} 人排队',
                    style: const TextStyle(
                        fontSize: 12, color: Colors.black45)),
              ],
            ),
            const SizedBox(height: 10),
            ..._waitQueue.take(10).map(
                  (w) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 12,
                          backgroundColor: kqwPrimary.withValues(alpha: 0.1),
                          child: Text('${w.position}',
                              style: const TextStyle(
                                  fontSize: 11,
                                  color: kqwPrimary,
                                  fontWeight: FontWeight.w600)),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(w.displayName,
                              style: const TextStyle(fontSize: 13),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis),
                        ),
                        Text(w.levelLabel,
                            style: const TextStyle(
                                fontSize: 12, color: Colors.black45)),
                      ],
                    ),
                  ),
                ),
            if (_waitQueue.length > 10)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('还有 ${_waitQueue.length - 10} 人…',
                    style: const TextStyle(
                        fontSize: 12, color: Colors.black38)),
              ),
          ],
        ),
      ),
    );
  }
}
