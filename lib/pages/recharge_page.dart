import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api/recharge_api.dart';
import '../core/api_client.dart';
import '../core/models/recharge.dart';
import '../core/request_no.dart';
import '../core/theme.dart';
import '../core/toast.dart';

/// 充值（仅充值人可见）：
/// - 顶部输入会员手机号（点击「确认充值」时按手机号查询会员）
/// - 下方选择充值奖励模板（`GET /recharge/templates`，对应 `recharge_reward_template` 表）
/// - 底部填写奖励比例并确认充值
class RechargePage extends StatefulWidget {
  const RechargePage({super.key, this.api});

  /// 测试注入用；生产走全局 [rechargeApi]
  final RechargeApi? api;

  @override
  State<RechargePage> createState() => _RechargePageState();
}

class _RechargePageState extends State<RechargePage> {
  final _phoneController = TextEditingController();
  final _pointsController = TextEditingController();
  final _customerRateController = TextEditingController();
  final _l0RateController = TextEditingController();
  final _l1RateController = TextEditingController();
  final _l2RateController = TextEditingController();
  final _teamLeaderRateController = TextEditingController();

  RechargeApi get _api => widget.api ?? rechargeApi;

  List<RechargeTemplate> _templates = const [];
  bool _loading = true;
  String? _error;

  String? _selectedTemplateId;
  bool _submitting = false;

  /// 最近一次提交的参数签名与幂等键：同一参数失败重试时复用 requestNo，避免重复入账
  String? _lastSubmitSignature;
  String? _lastSubmitRequestNo;

  static final RegExp _ratePattern =
      RegExp(r'^(?:100(?:\.0{1,2})?|\d{1,2}(?:\.\d{1,2})?)$');

  @override
  void initState() {
    super.initState();
    _loadTemplates();
  }

  @override
  void dispose() {
    _phoneController.dispose();
    _pointsController.dispose();
    _customerRateController.dispose();
    _l0RateController.dispose();
    _l1RateController.dispose();
    _l2RateController.dispose();
    _teamLeaderRateController.dispose();
    super.dispose();
  }

