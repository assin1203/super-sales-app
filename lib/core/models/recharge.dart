/// 去掉百分比数值无意义的小数位：10.00 → 10，12.50 → 12.5
String formatRateValue(double rate) =>
    rate.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

/// 充值页按手机号查询到的会员（`GET /recharge/member`）
class RechargeMember {
  const RechargeMember({
    required this.id,
    required this.phone,
    required this.nickname,
    required this.level,
    this.isRechargeUser = false,
  });

  final String id;
  final String phone;
  final String nickname;
  final int level;
  final bool isRechargeUser;

  factory RechargeMember.fromJson(Map<String, dynamic> json) => RechargeMember(
        id: '${json['id'] ?? ''}',
        phone: '${json['phone'] ?? ''}',
        nickname: '${json['nickname'] ?? ''}',
        level: (json['level'] as num?)?.toInt() ?? 0,
        isRechargeUser: json['isRechargeUser'] == true,
      );

  String get displayName {
    final name = nickname.trim();
    return name.isEmpty ? phone : name;
  }

  String get levelLabel => 'L$level';
}

/// 返利活动默认分配比例明细
class RebateRatio {
  const RebateRatio({required this.name, required this.rate});

  final String name;
  final double rate;

  factory RebateRatio.fromJson(Map<String, dynamic> json) => RebateRatio(
        name: '${json['name'] ?? ''}',
        rate: (json['rate'] as num?)?.toDouble() ?? 0,
      );

  String get rateValue => formatRateValue(rate);

  String get rateLabel => '$rateValue%';
}

/// 返利充值分润对象（直接推荐人 / 团队长）
class RechargeRewardShare {
  const RechargeRewardShare({
    required this.userId,
    this.level,
    required this.rate,
    required this.points,
  });

  final String userId;
  final int? level;
  final double rate;
  final String points;

  factory RechargeRewardShare.fromJson(Map<String, dynamic> json) =>
      RechargeRewardShare(
        userId: '${json['userId'] ?? ''}',
        level: (json['level'] as num?)?.toInt(),
        rate: (json['rate'] as num?)?.toDouble() ?? 0,
        points: '${json['points'] ?? '0'}',
      );
}

/// 提交充值结果（`POST /recharge/submit`）
class RechargeSubmitResult {
  const RechargeSubmitResult({
    required this.recordId,
    required this.bizNo,
    required this.phone,
    required this.points,
    required this.templateName,
    required this.customerRate,
    required this.customerPoints,
    this.referrer,
    this.teamLeader,
    required this.replayed,
  });

  final String recordId;
  final String bizNo;
  final String phone;
  final String points;
  final String templateName;
  final double customerRate;
  final String customerPoints;
  final RechargeRewardShare? referrer;
  final RechargeRewardShare? teamLeader;
  final bool replayed;

  factory RechargeSubmitResult.fromJson(Map<String, dynamic> json) {
    final customer = json['customer'];
    final referrer = json['referrer'];
    final teamLeader = json['teamLeader'];
    return RechargeSubmitResult(
      recordId: '${json['recordId'] ?? ''}',
      bizNo: '${json['bizNo'] ?? ''}',
      phone: '${json['phone'] ?? ''}',
      points: '${json['points'] ?? '0'}',
      templateName: '${json['templateName'] ?? ''}',
      customerRate: customer is Map
          ? (customer['rate'] as num?)?.toDouble() ?? 0
          : 0,
      customerPoints:
          customer is Map ? '${customer['points'] ?? '0'}' : '0',
      referrer: referrer is Map
          ? RechargeRewardShare.fromJson(referrer.cast<String, dynamic>())
          : null,
      teamLeader: teamLeader is Map
          ? RechargeRewardShare.fromJson(teamLeader.cast<String, dynamic>())
          : null,
      replayed: json['replayed'] == true,
    );
  }
}

/// 充值奖励模板（`GET /recharge/templates`，对应 recharge_reward_template 表）
///
/// 后台字段 customer/l1/l2/l3/teamLeader 依次对应 App 的客户所得比例/L0/L1/L2/团队长。
class RechargeTemplate {
  const RechargeTemplate({
    required this.id,
    required this.name,
    required this.customer,
    required this.l0,
    required this.l1,
    required this.l2,
    required this.teamLeader,
  });

  final String id;
  final String name;
  final double customer;
  final double l0;
  final double l1;
  final double l2;
  final double teamLeader;

  factory RechargeTemplate.fromJson(Map<String, dynamic> json) {
    return RechargeTemplate(
      id: '${json['id'] ?? ''}',
      name: '${json['templateName'] ?? ''}',
      customer: (json['customer'] as num?)?.toDouble() ?? 0,
      l0: (json['l1'] as num?)?.toDouble() ?? 0,
      l1: (json['l2'] as num?)?.toDouble() ?? 0,
      l2: (json['l3'] as num?)?.toDouble() ?? 0,
      teamLeader: (json['teamLeader'] as num?)?.toDouble() ?? 0,
    );
  }

  /// 展示顺序：客户所得 / L0 / L1 / L2 / 团队长
  List<(String, double)> get ratioEntries => [
        ('客户', customer),
        ('L0', l0),
        ('L1', l1),
        ('L2', l2),
        ('团队长', teamLeader),
      ];
}

/// 充值返利奖励模板配置（`GET /recharge/rebate-activities`，对应 rebate_activity 表）
class RebateActivity {
  const RebateActivity({
    required this.id,
    required this.name,
    required this.defaultRatios,
  });

  final String id;
  final String name;
  final List<RebateRatio> defaultRatios;

  factory RebateActivity.fromJson(Map<String, dynamic> json) {
    final ratios = json['defaultRatios'];
    return RebateActivity(
      id: '${json['id'] ?? ''}',
      name: '${json['name'] ?? ''}',
      defaultRatios: ratios is List
          ? ratios
              .whereType<Map>()
              .map((e) => RebateRatio.fromJson(e.cast<String, dynamic>()))
              .toList()
          : const [],
    );
  }
}
