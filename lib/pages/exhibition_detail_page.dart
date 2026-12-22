import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/api/merchant_api.dart';
import '../core/api_client.dart';
import '../core/auth_provider.dart';
import '../core/html_content.dart';
import '../core/models/merchant.dart';
import '../core/theme.dart';
import '../core/toast.dart';
import '../core/widgets/async_view.dart';
import 'exhibition_page.dart' show MerchantAvatar;

/// 超级展位·商家详情（`/exhibition/:id`）
///
/// 展示商家基础信息、在售商品与最新留言，底部提供留言输入与提交。
class ExhibitionDetailPage extends StatefulWidget {
  const ExhibitionDetailPage({
    super.key,
    required this.merchantId,
    this.api,
  });

  final String merchantId;
  final MerchantApi? api;

  @override
  State<ExhibitionDetailPage> createState() => _ExhibitionDetailPageState();
}

class _ExhibitionDetailPageState extends State<ExhibitionDetailPage> {
  final TextEditingController _messageController = TextEditingController();
  MerchantDetail? _detail;
  bool _loading = true;
  bool _submitting = false;
  String? _error;

  MerchantApi get _api => widget.api ?? merchantApi;

  /// 当前登录用户 id；未登录或测试未注入 AuthProvider 时返回空串（看作没有自己的留言）
  String get _selfUserId {
    try {
      return context.read<AuthProvider>().user?.id ?? '';
    } catch (_) {
      return '';
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final detail = await _api.detail(widget.merchantId);
      if (!mounted) return;
      setState(() => _detail = detail);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.displayMessage);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _submitMessage() async {
    if (_submitting) return;
    final content = _messageController.text.trim();
    if (content.isEmpty) {
      showToast(context, '请输入留言内容');
      return;
    }
    if (content.length > 500) {
      showToast(context, '留言内容最多 500 字');
      return;
    }
    final selfId = _selfUserId;
    setState(() => _submitting = true);
    try {
      final saved = await _api.addMessage(widget.merchantId, content);
      if (!mounted) return;
      _messageController.clear();
      FocusScope.of(context).unfocus();
      // 刚提交的留言一定属于自己：接口未回传 userId 时用当前用户 id 补上
      final message =
          selfId.isEmpty ? saved : saved.copyWith(userId: selfId);
      final current = _detail;
      if (current != null) {
        setState(() {
          _detail = current.copyWith(
            messages: [message, ...current.messages],
          );
        });
      }
      showToast(context, '留言提交成功');
    } on ApiException catch (e) {
      if (mounted) showToast(context, e.displayMessage);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = _detail?.merchant.displayName ?? '商家详情';
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: AsyncStateView(
        loading: _loading,
        error: _error,
        isEmpty: false,
        onRetry: _load,
        child: _content(),
      ),
    );
  }

  Widget _content() {
    final detail = _detail;
    if (detail == null) return const SizedBox.shrink();
    final merchant = detail.merchant;

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          _merchantHeader(merchant),
          const SizedBox(height: 12),
          _infoCard(merchant),
          if (detail.products.isNotEmpty) ...[
            const SizedBox(height: 12),
            _productsCard(detail.products),
          ],
          const SizedBox(height: 12),
          _messageComposer(),
          const SizedBox(height: 12),
          _messagesCard(detail.messages),
        ],
      ),
    );
  }

  Widget _merchantHeader(MerchantInfo merchant) {
    final description = merchant.description.trim();
    final logo = merchant.logo.trim();
    final hasRichDescription = parseHtmlBlocks(description).isNotEmpty;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (logo.isNotEmpty) _coverImage(logo),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (logo.isEmpty) ...[
                      MerchantAvatar(merchant: merchant, size: 64),
                      const SizedBox(width: 14),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            merchant.displayName,
                            style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF1F2430)),
                          ),
                          if (merchant.category.trim().isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: kqwPrimary.withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                merchant.displayCategory,
                                style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: kqwPrimary),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
                if (hasRichDescription) ...[
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF7F8FA),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: HtmlContentView(
                      html: description,
                      textStyle: const TextStyle(
                          fontSize: 13,
                          height: 1.65,
                          color: Color(0xFF4A5568)),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _coverImage(String url) {
    Widget fallback = Container(
      height: 160,
      color: const Color(0xFFF7F8FA),
      alignment: Alignment.center,
      child: const Icon(Icons.storefront_rounded,
          size: 40, color: Color(0xFFC5CCD6)),
    );
    return Image.network(
      url,
      height: 160,
      width: double.infinity,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => fallback,
      loadingBuilder: (context, child, progress) =>
          progress == null ? child : fallback,
    );
  }

  Widget _infoCard(MerchantInfo merchant) {
    final rows = <Widget>[];
    void addRow(IconData icon, String label, String value) {
      if (value.trim().isEmpty) return;
      if (rows.isNotEmpty) {
        rows.add(const Divider(height: 20, color: Color(0xFFF0F2F6)));
      }
      rows.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: kqwPrimary),
            const SizedBox(width: 8),
            SizedBox(
              width: 64,
              child: Text(label,
                  style: const TextStyle(
                      fontSize: 13, color: Color(0xFF8A94A6))),
            ),
            Expanded(
              child: Text(
                value.trim(),
                style: const TextStyle(
                    fontSize: 14, height: 1.5, color: Color(0xFF1F2430)),
              ),
            ),
          ],
        ),
      );
    }

    addRow(Icons.person_outline, '联系人', merchant.contactName);
    addRow(Icons.phone_outlined, '联系电话', merchant.maskedContactPhone);
    addRow(Icons.location_on_outlined, '商家地址', merchant.address);

    if (rows.isEmpty) {
      rows.add(const Text('商家暂未完善联系信息',
          style: TextStyle(fontSize: 13, color: Color(0xFF8A94A6))));
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _sectionTitle(Icons.info_outline, '商家信息'),
            const SizedBox(height: 12),
            ...rows,
          ],
        ),
      ),
    );
  }

  Widget _productsCard(List<MerchantProduct> products) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _sectionTitle(Icons.card_giftcard_outlined, '商家商品'),
            const SizedBox(height: 10),
            for (var i = 0; i < products.length; i++) ...[
              if (i > 0) const Divider(height: 18, color: Color(0xFFF0F2F6)),
              _productRow(products[i]),
            ],
          ],
        ),
      ),
    );
  }

  Widget _productRow(MerchantProduct product) {
    final cover = product.cover.trim();
    final fallback = Container(
      width: 44,
      height: 44,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xFFFFF3F0),
        borderRadius: BorderRadius.circular(10),
      ),
      child: const Icon(Icons.local_offer_outlined,
          size: 20, color: kqwPrimary),
    );
    return Row(
      children: [
        if (cover.isEmpty)
          fallback
        else
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Image.network(
              cover,
              width: 44,
              height: 44,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => fallback,
              loadingBuilder: (context, child, progress) =>
                  progress == null ? child : fallback,
            ),
          ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                product.displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: 14, fontWeight: FontWeight.w600),
              ),
              if (product.detail.trim().isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  product.detail.trim(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 12, color: Color(0xFF8A94A6)),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 8),
        Text('${product.pointsLabel} 积分',
            style: pointsTextStyle(size: 14)),
      ],
    );
  }

  Widget _messageComposer() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _sectionTitle(Icons.chat_bubble_outline, '留言咨询'),
            const SizedBox(height: 4),
            const Text(
              '留下您想咨询的问题，商家会尽快查看',
              style: TextStyle(fontSize: 12, color: Color(0xFF8A94A6)),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _messageController,
              minLines: 3,
              maxLines: 5,
              maxLength: 500,
              textInputAction: TextInputAction.newline,
              decoration: InputDecoration(
                hintText: '请输入留言内容（最多 500 字）',
                hintStyle:
                    const TextStyle(fontSize: 13, color: Color(0xFF9AA3B2)),
                filled: true,
                fillColor: const Color(0xFFF7F8FA),
                contentPadding: const EdgeInsets.all(12),
                counterStyle:
                    const TextStyle(fontSize: 11, color: Color(0xFF9AA3B2)),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFFE6EAF0)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFFE6EAF0)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: kqwPrimary),
                ),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _submitting ? null : _submitMessage,
                icon: _submitting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.send_rounded, size: 18),
                label: Text(_submitting ? '提交中...' : '提交留言'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _messagesCard(List<MerchantMessage> messages) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _sectionTitle(Icons.forum_outlined, '最新留言'),
            const SizedBox(height: 10),
            if (messages.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Center(
                  child: Text('暂无留言，快来抢沙发',
                      style: TextStyle(
                          fontSize: 13, color: Color(0xFF9AA3B2))),
                ),
              )
            else
              for (var i = 0; i < messages.length; i++) ...[
                if (i > 0)
                  const Divider(height: 20, color: Color(0xFFF0F2F6)),
                _messageRow(messages[i]),
              ],
          ],
        ),
      ),
    );
  }

  Widget _messageRow(MerchantMessage message) {
    final selfId = _selfUserId;
    final isOwn = selfId.isNotEmpty && message.userId == selfId;
    final contentText = isOwn ? message.content : message.maskedContent;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 34,
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: kqwPrimary.withValues(alpha: 0.08),
            shape: BoxShape.circle,
          ),
          child: Text(
            message.initial,
            style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: kqwPrimary),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      message.userName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ),
                  Text(
                    formatShortTime(message.createdAt),
                    style: const TextStyle(
                        fontSize: 11, color: Color(0xFF9AA3B2)),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                contentText,
                style: const TextStyle(
                    fontSize: 13, height: 1.55, color: Color(0xFF4A5568)),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _sectionTitle(IconData icon, String title) {
    return Row(
      children: [
        Icon(icon, size: 18, color: kqwPrimary),
        const SizedBox(width: 6),
        Text(title,
            style: const TextStyle(
                fontSize: 15, fontWeight: FontWeight.w600)),
      ],
    );
  }
}
