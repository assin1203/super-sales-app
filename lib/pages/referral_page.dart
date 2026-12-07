import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core/api/user_api.dart';
import '../core/api_client.dart';
import '../core/models/invite.dart';
import '../core/models/poster_bg.dart';
import '../core/theme.dart';
import '../core/toast.dart';
import '../core/widgets/async_view.dart';

/// 推广中心（FR-12.x：我的推广码 / 推广二维码 / 3 级人数分布 / 推荐奖励 / 下级明细）
///
/// 数据源 `GET /user/invite`（码 + 统计）、`GET /user/invite/records`（分页明细）
/// 与 `GET /user/poster-bgs`（海报背景图池）。
/// 海报 = 背景模版 + 固定二维码叠层（二维码不随模版变）；长按整张海报保存为 PNG
/// 到系统相册（RepaintBoundary 截图 + gal）。
class ReferralPage extends StatefulWidget {
  const ReferralPage({super.key, this.api});

  /// 便于测试注入，缺省用全局 [userApi]
  final UserApi? api;

  @override
  State<ReferralPage> createState() => _ReferralPageState();
}

class _ReferralPageState extends State<ReferralPage> {
  /// 「复制推广链接」下方的模块（统计 / 三级人数分布 / 下级明细）当前不展示，
  /// 推广页只保留推广码与二维码；需要恢复时改成 true。
  static const bool _showSections = false;

  /// 页尾「我的推广码」大卡片当前不展示（推荐码已印在海报二维码下方）；
  /// 需要恢复时改成 true。
  static const bool _showCodeCard = false;

  InviteSummary _summary = InviteSummary.empty;
  List<InviteRecord> _records = const [];
  bool _loading = true;
  String? _error;

  /// 海报截图区域（长按保存时按它取像素，含固定二维码叠层）
  final GlobalKey _posterKey = GlobalKey();
  bool _saving = false;

  UserApi get _api => widget.api ?? userApi;

  /// 模版横滑：内置默认模版恒在首位，其后接后端轮换背景图
  List<PosterBg> _templates = const [PosterBg.builtin];
  int _selected = 0;

  /// 头像占位字：昵称为空或全空白时 `characters.first` 会抛 StateError，
  /// 一条脏数据就会让整页报错，这里兜成 '?'。
  String _initial(String name) {
    final trimmed = name.trim();
    return trimmed.isEmpty ? '?' : trimmed.characters.first;
  }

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
      final summary = await _api.invite();
      if (!mounted) return;
      setState(() => _summary = summary);
      // 模版查询失败只影响横滑：回落内置默认模版，不连带把推广码清掉。
      // 不能只接 ApiException：老后端返回非列表（对象/HTML）时转换会抛
      // TypeError/FormatException，穿出去会整段跳过 _load 后半段。
      try {
        final bgs = await _api.posterBgs();
        if (mounted) {
          setState(() {
            // 后端若把内置模版也入库并返回，拼前按 id 去重，否则同 key 重复崩横滑
            _templates = [
              PosterBg.builtin,
              ...bgs.where((b) => b.id != PosterBg.builtin.id),
            ];
            _selected = 0;
          });
        }
      } catch (_) {
        // 老后端没有该端点、返回非列表：保持内置默认模版
      }
      // 区块隐藏时不再白拉 50 条下级明细；明细失败只影响它自己的区块，
      // 不能连带把推广码清成「——」（推广码只依赖 invite 接口）。
      if (_showSections) {
        try {
          final records = (await _api.inviteRecords(pageSize: 50)).items;
          if (mounted) setState(() => _records = records);
        } on ApiException catch (e) {
          if (mounted) setState(() => _error = e.displayMessage);
        }
      }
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

