import '../api_client.dart';
import '../models/recharge.dart';
import '../request_no.dart';

/// C 端充值页接口（`/recharge/*`，仅 `is_recharge_user=1` 的充值人可调用）。
///
/// - 按手机号查会员：`GET /recharge/member?phone=`
/// - 充值奖励模板：`GET /recharge/templates`（`recharge_reward_template` 表）
/// - 返利活动：`GET /recharge/rebate-activities`（`rebate_activity` 表，全量列表）
/// - 提交充值：`POST /recharge/submit`
class RechargeApi {
  RechargeApi({ApiClient? client}) : _api = client ?? api;

  final ApiClient _api;

  Future<RechargeMember> searchMember(String phone) async {
    final json = await _api.get<Map<String, dynamic>>(
      '/recharge/member',
      query: {'phone': phone},
    );
    return RechargeMember.fromJson(json);
  }

  /// 提交充值（`POST /recharge/submit`，仅充值人）：按比例给客户/直接推荐人/团队长入账。
  ///
  /// 比例字段按 APP 零基命名传递：`l0/l1/l2` 分别对应模板的 `l1/l2/l3`；
  /// `requestNo` 为幂等键，重试必须复用同一个值。
  Future<RechargeSubmitResult> submit({
    required String phone,
    required int amount,
    required double customer,
    required double l0,
    required double l1,
    required double l2,
    double teamLeader = 0,
    String? templateName,
    String? requestNo,
  }) async {
    final json = await _api.post<Map<String, dynamic>>(
      '/recharge/submit',
      body: {
        'phone': phone,
        'amount': amount,
        'customer': customer,
        'l0': l0,
        'l1': l1,
        'l2': l2,
        'teamLeader': teamLeader,
        if (templateName != null && templateName.trim().isNotEmpty)
          'templateName': templateName.trim(),
        'requestNo': requestNo ?? newRequestNo(),
      },
    );
    return RechargeSubmitResult.fromJson(json);
  }

  /// 充值奖励模板列表（`GET /recharge/templates`，recharge_reward_template 表）
  Future<List<RechargeTemplate>> templates() async {
    final json = await _api.get<Map<String, dynamic>>('/recharge/templates');
    final list = json['list'];
    if (list is! List) return const [];
    return list
        .whereType<Map>()
        .map((e) => RechargeTemplate.fromJson(e.cast<String, dynamic>()))
        .toList();
  }

  Future<List<RebateActivity>> rebateActivities() async {
    final json = await _api.get<Map<String, dynamic>>(
      '/recharge/rebate-activities',
    );
    final list = json['list'];
    if (list is! List) return const [];
    return list
        .whereType<Map>()
        .map((e) => RebateActivity.fromJson(e.cast<String, dynamic>()))
        .toList();
  }
}

final RechargeApi rechargeApi = RechargeApi();
