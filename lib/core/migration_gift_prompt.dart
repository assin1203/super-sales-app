import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models/user_info.dart';

/// 「系统迁移用户礼包」一次性提示。
///
/// 老系统导入的用户（`reg_source = 2`）等级到 L2 后，App 首启或登录后弹一次：
/// 告知系统赠送 200 升级礼包、需补交 200 积分；点「同意」后把用户 id 记到本地，
/// 之后冷启动、重新登录都不再弹。
///
/// 条件是「迁移来源 + 等级到 L2」，与后端 `isEntryFeeDebtUser`（`reg_source=2`
/// 且 `level>=L2`，即待补缴 200 档房入场费的口径）保持一致：只给真正欠费的
/// 导入会员弹，避免自主注册的 L2 用户看到无关提示。
class MigrationGiftPrompt {
  const MigrationGiftPrompt._();

  /// 已点过「同意」的用户 id：本机换账号登录时按 id 重新判定
  static const ackedUserIdKey = 'kqw.migration_gift_acked_user';

  /// 老系统导入的注册来源标值
  static const regSourceImported = 2;

  /// 是否满足弹出条件（null / 未登录 / 已同意过都不弹）
  static Future<bool> shouldShow(UserInfo? user) async {
    if (user == null || user.id.isEmpty) return false;
    if (user.regSource != regSourceImported) return false;
    if (user.level < 2) return false;
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(ackedUserIdKey) != user.id;
  }

  /// 记下「已同意」的用户 id，之后同一用户不再弹
  static Future<void> markAcked(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(ackedUserIdKey, userId);
  }

  /// 该用户是否已同意过（测试与页面自查用）
  static Future<bool> hasAcked(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(ackedUserIdKey) == userId;
  }

  /// 条件满足就弹一次并等待用户处理；弹了返回 true，未弹返回 false。
  ///
  /// 只有点「同意」才落盘标记，点遮罩/返回键关闭的下次启动仍会再提示。
  static Future<bool> maybeShow(BuildContext context, UserInfo? user) async {
    if (!await shouldShow(user)) return false;
    if (!context.mounted) return false;

    final accepted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const MigrationGiftDialog(),
    );
    if (accepted == true) await markAcked(user!.id);
    return true;
  }
}

/// 提示弹窗本体：告知迁移礼包与需补交的积分，只有一个「同意」出口
class MigrationGiftDialog extends StatelessWidget {
  const MigrationGiftDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('系统迁移礼包'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '你是从老系统迁移过来的用户，平台已为你保留原有等级。',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 10),
            Text(
              '系统送你一份 200 升级礼包，补交 200 积分后即可使用。',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 10),
            Text(
              '点击「同意」后不再提示。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('同意'),
        ),
      ],
    );
  }
}
