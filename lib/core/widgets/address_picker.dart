import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../api/address_api.dart';
import '../api_client.dart';
import '../models/address.dart';
import '../theme.dart';

/// 选择收货地址的底部弹层，返回选中的地址（直接关闭返回 null）。
///
/// 给「积分商城兑换实物」这类必须在流程内挑地址的场景用：地址簿为空时
/// 弹层自带「新增收货地址」入口，直达 `/addresses`，新增回来后自动选中
/// 刚加的那条，不用用户再点一次。
Future<AddressItem?> showAddressPicker(
  BuildContext context, {
  AddressApi? api,
}) {
  return showModalBottomSheet<AddressItem>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => AddressPickerSheet(api: api),
  );
}

/// 地址选择弹层本体（单独暴露便于测试直接挂载）
class AddressPickerSheet extends StatefulWidget {
  const AddressPickerSheet({super.key, this.api});

  /// 测试注入用，生产走全局 [addressApi]
  final AddressApi? api;

  @override
  State<AddressPickerSheet> createState() => _AddressPickerSheetState();
}

class _AddressPickerSheetState extends State<AddressPickerSheet> {
  late final AddressApi _api = widget.api ?? addressApi;

  List<AddressItem> _items = const [];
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
      final items = await _api.list();
      if (!mounted) return;
      setState(() => _items = items);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _items = const [];
        _error = e.displayMessage;
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 去地址簿新增：返回后重新拉取，并选中这次新出现的那条
  Future<void> _addNew() async {
    final before = _items.map((e) => e.id).toSet();
    await context.push('/addresses');
    if (!mounted) return;
    await _load();
    if (!mounted) return;
    for (final a in _items) {
      if (!before.contains(a.id)) {
        Navigator.of(context).pop(a);
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 12, 4),
              child: Row(
                children: [
                  const Text(
                    '选择收货地址',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: _addNew,
                    icon: const Icon(Icons.add_location_alt_outlined, size: 18),
                    label: const Text('新增'),
                  ),
                ],
              ),
            ),
            Flexible(child: _body()),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    final error = _error;
    if (error != null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              error,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.black45),
            ),
            const SizedBox(height: 8),
            TextButton(onPressed: _load, child: const Text('重试')),
          ],
        ),
      );
    }
    if (_items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.location_off_outlined,
                size: 44, color: Colors.black26),
            const SizedBox(height: 10),
            const Text('还没有收货地址', style: TextStyle(color: Colors.black45)),
            const SizedBox(height: 14),
            FilledButton(onPressed: _addNew, child: const Text('新增收货地址')),
          ],
        ),
      );
    }
    return ListView.separated(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
      itemCount: _items.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (context, i) => _tile(_items[i]),
    );
  }

  Widget _tile(AddressItem a) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      leading: const Icon(Icons.location_on_outlined, color: kqwPrimary),
      title: Row(
        children: [
          Flexible(
            child: Text(
              a.receiver,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            a.maskedPhone,
            style: const TextStyle(fontSize: 12, color: Colors.black54),
          ),
          if (a.isDefault) ...[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: kqwPrimary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(9),
              ),
              child: const Text(
                '默认',
                style: TextStyle(
                  color: kqwPrimary,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ],
      ),
      subtitle: Text(
        a.fullAddress,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () => Navigator.of(context).pop(a),
    );
  }
}
