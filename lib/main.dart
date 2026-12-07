import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import 'core/app_router.dart';
import 'core/app_update.dart';
import 'core/auth_provider.dart';
import 'core/localization.dart';
import 'core/migration_gift_prompt.dart';
import 'core/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 先恢复本地登录态再建路由：GoRouter 的 initialLocation 依赖 loggedIn，
  // 否则每次冷启动都会先闪一下登录页。
  final auth = AuthProvider();
  await auth.init();
  runApp(KqwApp(auth: auth));
}

class KqwApp extends StatefulWidget {
  const KqwApp({super.key, required this.auth, this.updater});

  final AuthProvider auth;

  /// 版本检查器（测试可注入；生产用全局 appUpdateChecker）
  final AppUpdateChecker? updater;

  @override
  State<KqwApp> createState() => _KqwAppState();
}

class _KqwAppState extends State<KqwApp> {
  /// 登录态与路由都只创建一次：GoRouter 若在 Consumer 的 builder 里新建，
  /// 任何 notifyListeners()（如 updateProfile）都会重建路由并把导航重置回 initialLocation。
  late final GoRouter _router = appRouter(widget.auth, navigatorKey: _navigatorKey);

  /// 根导航器：更新弹窗要挂在它下面，才不依赖当前停在哪个路由
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();

  late final AppUpdateChecker _updater = widget.updater ?? appUpdateChecker;

  /// 迁移礼包提示是否正在显示：登录与资料刷新可能连着通知，避免叠两个弹窗
  bool _giftPromptShowing = false;

  /// 本次进程内是否已经判定并弹过迁移礼包：弹窗只有并发互斥，不复位就会在
  /// 用户关掉（未同意）后被后续 auth 通知（token 轮换、资料刷新）反复重弹。
  bool _giftPromptChecked = false;

  @override
  void initState() {
    super.initState();
    // 登录成功、/user/me 取回 regSource 都会 notifyListeners，
    // 这里统一在状态变化后判定一次，冷启动与运行中登录两条路都能弹到
    widget.auth.addListener(_onAuthChanged);
    // 冷启动查版本：首帧之后再发请求，既不拖慢启动，也不依赖登录态
    // （未登录停在登录页时同样要提示更新）。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = _navigatorKey.currentContext;
      if (context != null) _updater.check(context);
      _maybeShowMigrationGift();
    });
  }

  void _onAuthChanged() {
    // 通知可能发生在 build 期间，推到帧末再弹，避免在构建中开路由
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShowMigrationGift());
  }

  /// 迁移礼包提示：L2 + 老系统导入（reg_source=2）的首启提示，同意后不再弹
  Future<void> _maybeShowMigrationGift() async {
    if (!mounted || _giftPromptShowing || _giftPromptChecked) return;
    final context = _navigatorKey.currentContext;
    if (context == null) return;
    final user = widget.auth.user;
    // 先占位再 await：同一帧里可能排着两个回调（首帧 + 登录后通知），
    // 等 shouldShow 的磁盘读返回才置位的话，两边都能通过守卫、叠出两个弹窗
    _giftPromptShowing = true;
    try {
      if (!await MigrationGiftPrompt.shouldShow(user)) return;
      // 判定为「该弹」就在本次进程内锁死：用户关掉弹窗（没同意）后再来
      // token 轮换/资料刷新等 auth 通知，不会又弹一次同样的模态框
      _giftPromptChecked = true;
      // 等待磁盘读间可能已切页/销毁，取到的导航 context 要自己确认还能用
      final navContext = _navigatorKey.currentContext;
      if (!mounted || navContext == null || !navContext.mounted) return;
      await MigrationGiftPrompt.maybeShow(navContext, user);
    } finally {
      _giftPromptShowing = false;
    }
  }

  @override
  void dispose() {
    widget.auth.removeListener(_onAuthChanged);
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<AuthProvider>.value(
      value: widget.auth,
      child: MaterialApp.router(
        title: '超级展业',
        debugShowCheckedModeBanner: false,
        theme: kqwTheme,
        // 全局只支持简体中文：内置文案（复制/粘贴/返回）统一走中文，
        // 配置见 core/localization.dart
        locale: kAppLocale,
        supportedLocales: kSupportedLocales,
        localizationsDelegates: kLocalizationsDelegates,
        routerConfig: _router,
      ),
    );
  }
}