  Future<void> _loadTemplates() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await _api.templates();
      if (!mounted) return;
      setState(() {
        _templates = items;
        _error = null;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _templates = const [];
        _error = e.displayMessage;
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 选中充值奖励模板后把比例填入下方文本框
  void _selectTemplate(RechargeTemplate template) {
    setState(() {
      _selectedTemplateId = template.id;
      _customerRateController.text = formatRateValue(template.customer);
      _l0RateController.text = formatRateValue(template.l0);
      _l1RateController.text = formatRateValue(template.l1);
      _l2RateController.text = formatRateValue(template.l2);
      _teamLeaderRateController.text = formatRateValue(template.teamLeader);
    });
  }

  /// 确认充值：先校验表单，再按手机号查询会员，最后弹窗确认（展示手机号、昵称、比例）
  Future<void> _onConfirmRecharge() async {
    if (_submitting) return;
    final phone = _phoneController.text.trim();
    if (!RegExp(r'^1\d{10}$').hasMatch(phone)) {
      showToast(context, '请输入正确的11位手机号');
      return;
    }
    final pointsText = _pointsController.text.trim();
    if (pointsText.isEmpty) {
      showToast(context, '请填写充值积分');
      return;
    }
    if (!RegExp(r'^[1-9]\d*$').hasMatch(pointsText) ||
        pointsText.length > 13) {
      showToast(context, '充值积分需为大于 0 的整数');
      return;
    }
    final checks = <(String, TextEditingController, bool)>[
      ('客户所得比例', _customerRateController, true),
      ('L0比例', _l0RateController, true),
      ('L1比例', _l1RateController, true),
      ('L2比例', _l2RateController, true),
      ('团队长比例', _teamLeaderRateController, false),
    ];
    var total = 0.0;
    for (final (label, controller, required) in checks) {
      final text = controller.text.trim();
      if (text.isEmpty) {
        if (required) {
          showToast(context, '请填写$label');
          return;
        }
        continue;
      }
      final value = double.tryParse(text);
      if (!_ratePattern.hasMatch(text) || value == null || value > 100) {
        showToast(context, '$label需填写 0~100 的数字，最多两位小数');
        return;
      }
      total += value;
    }
    if ((total * 100).round() <= 0) {
      showToast(context, '分配比例合计必须大于 0');
      return;
    }
    if ((total * 100).round() > 10000) {
      showToast(context, '分配比例合计不能超过 100%');
      return;
    }

    setState(() => _submitting = true);
    RechargeMember? member;
    try {
      member = await _api.searchMember(phone);
    } on ApiException catch (e) {
      if (mounted) showToast(context, e.displayMessage);
      return;
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
    if (!mounted || member == null) return;

    RechargeTemplate? selected;
    for (final template in _templates) {
      if (template.id == _selectedTemplateId) {
        selected = template;
        break;
      }
    }
    final customer = _customerRateController.text.trim();
    final l0 = _l0RateController.text.trim();
    final l1 = _l1RateController.text.trim();
    final l2 = _l2RateController.text.trim();
    final teamLeader = _teamLeaderRateController.text.trim();
    var ratiosExpanded = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('确认充值'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _confirmRow('手机号', member!.phone),
              _confirmRow(
                '昵称',
                member.nickname.trim().isEmpty
                    ? '未设置'
                    : member.nickname.trim(),
              ),
              _confirmRow('充值积分', '$pointsText 积分'),
              if (selected != null) _confirmRow('充值模板', selected.name),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Divider(height: 1),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () =>
                    setDialogState(() => ratiosExpanded = !ratiosExpanded),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      const Text('比例信息',
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF1F2430))),
                      const Spacer(),
                      Text(ratiosExpanded ? '收起' : '下拉展开',
                          style: const TextStyle(
                              fontSize: 12, color: kqwTextSecondary)),
                      Icon(
                        ratiosExpanded
                            ? Icons.expand_less
                            : Icons.expand_more,
                        size: 18,
                        color: kqwTextSecondary,
                      ),
                    ],
                  ),
                ),
              ),
              if (ratiosExpanded) ...[
                const SizedBox(height: 2),
                _confirmRow('客户所得比例', '$customer%'),
                _confirmRow('L0比例', '$l0%'),
                _confirmRow('L1比例', '$l1%'),
                _confirmRow('L2比例', '$l2%'),
                _confirmRow(
                    '团队长比例', '${teamLeader.isEmpty ? '0' : teamLeader}%'),
              ],
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('取消')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('确认')),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    final pointsInt = int.tryParse(pointsText);
    if (pointsInt == null) {
      showToast(context, '充值积分格式不正确');
      return;
    }
    final templateName = selected?.name ?? '';
    final signature = [
      phone,
      pointsText,
      customer,
      l0,
      l1,
      l2,
      teamLeader,
      templateName,
    ].join('|');
    final requestNo = _requestNoFor(signature);
    setState(() => _submitting = true);
    RechargeSubmitResult? result;
    try {
      result = await _api.submit(
        phone: phone,
        amount: pointsInt,
        customer: double.parse(customer),
        l0: double.parse(l0),
        l1: double.parse(l1),
        l2: double.parse(l2),
        teamLeader: teamLeader.isEmpty ? 0 : double.parse(teamLeader),
        templateName: templateName,
        requestNo: requestNo,
      );
    } on ApiException catch (e) {
      if (mounted) showToast(context, e.displayMessage);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
    if (!mounted || result == null) return;
    _lastSubmitSignature = null;
    _lastSubmitRequestNo = null;
    _pointsController.clear();
    await _showResultDialog(result);
  }

  String _requestNoFor(String signature) {
    if (_lastSubmitSignature == signature && _lastSubmitRequestNo != null) {
      return _lastSubmitRequestNo!;
    }
    final no = newRequestNo();
    _lastSubmitSignature = signature;
    _lastSubmitRequestNo = no;
    return no;
  }

  Future<void> _showResultDialog(RechargeSubmitResult result) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('充值成功'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _confirmRow('充值单号', result.bizNo),
            _confirmRow('会员手机号', result.phone),
            _confirmRow('充值积分', '${result.points} 积分'),
            if (result.templateName.isNotEmpty)
              _confirmRow('充值模板', result.templateName),
            _confirmRow('客户所得',
                '${formatRateValue(result.customerRate)}% · ${result.customerPoints} 积分'),
            if (result.referrer != null)
              _confirmRow(
                result.referrer!.level == null
                    ? '直接推荐人'
                    : '直接推荐人(L${result.referrer!.level})',
                '${formatRateValue(result.referrer!.rate)}% · ${result.referrer!.points} 积分',
              ),
            if (result.teamLeader != null)
              _confirmRow('团队长',
                  '${formatRateValue(result.teamLeader!.rate)}% · ${result.teamLeader!.points} 积分'),
            if (result.replayed) ...[
              const SizedBox(height: 6),
              const Text('该充值单已处理过，本次未重复入账',
                  style: TextStyle(fontSize: 12, color: kqwTextSecondary)),
            ],
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('我知道了'),
          ),
        ],
      ),
    );
  }

  Widget _confirmRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 92,
            child: Text(label,
                style: const TextStyle(fontSize: 13, color: kqwTextSecondary)),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Color(0xFF1F2430),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kqwPageBg,
      appBar: AppBar(title: const Text('充值')),
      body: RefreshIndicator(
        onRefresh: _loadTemplates,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          children: [
            _phoneCard(),
            const SizedBox(height: 12),
            _pointsCard(),
            const SizedBox(height: 16),
            _sectionHeader(),
            const SizedBox(height: 8),
            ..._templateContent(),
            const SizedBox(height: 16),
            _ratioConfigCard(),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: SizedBox(
            height: 48,
            child: FilledButton(
              onPressed: _submitting ? null : _onConfirmRecharge,
              child: _submitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  : const Text('确认充值'),
            ),
          ),
        ),
      ),
    );
  }

  Widget _cardShell(Widget child) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFEDF0F5)),
      ),
      child: child,
    );
  }

  Widget _cardTitle(IconData icon, String title, {String? subtitle}) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: kqwPrimary.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 18, color: kqwPrimary),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w600)),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(subtitle,
                    style: const TextStyle(
                        fontSize: 11, color: kqwTextSecondary)),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _phoneCard() {
    return _cardShell(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _cardTitle(Icons.person_search_outlined, '会员手机号',
              subtitle: '点击确认充值时按手机号查询会员'),
          const SizedBox(height: 12),
          TextField(
            controller: _phoneController,
            keyboardType: TextInputType.phone,
            textInputAction: TextInputAction.done,
            maxLength: 11,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(11),
            ],
            onSubmitted: (_) => _onConfirmRecharge(),
            style: const TextStyle(
                fontSize: 17, fontWeight: FontWeight.w600, letterSpacing: 1),
            decoration: InputDecoration(
              hintText: '请输入11位手机号',
              hintStyle: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.normal,
                  letterSpacing: 0,
                  color: Colors.black26),
              counterText: '',
              prefixIcon: const Icon(Icons.phone_iphone, color: kqwPrimary),
              filled: true,
              fillColor: const Color(0xFFF7F8FA),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: kqwPrimary, width: 1.5),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _pointsCard() {
    return _cardShell(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _cardTitle(Icons.stars_outlined, '充值积分',
              subtitle: '请输入本次充值积分'),
          const SizedBox(height: 12),
          TextField(
            controller: _pointsController,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            maxLength: 10,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(10),
            ],
            onSubmitted: (_) => _onConfirmRecharge(),
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            decoration: InputDecoration(
              hintText: '请输入充值积分',
              hintStyle: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.normal,
                  color: Colors.black26),
              counterText: '',
              prefixIcon: const Icon(Icons.stars_outlined, color: kqwPrimary),
              suffixText: '积分',
              filled: true,
              fillColor: const Color(0xFFF7F8FA),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: kqwPrimary, width: 1.5),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionHeader() {
    return const Row(
      children: [
        Text('充值奖励模板',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        Spacer(),
        Text('请选择模板', style: TextStyle(fontSize: 12, color: kqwTextSecondary)),
      ],
    );
  }

  List<Widget> _templateContent() {
    if (_loading) {
      return const [
        Padding(
          padding: EdgeInsets.symmetric(vertical: 32),
          child: Center(child: CircularProgressIndicator(strokeWidth: 2.4)),
        ),
      ];
    }
    if (_error != null) {
      return [
        _cardShell(
          Column(
            children: [
              const Icon(Icons.cloud_off_outlined,
                  size: 36, color: Colors.black26),
              const SizedBox(height: 8),
              Text(_error ?? '加载失败，请稍后重试',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 13, color: Colors.black54)),
              TextButton(onPressed: _loadTemplates, child: const Text('重试')),
            ],
          ),
        ),
      ];
    }
    if (_templates.isEmpty) {
      return [
        _cardShell(
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Center(
              child: Text('暂无充值奖励模板',
                  style: TextStyle(fontSize: 13, color: kqwTextSecondary)),
            ),
          ),
        ),
      ];
    }
    return _templates.map(_templateCard).toList();
  }

  Widget _templateCard(RechargeTemplate template) {
    final selected = template.id == _selectedTemplateId;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: selected
            ? kqwPrimary.withValues(alpha: 0.04)
            : Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _selectTemplate(template),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selected ? kqwPrimary : const Color(0xFFEDF0F5),
                width: selected ? 1.6 : 1,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: selected
                        ? kqwPrimary.withValues(alpha: 0.12)
                        : const Color(0xFFF4F6FA),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.card_giftcard,
                    size: 19,
                    color: selected ? kqwPrimary : kqwTextSecondary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(template.name,
                            style: const TextStyle(
                                fontSize: 15, fontWeight: FontWeight.w600)),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: template.ratioEntries
                            .map((entry) => Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 7, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: kqwPrimary.withValues(alpha: 0.08),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    '${entry.$1} ${formatRateValue(entry.$2)}%',
                                    style: const TextStyle(
                                        fontSize: 11, color: kqwPrimary),
                                  ),
                                ))
                            .toList(),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Icon(
                    selected
                        ? Icons.check_circle
                        : Icons.radio_button_unchecked,
                    size: 20,
                    color: selected ? kqwPrimary : Colors.black26,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  double _ratioTotal() {
    double parse(TextEditingController c) =>
        double.tryParse(c.text.trim()) ?? 0;
    return parse(_customerRateController) +
        parse(_l0RateController) +
        parse(_l1RateController) +
        parse(_l2RateController) +
        parse(_teamLeaderRateController);
  }

  Widget _ratioConfigCard() {
    final total = _ratioTotal();
    final overLimit = (total * 100).round() > 10000;
    return _cardShell(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _cardTitle(Icons.percent, '奖励比例配置',
              subtitle: '选择模板后带出默认比例，可手动修改（单位：%）'),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                  child: _ratioField(_customerRateController, '客户所得比例',
                      required: true)),
              const SizedBox(width: 10),
              Expanded(
                  child: _ratioField(_l0RateController, 'L0比例',
                      required: true)),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                  child: _ratioField(_l1RateController, 'L1比例',
                      required: true)),
              const SizedBox(width: 10),
              Expanded(
                  child: _ratioField(_l2RateController, 'L2比例',
                      required: true)),
            ],
          ),
          const SizedBox(height: 12),
          _ratioField(_teamLeaderRateController, '团队长比例'),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: Text(
              '比例合计：${formatRateValue(total)}%'
              '${overLimit ? '（不能超过 100%）' : ''}',
              style: TextStyle(
                fontSize: 12,
                fontWeight: overLimit ? FontWeight.w600 : FontWeight.w400,
                color: overLimit ? const Color(0xFFE5484D) : kqwTextSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _ratioField(
    TextEditingController controller,
    String label, {
    bool required = false,
  }) {
    return TextField(
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      onChanged: (_) => setState(() {}),
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
        LengthLimitingTextInputFormatter(6),
      ],
      decoration: InputDecoration(
        labelText: required ? '$label *' : label,
        hintText: '0',
        suffixText: '%',
        isDense: true,
        filled: true,
        fillColor: const Color(0xFFF7F8FA),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: kqwPrimary, width: 1.5),
        ),
      ),
    );
  }
}