  Future<void> _copy(String text, String label) async {
    if (text.isEmpty) {
      showToast(context, '$label 还没生成，稍后下拉刷新');
      return;
    }
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) showToast(context, '$label 已复制');
  }

  /// 长按海报：把整张海报（背景模版 + 固定二维码）截成 PNG 存进系统相册
  ///
  /// 用 RepaintBoundary 抓像素而不是自己拼图，保证保存出来的图和屏幕上一致；
  /// pixelRatio 3 让二维码放大后仍然清晰可扫。
  Future<void> _savePoster() async {
    if (_saving || _summary.inviteUrl.isEmpty) return;
    setState(() => _saving = true);
    HapticFeedback.mediumImpact();
    ui.Image? image;
    try {
      final boundary =
          _posterKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) throw StateError('海报还没渲染完成');
      // 背景是异步解码的 Image（网络模版/asset）：还没解码完就 toImage，抓到的
      // 只有叠层，背景是白板。先等解码进缓存，再抓像素。
      final bg = _templates[_selected.clamp(0, _templates.length - 1)];
      final ImageProvider provider = bg.image == kDefaultPosterAsset
          ? const AssetImage(kDefaultPosterAsset)
          : NetworkImage(bg.image);
      try {
        await precacheImage(provider, context);
      } catch (_) {
        // 背景加载失败时 _bgImage 已经回落内置模版，这里不强求
      }
      if (!mounted) return;
      image = await boundary.toImage(pixelRatio: 3);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw StateError('图片编码失败');
      final bytes = data.buffer.asUint8List();

      if (!await Gal.hasAccess()) {
        final granted = await Gal.requestAccess();
        if (!granted) throw StateError('没有相册权限，请在系统设置里开启');
      }
      await Gal.putImageBytes(bytes, name: 'poster_${_summary.inviteCode}');
      if (mounted) showToast(context, '海报已保存到相册');
    } on GalException catch (e) {
      if (mounted) showToast(context, '保存失败：${e.type.message}');
    } catch (e) {
      if (mounted) showToast(context, '保存失败：$e');
    } finally {
      image?.dispose();
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('推广中心')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // 参考图布局：海报预览在上、模版横滑在下；长按二维码叠层所在的海报保存
            _posterCard(),
            const SizedBox(height: 12),
            _templateStrip(),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () => _copy(_summary.inviteUrl, '推广链接'),
                icon: const Icon(Icons.link, size: 18),
                label: const Text('复制推广链接'),
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              '扫码或复制链接分享给好友，好友注册后自动绑定推荐关系，最多 3 级；'
              '每级达标后推荐奖励积分自动到账。',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11, color: Colors.black45, height: 1.5),
            ),
            const SizedBox(height: 12),
            if (_showCodeCard) _codeCard(),
            // 区块隐藏时错误提示也在可见区给出来，否则失败只会留下一句「生成中…」
            if (!_showSections && _error != null) ...[
              const SizedBox(height: 12),
              _errorCard(),
            ],
            if (_showSections) ...[
              const SizedBox(height: 12),
              ..._sections(),
            ],
          ],
        ),
      ),
    );
  }

  /// 失败提示 + 重试：统计区与「区块隐藏时」的可见区共用
  Widget _errorCard() {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            const Icon(Icons.cloud_off_outlined, size: 36, color: Colors.black26),
            const SizedBox(height: 8),
            Text(_error ?? '加载失败，请稍后重试',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13, color: Colors.black54)),
            TextButton(onPressed: _load, child: const Text('重试')),
          ],
        ),
      ),
    );
  }

  /// 统计与明细：加载中给紧凑转圈，失败给原因 + 重试，成功才渲染卡片
  List<Widget> _sections() {
    if (_loading) {
      return const [
        Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: Center(
            child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        ),
      ];
    }
    if (_error != null) {
      return [_errorCard()];
    }
    return [
      _statsCard(),
      const SizedBox(height: 12),
      _levelCard(),
      const SizedBox(height: 12),
      _recordsCard(),
    ];
  }

  Widget _codeCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: kqwHeaderGradient,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('我的推广码',
              style: TextStyle(color: Colors.white70, fontSize: 12)),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text(
                  _summary.inviteCode.isEmpty ? '生成中…' : _summary.inviteCode,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 26,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 3),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                tooltip: '复制推广码',
                onPressed: () => _copy(_summary.inviteCode, '推广码'),
                icon: const Icon(Icons.copy, color: Colors.white, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text('下级注册时填写推广码即可绑定推荐关系（最多 3 级）',
              style: TextStyle(color: Colors.white70, fontSize: 12)),
        ],
      ),
    );
  }

  /// 海报预览（参考图布局）：背景模版铺满 + 右下固定二维码叠层 + 左下扫码提示；
  /// 长按整张海报保存到相册（截图含二维码叠层）。
  Widget _posterCard() {
    final ready = _summary.inviteUrl.isNotEmpty;
    final bg = _templates[_selected.clamp(0, _templates.length - 1)];
    return GestureDetector(
      key: const ValueKey('poster-preview'),
      onLongPress: ready && !_saving ? _savePoster : null,
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: AspectRatio(
          aspectRatio: 0.7,
          child: RepaintBoundary(
            key: _posterKey,
            child: Stack(
              fit: StackFit.expand,
              children: [
                _bgImage(bg.image),
                // 底部叠层统一贴底排一行：左扫码提示、右二维码卡片（码下带推荐码）。
                // 两者都对齐卡片底边，避免提示文字压在模版副标语上
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 16,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(child: _scanHint()),
                      const SizedBox(width: 12),
                      _qrOverlay(ready),
                    ],
                  ),
                ),
                if (_saving)
                  const Center(
                    child: SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 背景图：内置模版走 asset；后端 URL 走网络，加载失败回落内置模版避免白海报
  Widget _bgImage(String image) {
    if (image == kDefaultPosterAsset) {
      return Image.asset(image, fit: BoxFit.cover);
    }
    return Image.network(
      image,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) =>
          Image.asset(kDefaultPosterAsset, fit: BoxFit.cover),
    );
  }

  /// 左下扫码提示：文案 + 指向二维码的箭头，整列与二维码卡片底边对齐
  Widget _scanHint() {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('长按扫一扫右边二维码',
            style: TextStyle(color: Colors.white, fontSize: 13)),
        SizedBox(height: 6),
        Icon(Icons.arrow_forward, color: Colors.white, size: 30),
      ],
    );
  }

  /// 固定二维码叠层：白底圆角卡片，二维码下面带推荐码（推荐码跟着码一起固定，
  /// 不随模版变）；码内容始终是 inviteUrl。
  Widget _qrOverlay(bool ready) {
    final code = _summary.inviteCode;
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 7),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ready
              ? QrImageView(
                  // key 带推广链接：二维码内容固定，不随模版切换（测试据此断言）
                  key: ValueKey('qr-${_summary.inviteUrl}'),
                  data: _summary.inviteUrl,
                  size: 88,
                  gapless: true,
                  errorCorrectionLevel: QrErrorCorrectLevel.M,
                  backgroundColor: Colors.white,
                )
              : const SizedBox(
                  width: 88,
                  height: 88,
                  child: Center(
                    child: Text('——', style: TextStyle(color: Colors.black26)),
                  ),
                ),
          if (code.isNotEmpty) ...[
            const SizedBox(height: 5),
            SizedBox(
              width: 88,
              // 推荐码长度不定，等比缩到卡片宽度内，避免撑破白卡片
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  code,
                  maxLines: 1,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Colors.black87,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// 模版横滑（参考图底部缩略图条）：内置默认在首位 + 后端轮换背景；选中红框
  Widget _templateStrip() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Row(
          children: [
            Text('选择海报模版',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            Spacer(),
            Text('长按海报保存到相册',
                style: TextStyle(fontSize: 11, color: Colors.black45)),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 96,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _templates.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final t = _templates[i];
              final selected = i == _selected;
              return GestureDetector(
                key: ValueKey('poster-thumb-${t.id}'),
                onTap: () => setState(() => _selected = i),
                child: Container(
                  width: 68,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: selected ? const Color(0xFFE53935) : Colors.black12,
                      width: selected ? 2 : 1,
                    ),
                  ),
                  child: _thumbImage(t.image),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  /// 缩略图：网络图失败给灰底占位图标，不让一条坏 URL 弄崩整条横滑
  Widget _thumbImage(String image) {
    if (image == kDefaultPosterAsset) {
      return Image.asset(image, fit: BoxFit.cover);
    }
    return Image.network(
      image,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => Container(
        color: Colors.grey.shade200,
        child: const Icon(Icons.image_outlined, color: Colors.black26),
      ),
    );
  }

  Widget _statsCard() {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _stat('${_summary.invitedCount}', '直推人数'),
            _stat('${_summary.qualifiedCount}', '已达标'),
            _stat(_summary.totalReward, '累计奖励'),
            _stat(_summary.monthReward, '本月奖励'),
          ],
        ),
      ),
    );
  }

  Widget _stat(String value, String label) {
    return Column(
      children: [
        Text(value,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        const SizedBox(height: 2),
        Text(label,
            style: const TextStyle(fontSize: 11, color: Colors.black45)),
      ],
    );
  }

  Widget _levelCard() {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('三级人数分布',
                style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [1, 2, 3]
                  .map((level) => Column(
                        children: [
                          CircleAvatar(
                            radius: 22,
                            backgroundColor:
                                kqwPrimary.withValues(alpha: 0.1),
                            child: Text('${_summary.levelCount(level)}',
                                style: const TextStyle(
                                    color: kqwPrimary,
                                    fontWeight: FontWeight.w700)),
                          ),
                          const SizedBox(height: 6),
                          Text('$level 级',
                              style: const TextStyle(
                                  fontSize: 12, color: Colors.black54)),
                        ],
                      ))
                  .toList(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _recordsCard() {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('下级明细', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            if (_records.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text('还没有下级，快去分享推广码吧',
                    style: TextStyle(color: Colors.black45)),
              )
            else
              ..._records.map(
                (r) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 16,
                        backgroundColor: Colors.grey.shade200,
                        child: Text(
                          _initial(r.displayName),
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(r.displayName,
                                style: const TextStyle(
                                    fontSize: 14, fontWeight: FontWeight.w500),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis),
                            Text(
                              '${r.levelLabel} · ${formatDate(r.registeredAt)} 注册',
                              style: const TextStyle(
                                  fontSize: 11, color: Colors.black45),
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            r.qualified ? '已达标' : '未达标',
                            style: TextStyle(
                              fontSize: 12,
                              color: r.qualified
                                  ? const Color(0xFF3F8600)
                                  : Colors.black45,
                            ),
                          ),
                          if (r.rewardPoints != '0')
                            Text('+${r.rewardPoints}',
                                style: pointsTextStyle(size: 13)),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
