import 'package:flutter/material.dart';

import '../core/api/message_api.dart';
import '../core/api/pos_api.dart';
import '../core/api_client.dart';
import '../core/models/message_item.dart';
import '../core/theme.dart';
import '../core/toast.dart';
import '../core/upgrade_invite.dart';

/// 消息详情（`/messages/:id`）
///
/// 打开即已读（后端在详情接口里标记），页面负责把「谁提交了装机、装的什么机器、
/// 当前审核状态」摆清楚，让装机人不用再跳去别的页面核对。
class MessageDetailPage extends StatefulWidget {
  const MessageDetailPage({super.key, required this.messageId});

  final String messageId;

  @override
  State<MessageDetailPage> createState() => _MessageDetailPageState();
}

class _MessageDetailPageState extends State<MessageDetailPage> {
  MessageDetail? _detail;
  bool _loading = true;
  String? _error;

  /// 达标审核请求进行中（按钮置灰，防连点重复提交）
  bool _reviewing = false;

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
      final detail = await messageApi.detail(widget.messageId);
      if (!mounted) return;
      setState(() => _detail = detail);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.displayMessage);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 详情页里处理升级邀请：弹窗处理完（或条件已失效）就回列表，由列表刷新
  Future<void> _openUpgrade() async {
    final changed = await openUpgradeInvite(context);
    if (!mounted || !changed) return;
    try {
      await messageApi.markRead([widget.messageId]);
    } catch (_) {
      // 标记已读失败不阻塞返回：列表刷新时会再对齐
    }
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('消息详情')),
      body: _body(),
    );
  }

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!, style: const TextStyle(color: Color(0xFF8A94A6))),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: _load, child: const Text('重试')),
          ],
        ),
      );
    }
    final detail = _detail;
    if (detail == null) return const SizedBox.shrink();
    final message = detail.message;
    final isUpgradeInvite = message.type == kUpgradeInviteMessageType;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        if (isUpgradeInvite) ...[
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: kqwPrimary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                message.typeName,
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: kqwPrimary),
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
        Text(
          message.title,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Color(0xFF1F2430)),
        ),
        const SizedBox(height: 6),
        Text(
          _formatDateTime(message.createdAt),
          style: const TextStyle(fontSize: 12, color: Color(0xFF9AA3B2)),
        ),
        // 装机申请类消息的正文（谁提交了、单号、地区、时间）与下方卡片逐项重复，
        // 有卡片时不再重复渲染这段正文；其他类型消息没有卡片，正文照常显示
        if (detail.apply == null && detail.newbie == null) ...[
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFF8F9FB),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              message.content,
              style: const TextStyle(fontSize: 14, height: 1.7, color: Color(0xFF3A4250)),
            ),
          ),
        ],
        if (detail.apply != null) ...[
          const SizedBox(height: 20),
          const Text(
            '装机申请信息',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Color(0xFF1F2430)),
          ),
          const SizedBox(height: 10),
          _applyCard(detail.apply!),
        ],
        if (detail.newbie != null) ...[
          const SizedBox(height: 20),
          const Text(
            '达标申请信息',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Color(0xFF1F2430)),
          ),
          const SizedBox(height: 10),
          _newbieCard(detail.newbie!),
          if (detail.newbie!.canReview) ...[
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _reviewing ? null : () => _rejectNewbie(detail.newbie!),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFE5484D),
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      side: const BorderSide(color: Color(0xFFE5484D)),
                    ),
                    child: const Text('驳回'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: _reviewing ? null : () => _approveNewbie(detail.newbie!),
                    style: FilledButton.styleFrom(
                      backgroundColor: kqwPrimary,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                    ),
                    child: _reviewing
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Text('通过达标'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              '通过后立即达标并发放奖励，无需等待对方确认',
              style: TextStyle(fontSize: 11, color: Color(0xFF9AA3B2)),
            ),
          ],
        ],
        if (isUpgradeInvite) ...[
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _openUpgrade,
              style: FilledButton.styleFrom(
                backgroundColor: kqwPrimary,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              child: const Text('立即处理（升级 / 放弃）'),
            ),
          ),
        ],
      ],
    );
  }

  /// 达标申请卡片：机器、门店、流水进度、提交时间与当前状态
  Widget _newbieCard(MessageNewbie newbie) {
    final rows = <Widget>[
      _row('机器号', newbie.sn.isEmpty ? '-' : newbie.sn),
      if (newbie.storeLabel.isNotEmpty) _row('门店', newbie.storeLabel),
      if (newbie.model.isNotEmpty) _row('机器型号', newbie.model),
      _row('累计流水', '¥${newbie.amount} / 门槛 ¥${newbie.target}'),
      _row('提交时间', _formatDateTime(newbie.submittedAt)),
      _row('达标截止', _formatDateTime(newbie.dueAt)),
      _row('处理状态', newbie.statusName.isEmpty ? '-' : newbie.statusName),
      if (newbie.qualifiedAt != null) _row('达标时间', _formatDateTime(newbie.qualifiedAt)),
      if (newbie.status == 'rejected' && (newbie.rejectReason ?? '').isNotEmpty)
        _row('驳回原因', newbie.rejectReason!),
    ];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFEDEFF3)),
      ),
      child: Column(children: rows),
    );
  }

  /// 通过达标：先确认（不可撤销、立即发奖），再提交
  Future<void> _approveNewbie(MessageNewbie newbie) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('通过达标'),
        content: const Text('通过后立即达标并发放奖励，不再等待对方确认。确认通过？'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('确认通过')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _submitReview(newbie.sn, approve: true);
  }

  /// 驳回：原因必填，提交人可在有效期内重新提交
  Future<void> _rejectNewbie(MessageNewbie newbie) async {
    final reason = await _askRejectReason();
    if (reason == null || !mounted) return;
    await _submitReview(newbie.sn, approve: false, reason: reason);
  }

  /// 驳回原因弹框：返回填好的原因，取消返回 null
  Future<String?> _askRejectReason() {
    return showDialog<String>(
      context: context,
      builder: (_) => const _RejectReasonDialog(),
    );
  }

  /// 提交审核：成功用后端文案提示并重载详情（卡片变为只读结果）
  Future<void> _submitReview(String sn, {required bool approve, String? reason}) async {
    if (_reviewing) return;
    setState(() => _reviewing = true);
    try {
      final result = await posApi.reviewNewbie(sn, approve: approve, reason: reason);
      if (!mounted) return;
      showToast(context, result.message);
      await _load();
    } on ApiException catch (e) {
      if (mounted) showToast(context, e.displayMessage);
    } finally {
      if (mounted) setState(() => _reviewing = false);
    }
  }

  Widget _applyCard(MessageApply apply) {
    final rows = <Widget>[
      _row('提交人', apply.applicantName.isEmpty
          ? apply.applicantPhone
          : '${apply.applicantName}（${apply.applicantPhone}）'),
      if (apply.applicantLevel > 0) _row('提交人等级', 'L${apply.applicantLevel}'),
      _row('申请单号', apply.requestNo.isEmpty ? '-' : apply.requestNo),
      _row('审核状态', apply.statusName.isEmpty ? '-' : apply.statusName),
      if (apply.contactName.isNotEmpty) _row('使用人', apply.contactName),
      if (apply.phone.isNotEmpty) _row('联系电话', apply.phone),
      if (apply.merchantName.isNotEmpty) _row('商户名称', apply.merchantName),
      if (apply.region.isNotEmpty) _row('所在地区', apply.region),
      if (apply.address.isNotEmpty) _row('详细地址', apply.address),
      if (apply.brand.isNotEmpty || apply.typeName.isNotEmpty)
        _row('机器型号', [apply.brand, apply.typeName].where((e) => e.isNotEmpty).join(' / ')),
      if (apply.machineNo.isNotEmpty) _row('机器号', apply.machineNo),
      _row('提交时间', _formatDateTime(apply.submittedAt)),
    ];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFEDEFF3)),
      ),
      child: Column(children: rows),
    );
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 76,
            child: Text(label, style: const TextStyle(fontSize: 13, color: Color(0xFF8A94A6))),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 13, height: 1.5, color: Color(0xFF2A3140)),
            ),
          ),
        ],
      ),
    );
  }

  String _formatDateTime(DateTime? time) {
    if (time == null) return '-';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${time.year}-${two(time.month)}-${two(time.day)} ${two(time.hour)}:${two(time.minute)}';
  }
}

/// 驳回原因弹框：必填校验在弹框内完成，确认时返回原因文本（取消返回 null）。
///
/// 单独做成 StatefulWidget 是为了让 controller 的生命周期跟弹框一致：
/// 直接 showDialog + 外层 dispose 会撞上退场动画仍在用 controller。
class _RejectReasonDialog extends StatefulWidget {
  const _RejectReasonDialog();

  @override
  State<_RejectReasonDialog> createState() => _RejectReasonDialogState();
}

class _RejectReasonDialogState extends State<_RejectReasonDialog> {
  final TextEditingController _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _controller.text.trim();
    if (text.isEmpty) {
      setState(() => _error = '请填写驳回原因');
      return;
    }
    Navigator.of(context).pop(text);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('驳回达标申请'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '请填写驳回原因，提交人可在有效期内重新提交。',
              style: TextStyle(fontSize: 12, height: 1.5, color: Color(0xFF8A94A6)),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _controller,
              autofocus: true,
              maxLength: 255,
              maxLines: 3,
              minLines: 2,
              decoration: InputDecoration(
                hintText: '例如：累计流水未达门槛',
                errorText: _error,
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('取消')),
        FilledButton(onPressed: _submit, child: const Text('确认驳回')),
      ],
    );
  }
}
