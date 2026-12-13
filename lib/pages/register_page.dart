import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../core/api/common_api.dart';
import '../core/api/user_api.dart';
import '../core/api_client.dart';
import '../core/auth_provider.dart';
import '../core/slider_captcha.dart';
import '../core/theme.dart';
import '../core/toast.dart';

/// 推广码输入统一大写：服务端生成的是大写字母数字，比较时也转大写，
/// 用户在手机上输入小写或带空格时不用自己纠正。
class _UpperCaseFormatter extends TextInputFormatter {
  const _UpperCaseFormatter();

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final upper = newValue.text.toUpperCase();
    if (upper == newValue.text) return newValue;
    final offset = newValue.selection.baseOffset.clamp(0, upper.length);
    return newValue.copyWith(
      text: upper,
      selection: TextSelection.collapsed(offset: offset),
    );
  }
}

/// 注册页：手机号 + 短信验证码 + 密码 + 推广码（必填），注册成功后自动登录（FR-1.x）
///
/// 验证码由服务端在 `/user/register` 内强制校验并消费（一次性），本页只负责发送与随注册提交。
/// 推广码是推荐关系绑定的唯一入口（`referrer_id` 创建后不可改），所以本页
/// **强制必填**：空值不提交；服务端仍会对不存在的码返回 400「推广码无效」。
class RegisterPage extends StatefulWidget {
  const RegisterPage({super.key, this.userApi});

  /// 测试注入点；生产走全局单例（见 [userApi]）
  final UserApi? userApi;

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final _phoneCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  final _inviteCtrl = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  bool _obscure = true;
  bool _verified = false; // 滑块是否已通过
  bool _submitting = false;
  bool _sendingCode = false;
  int _countdown = 0; // 验证码重发倒计时（秒）
  Timer? _timer;
  int _captchaNonce = 0; // 递增以重建滑块（刷新）

  /// 大陆手机号：11 位，1[3-9] 开头
  static final RegExp _phoneRe = RegExp(r'^1[3-9]\d{9}$');

  UserApi get _users => widget.userApi ?? userApi;

  @override
  void dispose() {
    _timer?.cancel();
    _phoneCtrl.dispose();
    _codeCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmCtrl.dispose();
    _inviteCtrl.dispose();
    super.dispose();
  }

  void _resetCaptcha() {
    setState(() {
      _verified = false;
      _captchaNonce++;
    });
  }

  String? _validatePhone(String? v) {
    final phone = v?.trim() ?? '';
    if (phone.isEmpty) return '请输入手机号';
    if (!_phoneRe.hasMatch(phone)) return '手机号格式不正确';
    return null;
  }

  /// 与后端 DTO 同口径：6 位数字验证码
  String? _validateCode(String? v) {
    final code = v?.trim() ?? '';
    if (code.isEmpty) return '请输入短信验证码';
    if (!RegExp(r'^\d{6}$').hasMatch(code)) return '请输入 6 位数字验证码';
    return null;
  }

  /// 发送验证码：先本地校验手机号；429（冷却/当日上限，业务码 12900）照常走倒计时避免连点
  Future<void> _sendCode() async {
    final phone = _phoneCtrl.text.trim();
    final err = _validatePhone(phone);
    if (err != null) {
      showToast(context, err);
      return;
    }
    setState(() => _sendingCode = true);
    try {
      await commonApi.sendSms(phone);
      if (!mounted) return;
      showToast(context, '验证码已发送');
      _startCountdown();
    } on ApiException catch (e) {
      if (!mounted) return;
      showToast(context, e.displayMessage);
      if (e.code == 12900) _startCountdown();
    } finally {
      if (mounted) setState(() => _sendingCode = false);
    }
  }

