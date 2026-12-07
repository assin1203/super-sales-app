/// 200 档房入场费补缴状态（`GET /team/entry-fee`）。
///
/// 老系统导入的会员（`reg_source = 2` 且已到 L2）入房时没真扣过 200 档入场费，
/// 后端会把他们的进账先冻结；App 在查看 200 档团队前据此拦一道，补缴后放行。
class EntryFeeStatus {
  const EntryFeeStatus({
    this.required = false,
    this.paid = false,
    this.packageId,
    this.packageName,
    this.fee = 0,
    this.frozenBalance = 0,
    this.balance = 0,
    this.payable = false,
    this.shortfall = 0,
  });

  /// 是否属于需要补缴的用户（导入会员且已到 L2）
  final bool required;

  /// 是否已补缴过（终身一次）
  final bool paid;

  /// 200 档档位 id（档位未配置时为 null）
  final String? packageId;

  /// 200 档档位名（如「200 档」）
  final String? packageName;

  /// 应补缴积分（= 200 档档位的入场积分）
  final int fee;

  /// 当前冻结余额（补缴优先从这里扣）
  final int frozenBalance;

  /// 当前可用余额（冻结不足时补差）
  final int balance;

  /// 现在能否补缴：未补缴且「冻结 + 可用」合计够
  final bool payable;

  /// 还差多少积分（[payable] 为 true 时是 0）
  final int shortfall;

  /// 是否需要拦截：欠费且一个积分都还没补
  bool get unpaid => required && !paid && fee > 0;

  /// 冻结 + 可用合计
  int get totalAvailable => frozenBalance + balance;

  factory EntryFeeStatus.fromJson(Map<String, dynamic> json) => EntryFeeStatus(
        required: json['required'] as bool? ?? false,
        paid: json['paid'] as bool? ?? false,
        packageId: json['packageId']?.toString(),
        packageName: json['packageName'] as String?,
        fee: (json['fee'] as num?)?.toInt() ?? 0,
        frozenBalance: (json['frozenBalance'] as num?)?.toInt() ?? 0,
        balance: (json['balance'] as num?)?.toInt() ?? 0,
        payable: json['payable'] as bool? ?? false,
        shortfall: (json['shortfall'] as num?)?.toInt() ?? 0,
      );
}

/// 补缴成功回执（`POST /team/entry-fee/pay`）
class EntryFeePayResult {
  const EntryFeePayResult({
    this.packageId = '',
    this.fee = 0,
    this.frozenPaid = 0,
    this.balancePaid = 0,
    this.frozenBalance = 0,
    this.balance = 0,
  });

  final String packageId;

  /// 本次补缴的积分总额
  final int fee;

  /// 从冻结余额扣掉的积分
  final int frozenPaid;

  /// 从可用余额补扣的积分
  final int balancePaid;

  /// 补缴后的余额快照
  final int frozenBalance;
  final int balance;

  factory EntryFeePayResult.fromJson(Map<String, dynamic> json) => EntryFeePayResult(
        packageId: '${json['packageId'] ?? ''}',
        fee: (json['fee'] as num?)?.toInt() ?? 0,
        frozenPaid: (json['frozenPaid'] as num?)?.toInt() ?? 0,
        balancePaid: (json['balancePaid'] as num?)?.toInt() ?? 0,
        frozenBalance: (json['frozenBalance'] as num?)?.toInt() ?? 0,
        balance: (json['balance'] as num?)?.toInt() ?? 0,
      );
}
