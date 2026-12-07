import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kqw_app/core/api/team_api.dart';
import 'package:kqw_app/core/api_client.dart';
import 'package:kqw_app/core/models/entry_fee.dart';
import 'package:kqw_app/core/theme.dart';
import 'package:kqw_app/features/team/entry_fee_gate.dart';

/// 打桩的团队接口：只关心补缴状态与补缴动作
class _FakeTeamApi extends TeamApi {
  _FakeTeamApi({this.status, this.statusError, this.payError});

  final EntryFeeStatus? status;

  /// 非空时模拟查询失败（断网 / 后端还没这个接口）
  final ApiException? statusError;

  /// 非空时模拟补缴失败
  final ApiException? payError;

  int payCalls = 0;

  @override
  Future<EntryFeeStatus> entryFeeStatus() async {
    if (statusError != null) throw statusError!;
    return status ?? const EntryFeeStatus();
  }

  @override
  Future<EntryFeePayResult> payEntryFee() async {
    payCalls++;
    if (payError != null) throw payError!;
    return const EntryFeePayResult(fee: 200, frozenPaid: 200);
  }
}

/// 欠费状态：导入会员、还没补缴、积分够
const _unpaid = EntryFeeStatus(
  required: true,
  paid: false,
  packageName: '基础房',
  fee: 200,
  frozenBalance: 150,
  balance: 100,
  payable: true,
);

const _unpaidShort = EntryFeeStatus(
  required: true,
  paid: false,
  fee: 200,
  frozenBalance: 30,
  balance: 20,
  payable: false,
  shortfall: 150,
);

void main() {
  /// 挂一个按钮模拟「点 200 档团队入口」，返回拦截结果（null = 还没结束）
  Future<bool? Function()> pumpGate(WidgetTester tester, TeamApi api) async {
    bool? allowed;
    await tester.pumpWidget(
      MaterialApp(
        theme: kqwTheme,
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () async {
                  allowed = await ensureEntryFeePaid(context, api: api);
                },
                child: const Text('查看 200 档团队'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('查看 200 档团队'));
    await tester.pumpAndSettle();
    return () => allowed;
  }

  testWidgets('欠费用户：弹窗说明补缴 200 积分，点稍后进不去', (tester) async {
    final api = _FakeTeamApi(status: _unpaid);
    final result = await pumpGate(tester, api);

    expect(find.text('需补缴 200 积分'), findsOneWidget);
    expect(find.textContaining('「基础房」的入场费没有扣'), findsOneWidget);
    expect(find.text('补缴 200 积分后才能进入「基础房」查看团队。'), findsOneWidget);
    // 冻结 / 可用余额都给出
    expect(find.text('冻结积分'), findsOneWidget);
    expect(find.text('150'), findsOneWidget);
    expect(find.text('可用积分'), findsOneWidget);
    expect(find.text('100'), findsOneWidget);

    await tester.tap(find.text('稍后再说'));
    await tester.pumpAndSettle();

    expect(find.text('需补缴 200 积分'), findsNothing);
    expect(result(), isFalse);
    expect(api.payCalls, 0);
  });

  testWidgets('欠费用户：点立即补缴后放行', (tester) async {
    final api = _FakeTeamApi(status: _unpaid);
    final result = await pumpGate(tester, api);

    await tester.tap(find.text('立即补缴 200 积分'));
    await tester.pumpAndSettle();

    expect(find.text('需补缴 200 积分'), findsNothing);
    expect(api.payCalls, 1);
    expect(result(), isTrue);
    // 补缴成功有轻提示
    expect(find.text('补缴成功，200 档团队已解锁'), findsOneWidget);
  });

  testWidgets('补缴失败：弹窗留在原地并给出错误', (tester) async {
    final api = _FakeTeamApi(
      status: _unpaid,
      payError: ApiException(50001, '服务繁忙，请稍后再试'),
    );
    final result = await pumpGate(tester, api);

    await tester.tap(find.text('立即补缴 200 积分'));
    await tester.pumpAndSettle();

    expect(find.text('需补缴 200 积分'), findsOneWidget);
    expect(find.text('服务繁忙，请稍后再试'), findsOneWidget);
    expect(result(), isNull);
    expect(api.payCalls, 1);
  });

  testWidgets('积分不够：给出差额，补缴按钮不可点', (tester) async {
    final api = _FakeTeamApi(status: _unpaidShort);
    final result = await pumpGate(tester, api);

    expect(find.textContaining('还差 150 积分'), findsOneWidget);
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '立即补缴 200 积分'),
    );
    expect(button.onPressed, isNull);

    await tester.tap(find.text('稍后再说'));
    await tester.pumpAndSettle();
    expect(result(), isFalse);
    expect(api.payCalls, 0);
  });

  testWidgets('已补缴 / 非欠费用户：直接放行不弹窗', (tester) async {
    for (final status in const [
      EntryFeeStatus(required: true, paid: true, fee: 200),
      EntryFeeStatus(required: false, fee: 200),
    ]) {
      final api = _FakeTeamApi(status: status);
      final result = await pumpGate(tester, api);
      expect(find.text('需补缴 200 积分'), findsNothing);
      expect(result(), isTrue);
    }
  });

  testWidgets('查不到补缴状态（断网 / 后端未升级）也放行', (tester) async {
    final api = _FakeTeamApi(statusError: ApiException(-1, '网络连接失败'));
    final result = await pumpGate(tester, api);

    expect(find.text('需补缴 200 积分'), findsNothing);
    expect(result(), isTrue);
  });
}
