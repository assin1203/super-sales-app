import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/api/merchant_api.dart';
import '../core/api_client.dart';
import '../core/html_content.dart';
import '../core/models/merchant.dart';
import '../core/models/page_result.dart';
import '../core/theme.dart';
import '../core/widgets/async_view.dart';

/// 超级展位·商家列表（`/exhibition`）
///
/// 入口在首页「站内消息」上方；展示所有启用商家，点击进入商家详情并可留言。
class ExhibitionPage extends StatefulWidget {
  const ExhibitionPage({super.key, this.api});

  final MerchantApi? api;

  @override
  State<ExhibitionPage> createState() => _ExhibitionPageState();
}

class _ExhibitionPageState extends State<ExhibitionPage> {
  static const _pageSize = 20;

  final TextEditingController _searchController = TextEditingController();
  final List<MerchantInfo> _items = [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  String? _error;
  String _keyword = '';
  int _pageNum = 1;
  int _total = 0;
  int _requestId = 0;

  MerchantApi get _api => widget.api ?? merchantApi;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final reqId = ++_requestId;
    setState(() {
      _loading = true;
      _error = null;
      _loadingMore = false;
    });
    try {
      final page = await _api.list(
        pageNum: 1,
        pageSize: _pageSize,
        keyword: _keyword,
      );
      if (!mounted || reqId != _requestId) return;
      setState(() {
        _items
          ..clear()
          ..addAll(page.items);
        _pageNum = 1;
        _total = page.total;
        _hasMore = _items.length < page.total;
      });
    } on ApiException catch (e) {
      if (mounted && reqId == _requestId) setState(() => _error = e.displayMessage);
    } finally {
      if (mounted && reqId == _requestId) setState(() => _loading = false);
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    final reqId = _requestId;
    setState(() => _loadingMore = true);
    try {
      final page = await _api.list(
        pageNum: _pageNum + 1,
        pageSize: _pageSize,
        keyword: _keyword,
      );
      if (!mounted || reqId != _requestId) return;
      setState(() {
        _pageNum += 1;
        _items.addAll(page.items);
        _total = page.total;
        _hasMore = _items.length < page.total;
      });
    } on ApiException catch (e) {
      if (mounted && reqId == _requestId) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(e.displayMessage)),
        );
      }
    } finally {
      if (mounted && reqId == _requestId) setState(() => _loadingMore = false);
    }
  }

  void _search() {
    _keyword = _searchController.text.trim();
    FocusScope.of(context).unfocus();
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('超级展位')),
      body: Column(
        children: [
          _header(),
          Expanded(
            child: AsyncStateView(
              loading: _loading,
              error: _error,
              isEmpty: _items.isEmpty,
              onRetry: _reload,
              emptyText: _keyword.isEmpty ? '暂无商家信息' : '没有找到相关商家',
              emptyIcon: Icons.storefront_outlined,
              child: RefreshIndicator(
                onRefresh: _reload,
                child: ListView.builder(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.only(top: 4, bottom: 24),
                  itemCount: _items.length + (_hasMore ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (index >= _items.length) return _loadMoreTile();
                    return _merchantCard(_items[index]);
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _header() {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      decoration: BoxDecoration(
        gradient: kqwHeaderGradient,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.storefront_rounded,
                    color: Colors.white, size: 24),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('超级展位',
                        style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: Colors.white)),
                    SizedBox(height: 2),
                    Text('逛商家名录 · 发现更多优质商家',
                        style: TextStyle(fontSize: 12, color: Colors.white70)),
                  ],
                ),
              ),
              if (_total > 0)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text('$_total 家',
                      style: const TextStyle(
                          fontSize: 12,
                          color: Colors.white,
                          fontWeight: FontWeight.w600)),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            height: 42,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                const Icon(Icons.search, size: 20, color: kqwTextSecondary),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _search(),
                    decoration: const InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      hintText: '搜索商家名称 / 分类 / 地址',
                      hintStyle:
                          TextStyle(fontSize: 13, color: Color(0xFF9AA3B2)),
                    ),
                    style: const TextStyle(fontSize: 14),
                  ),
                ),
                IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  icon: const Icon(Icons.arrow_forward_rounded,
                      size: 20, color: kqwPrimary),
                  onPressed: _search,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _loadMoreTile() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Center(
        child: TextButton(
          onPressed: _loadingMore ? null : _loadMore,
          child: _loadingMore
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('加载更多'),
        ),
      ),
    );
  }

  Widget _merchantCard(MerchantInfo item) {
    final desc = plainTextFromHtml(item.description);
    final address = item.address.trim();
    final subtitle = desc.isNotEmpty ? desc : address;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/exhibition/${item.id}'),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              MerchantAvatar(merchant: item, size: 52),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF1F2430)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: kqwPrimary.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            item.displayCategory,
                            style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: kqwPrimary),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      subtitle.isEmpty ? '点击查看商家详情' : subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 12,
                          height: 1.45,
                          color: Color(0xFF8A94A6)),
                    ),
                    if (address.isNotEmpty && desc.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          const Icon(Icons.location_on_outlined,
                              size: 13, color: Color(0xFF9AA3B2)),
                          const SizedBox(width: 3),
                          Expanded(
                            child: Text(
                              address,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 11, color: Color(0xFF9AA3B2)),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 6),
              const Icon(Icons.chevron_right,
                  size: 20, color: Color(0xFFB6BDC9)),
            ],
          ),
        ),
      ),
    );
  }
}

/// 商家头像：有 logo 显示图片，否则用品牌渐变 + 首字兜底
class MerchantAvatar extends StatelessWidget {
  const MerchantAvatar({
    super.key,
    required this.merchant,
    this.size = 52,
  });

  final MerchantInfo merchant;
  final double size;

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [kqwPrimary, kqwAccent]),
        borderRadius: BorderRadius.circular(size * 0.28),
      ),
      child: Text(
        merchant.initial,
        style: TextStyle(
            fontSize: size * 0.4,
            fontWeight: FontWeight.w700,
            color: Colors.white),
      ),
    );
    if (merchant.logo.trim().isEmpty) return fallback;
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.28),
      child: Image.network(
        merchant.logo,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => fallback,
        loadingBuilder: (context, child, progress) =>
            progress == null ? child : fallback,
      ),
    );
  }
}
