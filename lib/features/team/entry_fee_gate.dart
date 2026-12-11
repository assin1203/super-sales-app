import 'package:flutter/material.dart';

import '../../core/api/team_api.dart';
import '../../core/api_client.dart';
import '../../core/models/entry_fee.dart';
import '../../core/theme.dart';
import '../../core/toast.dart';

/// 查看 200 档团队前的补缴拦截。
///
/// 老系统迁移过来的会员入房时没真扣过 200 档入场费，他们的进账被后端冻结着
/// （见后端 `isEntryFeeDebtUser`）。看 200 档团队前先查一次
/// `GET /team/entry-fee`：欠费就弹窗让他补缴，`POST /team/entry-fee/pay`
/// 成功后放行，不补缴就进不去。
///
/// 查询失败（断网、后端未升级）直接放行：不能因为一次查询把用户挡在
/// 自己的团队外面，入账侧的冻结判定不受影响。
Future<bool> ensureEntryFeePaid(BuildContext context, {TeamApi? api}) async {
  final team = api ?? teamApi;
  final EntryFeeStatus status;
  try {
    status = await team.entryFeeStatus();
  } on ApiException {
    return true;
  }
  if (!status.unpaid) return true;
  if (!context.mounted) return false;

  final paid = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => EntryFeeDialog(
      status: status,
      onPay: () => team.payEntryFee(),
    ),
  );
  if (paid == true && context.mounted) {
    showToast(context, '补缴成功，200 档团队已解锁');
  }
  return paid == true;
}

/// 补缴弹窗：说明欠费原因与金额，能付就现场付，付完由调用方放行
class EntryFeeDialog extends StatefulWidget {
  const EntryFeeDialog({super.key, required this.status, required this.onPay});

  final EntryFeeStatus status;

  /// 实际补缴动作（测试可注入假实现）
  final Future<EntryFeePayResult> Function() onPay;

  @override
  State<EntryFeeDialog> createState() => _EntryFeeDialogState();
}

class _EntryFeeDialogState extends State<EntryFeeDialog> {
  bool _paying = false;
  String? _error;

  EntryFeeStatus get _status => widget.status;

  Future<void> _pay() async {
    setState(() {
      _paying = true;
      _error = null;
    });
    try {
      await widget.onPay();
      if (!mounted) return;
      Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _paying = false;
        _error = e.displayMessage;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fee = _status.fee > 0 ? _status.fee : 200;
    // 入口标题取礼包名（通常是「基础房」）；后端没下发档位名时退回「200 档房」
    final package = _status.packageName?.trim();
    final packageLabel =
        (package != null && package.isNotEmpty) ? package : '200 档房';
    return AlertDialog(
      title: const Text('需补缴 200 积分'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '你是从老系统迁移过来的用户，当时「$packageLabel」的入场费没有扣。',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 10),
            Text(
              '补缴 $fee 积分后才能进入「$packageLabel」查看团队。',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 14),
            _balanceRow('冻结积分', _status.frozenBalance),
            const SizedBox(height: 6),
            _balanceRow('可用积分', _status.balance),
            if (!_status.payable) ...[
              const SizedBox(height: 12),
              Text(
                '冻结 + 可用共 ${_status.totalAvailable} 积分，'
                '还差 ${_status.shortfall} 积分，攒够后回来补缴即可。',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _paying ? null : () => Navigator.pop(context, false),
          child: const Text('稍后再说'),
        ),
        FilledButton(
          onPressed: (_paying || !_status.payable) ? null : _pay,
          child: Text(_paying ? '补缴中…' : '立即补缴 $fee 积分'),
        ),
      ],
    );
  }

  Widget _balanceRow(String label, int value) {
    return Row(
      children: [
        Expanded(
          child: Text(label,
              style: const TextStyle(fontSize: 13, color: Colors.black54)),
        ),
        Text('$value',
            style: const TextStyle(
                fontSize: 13, fontWeight: FontWeight.w600, color: kqwPrimary)),
      ],
    );
  }
}
