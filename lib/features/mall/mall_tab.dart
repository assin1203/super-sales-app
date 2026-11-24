import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/api/address_api.dart';
import '../../core/api/mall_api.dart';
import '../../core/api/points_api.dart';
import '../../core/api_client.dart';
import '../../core/auth_provider.dart';
import '../../core/models/address.dart';
import '../../core/models/points_summary.dart';
import '../../core/models/product.dart';
import '../../core/theme.dart';
import '../../core/toast.dart';
import '../../core/widgets/address_picker.dart';

/// 积分商城（FR-5.x：纯积分兑换，按等级分池）
///
/// 商品列表来自 `GET /mall/products`，兑换走 `POST /mall/exchange`
/// （userId 由后端从 JWT 取，前端不传）。
class MallTab extends StatefulWidget {
  const MallTab({super.key});

  @override
  State<MallTab> createState() => _MallTabState();
}

class _MallTabState extends State<MallTab> {
  /// 可用积分（`GET /user/points`），BigInt 用字符串保精度
  String _pointsBalance = '0';
  int get _pointsValue => int.tryParse(_pointsBalance) ?? 0;

  List<Product> _products = const [];
  bool _loading = true;
  String? _error;

  /// 正在兑换的商品 id，用于 disable 按钮防重复提交
  String? _exchangingId;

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
        mallApi.products(),
        pointsApi.summary().catchError((_) => PointsSummary.empty),
      ]);
      if (!mounted) return;
      final summary = results[1] as PointsSummary;
      setState(() {
        _products = results[0] as List<Product>;
        _pointsBalance = summary.balance;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.displayMessage;
        _loading = false;
      });
    }
  }

  List<Product> _filtered(int tab, int userLevel) {
    switch (tab) {
      case 1: // 我的等级池：商品要求等级 ≤ 当前等级
        return _products.where((p) => p.minLevel <= userLevel).toList();
      case 2: // 虚拟权益
        return _products.where((p) => p.isVirtual).toList();
      default:
        return _products;
    }
  }

  @override
  Widget build(BuildContext context) {
    final userLevel = context.watch<AuthProvider>().level;
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('积分商城'),
          actions: [
            IconButton(
              icon: const Icon(Icons.receipt_long_outlined),
              tooltip: '我的订单',
              onPressed: () => context.push('/orders'),
            ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(text: '全部'),
              Tab(text: '我的等级池'),
              Tab(text: '虚拟权益'),
            ],
          ),
        ),
        body: Column(
          children: [
            _pointsBanner(),
            Expanded(
              child: TabBarView(
                children: [0, 1, 2]
                    .map((t) => _productGrid(t, _filtered(t, userLevel)))
                    .toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 顶部积分横幅
  Widget _pointsBanner() {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [kqwPrimary, kqwAccent]),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const Icon(Icons.card_giftcard, color: Colors.white70),
          const SizedBox(width: 8),
          const Text('我的积分', style: TextStyle(color: Colors.white70, fontSize: 14)),
          const SizedBox(width: 8),
          Text(_pointsBalance, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
          const Spacer(),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 12), minimumSize: const Size(0, 32)),
            onPressed: () => context.push('/points-flow'),
            child: const Text('查看流水 >'),
          ),
        ],
      ),
    );
  }

  Widget _productGrid(int tab, List<Product> items) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    if (_error != null) {
      return _stateView(
        icon: Icons.cloud_off_outlined,
        text: _error!,
        action: TextButton(onPressed: _load, child: const Text('重试')),
      );
    }
    if (items.isEmpty) {
      final text = _products.isEmpty ? '商城暂无商品' : '该分类暂无商品';
      return _stateView(
        icon: Icons.inventory_2_outlined,
        text: text,
        action: TextButton(onPressed: _load, child: const Text('刷新')),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: GridView.builder(
        padding: const EdgeInsets.all(12),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 0.72,
        ),
        itemCount: items.length,
        itemBuilder: (context, i) => _productCard(items[i]),
      ),
    );
  }

  /// 空态/错误态：长文案（如接口错误）在窄屏也可滚动，避免 Column 溢出
  Widget _stateView({required IconData icon, required String text, Widget? action}) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 44, color: Colors.black26),
                  const SizedBox(height: 12),
                  Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.black45)),
                  if (action != null) action,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _productCard(Product p) {
    final soldOut = p.stock <= 0;
    final canExchange = _pointsValue >= p.pricePoints && !soldOut;
    final exchanging = _exchangingId == p.id;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Expanded(
            flex: 5,
            child: Stack(
              fit: StackFit.expand,
              children: [
                _cover(p),
                if (p.minLevel > 0)
                  Positioned(
                    top: 8,
                    right: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xFF8C4B00).withValues(alpha: 0.85),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text('${p.levelLabel} 池', style: const TextStyle(color: Colors.white, fontSize: 11)),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            flex: 6,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                  const SizedBox(height: 2),
                  Text(
                    p.isVirtual ? '虚拟权益 · 自动到账' : '实物 · 兑换后发货',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.black45, fontSize: 11),
                  ),
                  const Spacer(),
                  Row(
                    children: [
                      Flexible(
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(text: '${p.pricePoints}', style: pointsTextStyle(size: 16)),
                              const TextSpan(
                                  text: ' 积分',
                                  style: TextStyle(color: Colors.black54, fontSize: 12)),
                            ],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 6),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 30),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          backgroundColor: canExchange ? kqwPrimary : Colors.grey.shade400,
                        ),
                        onPressed: (canExchange && !exchanging) ? () => _confirmExchange(p) : null,
                        child: exchanging
                            ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            : Text(soldOut ? '已售罄' : '兑换'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 封面图：无 cover 或加载失败时回退到占位底图
  Widget _cover(Product p) {
    final fallback = Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFFEBEE), Color(0xFFFFCDD2)],
        ),
      ),
      child: Icon(_placeholderIcon(p), size: 48, color: const Color(0xFFE53935).withValues(alpha: 0.55)),
    );
    final cover = p.cover;
    if (cover == null || cover.isEmpty) return fallback;
    return Image.network(
      cover,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => fallback,
      loadingBuilder: (context, child, progress) =>
          progress == null ? child : fallback,
    );
  }

  IconData _placeholderIcon(Product p) => p.isVirtual ? Icons.redeem_outlined : Icons.inventory_2_outlined;

  Future<void> _confirmExchange(Product p) async {
    // 防重复提交要盖住整条流程：地址解析要走网络往返（还可能跳地址簿），
    // 只在提交前才置忙态会留下一段可点击窗口，连点会叠出两个确认弹窗、重复扣积分
    if (_exchangingId != null) return;
    setState(() => _exchangingId = p.id);
    try {
      await _doConfirmExchange(p);
    } finally {
      if (mounted) setState(() => _exchangingId = null);
    }
  }

  /// 兑换主流程，调用方已把 `_exchangingId` 置为该商品
  Future<void> _doConfirmExchange(Product p) async {
    // 实物商品必须先有收货地址：后端对实物强制校验，缺 addressId 直接拒绝兑换
    AddressItem? address;
    if (!p.isVirtual) {
      address = await _resolveAddress();
      if (address == null || !mounted) return;
    }

    // 已设置交易密码的账号：确认弹窗内补一次 6 位验证（后端 20012 强制）
    final needTradePwd =
        context.read<AuthProvider>().user?.tradePasswordSet ?? false;
    final pwdCtrl = TextEditingController();
    String? pwdError;
    var picked = address;
    // 数量上限取「库存 / 可用积分 / 后端 99 件」三者最小：步进器停在可提交范围内，
    // 真正卡数量仍以后端库存与限购校验为准
    final maxCount = _maxExchangeCount(p);
    var count = 1;
    final confirm = await showDialog<(String, AddressItem?, int)>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          Future<void> chooseAddress() async {
            final selected = await showAddressPicker(ctx);
            if (selected == null || !ctx.mounted) return;
            setDialogState(() => picked = selected);
          }

          return AlertDialog(
            title: Text('兑换「${p.name}」'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!p.isVirtual) ...[
                  _dialogAddressRow(picked, onTap: chooseAddress),
                  const SizedBox(height: 10),
                ],
                _dialogCountRow(
                  count: count,
                  max: maxCount,
                  stock: p.stock,
                  onChanged: (v) => setDialogState(() => count = v),
                ),
                const SizedBox(height: 12),
                Text(
                  '${p.pricePoints} 积分 × $count 件 = 共 ${p.pricePoints * count} 积分\n'
                  '（积分先冻结，扣减成功后发货）',
                ),
                if (needTradePwd) ...[
                  const SizedBox(height: 14),
                  TextField(
                    controller: pwdCtrl,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(6),
                    ],
                    decoration: InputDecoration(
                      labelText: '交易密码',
                      helperText: '已设置交易密码，兑换需验证',
                      errorText: pwdError,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('取消')),
              FilledButton(
                onPressed: () {
                  final pwd = pwdCtrl.text.trim();
                  if (needTradePwd && !RegExp(r'^\d{6}$').hasMatch(pwd)) {
                    setDialogState(() => pwdError = '请输入 6 位交易密码');
                    return;
                  }
                  Navigator.pop(ctx, (pwd, picked, count));
                },
                child: const Text('确认'),
              ),
            ],
          );
        },
      ),
    );
    pwdCtrl.dispose();
    if (confirm == null || !mounted) return;
    final (tradePassword, selectedAddress, buyCount) = confirm;

    try {
      await mallApi.exchange(
        p.id,
        buyCount: buyCount,
        addressId: selectedAddress?.id,
        tradePassword: tradePassword.isEmpty ? null : tradePassword,
      );
      if (!mounted) return;
      showToast(context,
          buyCount > 1 ? '「${p.name}」×$buyCount 兑换成功' : '「${p.name}」兑换成功');
      await _load();
    } on ApiException catch (e) {
      if (!mounted) return;
      showToast(context, e.displayMessage);
    }
  }

  /// 兑换实物前确定收货地址：默认地址优先，无地址时引导去地址簿新增。
  /// 返回 null 表示用户取消或最终仍没有可用地址。
  Future<AddressItem?> _resolveAddress() async {
    List<AddressItem> items;
    try {
      items = await addressApi.list();
    } on ApiException catch (e) {
      if (mounted) showToast(context, e.displayMessage);
      return null;
    }
    if (!mounted) return null;

    if (items.isEmpty) {
      final goAdd = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('还没有收货地址'),
          content: const Text('兑换实物商品需要收货地址，先去添加一个？'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('取消')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('去添加')),
          ],
        ),
      );
      if (goAdd != true || !mounted) return null;
      // 地址簿添加完自动返回这一页，重新拉一次即可带上门店默认地址
      await context.push('/addresses');
      if (!mounted) return null;
      try {
        items = await addressApi.list();
      } on ApiException catch (e) {
        if (mounted) showToast(context, e.displayMessage);
        return null;
      }
      if (!mounted) return null;
      if (items.isEmpty) {
        showToast(context, '还没有收货地址，无法兑换实物商品');
        return null;
      }
    }
    return items.firstWhere((a) => a.isDefault, orElse: () => items.first);
  }

  /// 兑换弹窗里的收货地址行，点一下可换地址
  Widget _dialogAddressRow(AddressItem? a, {required VoidCallback onTap}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.03),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            const Icon(Icons.location_on_outlined, size: 18, color: kqwPrimary),
            const SizedBox(width: 6),
            Expanded(
              child: a == null
                  ? const Text(
                      '请选择收货地址',
                      style:
                          TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${a.receiver} ${a.maskedPhone}',
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                        Text(
                          a.fullAddress,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 12, color: Colors.black54),
                        ),
                      ],
                    ),
            ),
            const SizedBox(width: 4),
            const Text('更换',
                style: TextStyle(fontSize: 12, color: kqwPrimary)),
          ],
        ),
      ),
    );
  }

  /// 兑换弹窗里的数量步进器：− / 件数 / +，到头时对应按钮禁用
  Widget _dialogCountRow({
    required int count,
    required int max,
    required int stock,
    required ValueChanged<int> onChanged,
  }) {
    return Row(
      children: [
        const Text('兑换数量',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        const SizedBox(width: 8),
        IconButton(
          onPressed: count > 1 ? () => onChanged(count - 1) : null,
          icon: const Icon(Icons.remove_circle_outline, size: 22),
          visualDensity: VisualDensity.compact,
          tooltip: '减少',
        ),
        SizedBox(
          width: 30,
          child: Text(
            '$count',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
        ),
        IconButton(
          onPressed: count < max ? () => onChanged(count + 1) : null,
          icon: const Icon(Icons.add_circle_outline, size: 22),
          visualDensity: VisualDensity.compact,
          tooltip: '增加',
        ),
        if (stock > 0)
          Expanded(
            child: Text(
              '库存 $stock',
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: Colors.black45),
            ),
          ),
      ],
    );
  }

  /// 单次可兑数量上限：库存、每人限购、可用积分与后端 99 件上限取小。
  /// 限购按周期累计，前端只知单次不知已买多少，取「本次不超过限购件数」这条保守口径；
  /// 累计是否超限仍在兑换事务内校验。
  int _maxExchangeCount(Product p) {
    var max = 99;
    if (p.stock > 0 && p.stock < max) max = p.stock;
    final limitPerUser = p.limitPerUser;
    if (limitPerUser != null && limitPerUser > 0 && limitPerUser < max) {
      max = limitPerUser;
    }
    if (p.pricePoints > 0) {
      final affordable = _pointsValue ~/ p.pricePoints;
      if (affordable < max) max = affordable;
    }
    return max < 1 ? 1 : max;
  }
}