  void _startCountdown() {
    _timer?.cancel();
    setState(() => _countdown = 60);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      setState(() => _countdown--);
      if (_countdown <= 0) t.cancel();
    });
  }

  /// 与后端 DTO 同口径：8~64 位，须同时含字母和数字
  String? _validatePassword(String? v) {
    final p = v ?? '';
    if (p.isEmpty) return '请设置密码';
    if (p.length < 8 || p.length > 64) return '密码需 8~64 位';
    if (!RegExp(r'^(?=.*[A-Za-z])(?=.*\d)').hasMatch(p)) return '密码须同时包含字母和数字';
    return null;
  }

  String? _validateConfirm(String? v) {
    if ((v ?? '').isEmpty) return '请再次输入密码';
    if (v != _passwordCtrl.text) return '两次输入的密码不一致';
    return null;
  }

  /// 推广码必填：推荐关系终身绑定，漏填等于放弃这条线上关系
  String? _validateInvite(String? v) {
    final code = v?.trim() ?? '';
    if (code.isEmpty) return '请填写推广码';
    if (code.length > 16) return '推广码最多 16 位';
    return null;
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (!_verified) {
      showToast(context, '请先完成滑块验证');
      return;
    }
    final phone = _phoneCtrl.text.trim();
    final code = _codeCtrl.text.trim();
    final password = _passwordCtrl.text;
    final inviteCode = _inviteCtrl.text.trim().toUpperCase();

    setState(() => _submitting = true);
    try {
      await _users.register(phone, password, code: code, inviteCode: inviteCode);
    } on ApiException catch (e) {
      if (!mounted) return;
      showToast(context, e.displayMessage);
      // 推广码无效（20005）发生在验证码消费之前：码仍有效，保留让用户改码重试；
      // 其余失败清掉验证码（验证码错误可重填；建号失败则码已消费，需重新获取）
      if (e.code != 20005) _codeCtrl.clear();
      // 手机号已被注册 / 推广码无效都让用户重新过滑块，避免脚本反复试码
      _resetCaptcha();
      return;
    } finally {
      if (mounted) setState(() => _submitting = false);
    }

    // 注册接口只回账号资料、不签发 token：用同一组凭证静默登录，用户不用再输一遍
    if (!mounted) return;
    setState(() => _submitting = true);
    try {
      await context.read<AuthProvider>().loginPassword(phone, password);
      if (!mounted) return;
      showToast(context, '注册成功，已自动登录');
      context.go('/');
    } on ApiException catch (e) {
      // 账号已经建好了，登录失败不能让用户以为注册没成功
      if (!mounted) return;
      showToast(context, '注册成功，请登录：${e.displayMessage}');
      context.go('/login');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kqwPageBg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        foregroundColor: Colors.black87,
        title: const Text('注册', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.canPop() ? context.pop() : context.go('/login'),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('创建账号', style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                const Text('注册后即可装机、领任务、建团队',
                    style: TextStyle(fontSize: 13, color: kqwTextSecondary)),
                const SizedBox(height: 24),
                TextFormField(
                  controller: _phoneCtrl,
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.next,
                  maxLength: 11,
                  style: const TextStyle(fontSize: 15),
                  validator: _validatePhone,
                  decoration: const InputDecoration(
                    labelText: '手机号',
                    prefixIcon: Icon(Icons.phone_outlined),
                    counter: SizedBox.shrink(),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                // 验证码输入 + 发送按钮：与 apply_machine_page 同款 Row 布局
                // （suffixIcon 里塞 TextButton 会被 48px 约束挤到溢出，点击落不到按钮上）
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _codeCtrl,
                        keyboardType: TextInputType.number,
                        textInputAction: TextInputAction.next,
                        maxLength: 6,
                        style: const TextStyle(fontSize: 15),
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        validator: _validateCode,
                        decoration: const InputDecoration(
                          labelText: '短信验证码',
                          prefixIcon: Icon(Icons.sms_outlined),
                          counter: SizedBox.shrink(),
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      height: 48,
                      child: OutlinedButton(
                        onPressed: (_countdown > 0 || _sendingCode) ? null : _sendCode,
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        child: Text(
                          _sendingCode ? '发送中' : (_countdown > 0 ? '${_countdown}s 后重发' : '获取验证码'),
                          style: const TextStyle(fontSize: 12),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _passwordCtrl,
                  obscureText: _obscure,
                  textInputAction: TextInputAction.next,
                  style: const TextStyle(fontSize: 15),
                  validator: _validatePassword,
                  decoration: InputDecoration(
                    labelText: '密码',
                    helperText: '8~64 位，须同时包含字母和数字',
                    prefixIcon: const Icon(Icons.lock_outline),
                    suffixIcon: IconButton(
                      icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                      onPressed: () => setState(() => _obscure = !_obscure),
                    ),
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _confirmCtrl,
                  obscureText: _obscure,
                  textInputAction: TextInputAction.next,
                  style: const TextStyle(fontSize: 15),
                  validator: _validateConfirm,
                  decoration: const InputDecoration(
                    labelText: '确认密码',
                    prefixIcon: Icon(Icons.lock_reset_outlined),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _inviteCtrl,
                  keyboardType: TextInputType.visiblePassword,
                  textCapitalization: TextCapitalization.characters,
                  textInputAction: TextInputAction.done,
                  maxLength: 16,
                  style: const TextStyle(fontSize: 15, letterSpacing: 1.2),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp('[a-zA-Z0-9]')),
                    const _UpperCaseFormatter(),
                  ],
                  validator: _validateInvite,
                  decoration: const InputDecoration(
                    labelText: '推广码（必填）',
                    helperText: '填写推荐人给你的推广码，注册后终身绑定推荐关系',
                    prefixIcon: Icon(Icons.card_giftcard_outlined),
                    counter: SizedBox.shrink(),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 20),
                _captchaSection(),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: FilledButton(
                    onPressed: (_submitting || !_verified) ? null : _submit,
                    child: _submitting
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('注册并登录'),
                  ),
                ),
                const SizedBox(height: 12),
                Center(
                  child: TextButton(
                    onPressed: () => context.canPop() ? context.pop() : context.go('/login'),
                    child: const Text('已有账号？去登录', style: TextStyle(fontSize: 13)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 滑块验证码区块 + 刷新按钮（注册是公开端点，同样需要拦脚本批量建号）
  Widget _captchaSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
                _verified ? '安全验证' : '安全验证（滑动完成拼图）',
                style: const TextStyle(fontSize: 13, color: kqwTextSecondary)),
            InkWell(
              onTap: _resetCaptcha,
              child: const Padding(
                padding: EdgeInsets.all(4),
                child: Icon(Icons.refresh, size: 18, color: kqwTextSecondary),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SliderCaptcha(
          key: ValueKey(_captchaNonce),
          onComplete: () => setState(() => _verified = true),
        ),
      ],
    );
  }
}
