import 'package:flutter/material.dart';

import '../core/api/user_api.dart';
import '../core/api_client.dart';
import '../core/models/invite.dart';
import '../core/theme.dart';
import '../core/widgets/async_view.dart';

/// 我的团队：只列「我直接推荐」的成员（一级直推）。
///
/// 数据源 `GET /user/invite/records`（后端按 `maskPhone` 脱敏），
/// 前端再兜底打码一次，避免后端漏脱敏时明文手机号出现在列表里。
class MyTeamPage extends StatefulWidget {
  const MyTeamPage({super.key, this.api});

  /// 便于测试注入；生产走全局 [userApi]
  final UserApi? api;

  @override
  State<MyTeamPage> createState() => _MyTeamPageState();
}

class _MyTeamPageState extends State<MyTeamPage> {
  late final UserApi _api = widget.api ?? userApi;

  InviteSummary _summary = InviteSummary.empty;
  List<InviteRecord> _records = const [];
  bool _loading = true;
  String? _error;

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
      final results = await Future.wait([
        _api.invite(),
        _api.inviteRecords(pageSize: 100),
      ]);
      if (!mounted) return;
      setState(() {
        _summary = results[0] as InviteSummary;
        _records = (results[1] as dynamic).items as List<InviteRecord>;
        _error = null;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _summary = InviteSummary.empty;
        _records = const [];
        _error = e.displayMessage;
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 手机号打码：后端已返回 `138****8000`，对已脱敏值幂等；
  /// 万一来的是明文，这里兜底成同样的格式。
  String _maskPhone(String phone) {
    final p = phone.trim();
    if (p.length >= 11) return '${p.substring(0, 3)}****${p.substring(7)}';
    if (p.length > 1) return '${p.substring(0, 1)}****';
    return p;
  }

  /// 头像占位字：昵称为空时 `characters.first` 会抛 StateError，兜成 '?'
  String _initial(String name) {
    final trimmed = name.trim();
    return trimmed.isEmpty ? '?' : trimmed.characters.first;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('我的团队')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            _summaryCard(),
            const SizedBox(height: 12),
            _listCard(),
          ],
        ),
      ),
    );
  }

  Widget _summaryCard() {
    final ratio = _summary.qualifiedRatio;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      decoration: BoxDecoration(
        gradient: kqwHeaderGradient,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: _stat('${_summary.invitedCount}', '直推人数')),
              Container(width: 1, height: 30, color: Colors.white24),
              Expanded(child: _stat('${_summary.qualifiedCount}', '装机任务达标')),
            ],
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 6,
              backgroundColor: Colors.white24,
              valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              const Text('达标率',
                  style: TextStyle(fontSize: 11, color: Colors.white70)),
              const Spacer(),
              Text('${(ratio * 100).toStringAsFixed(0)}%',
                  style: const TextStyle(
                      fontSize: 11,
                      color: Colors.white,
                      fontWeight: FontWeight.w600)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _stat(String value, String label) => Column(
        children: [
          Text(value,
              style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  color: Colors.white)),
          const SizedBox(height: 4),
          Text(label,
              style: const TextStyle(fontSize: 12, color: Colors.white70)),
        ],
      );

  Widget _listCard() {
    if (_loading && _records.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 48),
        child: Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    if (_error != null && _records.isEmpty) {
      return Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
          child: Column(
            children: [
              Text(_error!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.black45)),
              const SizedBox(height: 12),
              TextButton(onPressed: _load, child: const Text('重试')),
            ],
          ),
        ),
      );
    }
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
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
                const Text('直推成员',
                    style:
                        TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                const SizedBox(width: 6),
                Text('${_records.length}',
                    style:
                        const TextStyle(fontSize: 12, color: Colors.black45)),
              ],
            ),
            const SizedBox(height: 4),
            if (_records.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text('还没有直推成员，去「推荐海报」分享推广码邀请好友',
                    style: TextStyle(color: Colors.black45)),
              )
            else
              for (var i = 0; i < _records.length; i++) ...[
                if (i > 0)
                  const Divider(
                      height: 1, thickness: 0.6, color: Color(0xFFF2F2F2)),
                _recordRow(_records[i]),
              ],
          ],
        ),
      ),
    );
  }

  Widget _recordRow(InviteRecord r) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: _avatarGradient(r.level),
            ),
            alignment: Alignment.center,
            child: Text(
              _initial(r.displayName),
              style: const TextStyle(
                  fontSize: 14,
                  color: Colors.white,
                  fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(r.displayName,
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
                const SizedBox(height: 3),
                Row(
                  children: [
                    _levelChip(r.level),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '${_maskPhone(r.phone)}  ${formatDate(r.registeredAt)} 注册',
                        style: const TextStyle(
                            fontSize: 11, color: Colors.black45),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          _statusChip(r.qualified),
        ],
      ),
    );
  }

  /// 头像底色按档位：L2 金、L1 品牌红、未定级灰蓝，白字保证对比
  LinearGradient _avatarGradient(int level) => switch (level) {
        >= 2 => const LinearGradient(
            colors: [Color(0xFFFFC93C), Color(0xFFEF9A18)]),
        1 => const LinearGradient(
            colors: [Color(0xFFE57373), Color(0xFFC62828)]),
        _ => const LinearGradient(
            colors: [Color(0xFF90A4AE), Color(0xFF607D8B)]),
      };

  Widget _levelChip(int level) {
    final color = level >= 2
        ? const Color(0xFFB26A00)
        : level == 1
            ? kqwPrimary
            : const Color(0xFF607D8B);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text('L$level',
          style: TextStyle(
              fontSize: 10, fontWeight: FontWeight.w600, color: color)),
    );
  }

  /// 达标状态胶囊：qualified 来自后端 pos_task.qualified_at 是否非空
  Widget _statusChip(bool qualified) {
    final color =
        qualified ? const Color(0xFF2E7D32) : const Color(0xFF757575);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            qualified ? Icons.check_circle_outline : Icons.hourglass_empty,
            size: 12,
            color: color,
          ),
          const SizedBox(width: 3),
          Text(qualified ? '已达标' : '未达标',
              style: TextStyle(
                  fontSize: 11, fontWeight: FontWeight.w600, color: color)),
        ],
      ),
    );
  }
}
