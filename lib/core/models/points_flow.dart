/// 积分流水（`GET /points/flows`）。
///
/// `flowType` 是前端数字 1~14（库内字符串枚举已在服务端映射），
/// `delta` / `balanceAfter` 为 BigInt 字符串（负数表示扣减）。
class PointsFlowItem {
  const PointsFlowItem({
    required this.id,
    required this.flowType,
    required this.typeName,
    required this.delta,
    required this.balanceAfter,
    required this.bizNo,
    required this.remark,
    this.createdAt,
  });

  final String id;

  /// 1 达标入队 / 2 推荐达标奖励 / 3 团队分红 / 4 任务奖励 / 5 商城兑换扣减
  /// 6 晋级礼奖励 / 7 后台人工调账 / 8 订单取消退回 / 9 积分礼包充值
  /// 10 其他 / 11 会员互赠（后端 `GIFT_PEER` 单独成类，与晋级礼区分）
  /// 12 返利充值 / 13 系统积分 / 14 商城返现
  final int flowType;
  final String typeName;

  /// 变动值（带符号）
  final String delta;

  /// 变动后余额
  final String balanceAfter;

  final String bizNo;
  final String remark;
  final DateTime? createdAt;

  factory PointsFlowItem.fromJson(Map<String, dynamic> json) => PointsFlowItem(
        id: '${json['id'] ?? ''}',
        flowType: (json['flowType'] as num?)?.toInt() ?? 10,
        typeName: json['typeName'] as String? ?? '',
        delta: '${json['delta'] ?? '0'}',
        balanceAfter: '${json['balanceAfter'] ?? '0'}',
        bizNo: json['bizNo'] as String? ?? '',
        remark: json['remark'] as String? ?? '',
        createdAt: DateTime.tryParse('${json['createdAt'] ?? ''}'),
      );

  bool get isIncome => !delta.startsWith('-') && delta != '0';

  /// 带符号展示：+100 / -50
  String get deltaLabel => isIncome ? '+$delta' : delta;

  /// 流水类型筛选项（与后端 flowType 编号对齐）
  static const Map<int, String> typeLabels = {
    1: '达标入队积分',
    2: '推荐达标奖励',
    3: '团队分红',
    4: '任务奖励',
    5: '商城兑换扣减',
    6: '晋级礼奖励',
    7: '后台人工调账',
    8: '订单取消退回',
    9: '积分礼包充值',
    11: '会员互赠',
    12: '返利充值',
    13: '系统积分',
    14: '商城返现',
    10: '其他',
  };

  /// 流水页筛选项的短文案（chip 位置窄，用比 [typeLabels] 更短的标签）
  ///
  /// 与 [typeLabels] 同处维护：后端新增 flowType 时两张表一起改，
  /// 页面不再另写一份 `flowType → 文案` 列表。
  static const Map<int, String> filterLabels = {
    1: '达标入队',
    2: '推荐奖励',
    3: '团队分红',
    4: '任务奖励',
    5: '商城兑换',
    9: '礼包充值',
    11: '会员互赠',
    12: '返利充值',
    13: '系统积分',
    14: '商城返现',
    10: '其他',
  };
}
