import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/auth_provider.dart';
import '../core/robot_chat_api.dart';
import '../core/theme.dart';

/// 智能客服整页会话：从「我的」宫格进入，替代首页的悬浮弹窗。
///
/// 消息区始终定位到最新一条：用户发出的提问上屏后滚到底部，机器人回复
/// 到达后再跟到最新回复，不需要手动往上拖。
class RobotChatPage extends StatefulWidget {
  const RobotChatPage({super.key, this.sessionId, this.api});

  /// 会话 id：登录用户为 `app-<账号 id>`，未登录回落 `app-guest`；
  /// 测试可直接注入固定值。
  final String? sessionId;

  /// 测试注入的打桩客户端，生产环境自建直连线上客服
  final RobotChatApi? api;

  @override
  State<RobotChatPage> createState() => _RobotChatPageState();
}

class _Msg {
  const _Msg(this.fromUser, this.text);

  final bool fromUser;
  final String text;
}

class _RobotChatPageState extends State<RobotChatPage> {
  late final RobotChatApi _api = widget.api ?? RobotChatApi();
  late String _sessionId;

  final List<_Msg> _messages = [
    const _Msg(false, '你好！我是超级展业智能助手，有问题直接问我。'),
  ];
  final TextEditingController _ctrl = TextEditingController();
  final ScrollController _scroll = ScrollController();
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _sessionId = widget.sessionId ?? _sessionFromAuth();
  }

  /// 登录用户按账号隔离会话上下文（服务端按 sessionId 保留多轮记忆）
  String _sessionFromAuth() {
    try {
      final userId = context.read<AuthProvider>().user?.id;
      return 'app-${userId ?? 'guest'}';
    } catch (_) {
      // 测试 / 未挂载 Provider 时兜底，不影响对话
      return 'app-guest';
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// 滚到最新一条：等新气泡完成布局后再滚，否则 maxScrollExtent 还是旧值
  void _scrollToLatest() {
    if (!_scroll.hasClients) return;
    _scroll.animateTo(
      _scroll.position.maxScrollExtent,
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOut,
    );
  }

  void _appendMessage(_Msg msg) {
    setState(() => _messages.add(msg));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scrollToLatest();
    });
  }

  Future<void> _send() async {
    final text = _ctrl.text.trim();
    if (text.isEmpty || _sending) return;
    _ctrl.clear();
    setState(() => _sending = true);
    _appendMessage(_Msg(true, text));
    try {
      final res = await _api.chat(sessionId: _sessionId, message: text);
      if (!mounted) return;
      _appendMessage(_Msg(false, res.answer));
    } on RobotChatException catch (e) {
      // 连不上 / 服务报错也作为一条机器人气泡展示，不打断对话
      if (!mounted) return;
      _appendMessage(_Msg(false, e.message));
    } finally {
      if (mounted) {
        // 等待指示器占位移除后高度会变，再拉一次保证停在最新回复
        setState(() => _sending = false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _scrollToLatest();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Image.asset('assets/icons/robot.png', width: 26, height: 26),
            const SizedBox(width: 8),
            const Text('智能助手'),
          ],
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView.builder(
              key: const ValueKey('robot-messages'),
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              itemCount: _messages.length,
              itemBuilder: (_, i) => _bubble(_messages[i]),
            ),
          ),
          if (_sending)
            const Padding(
              padding: EdgeInsets.only(bottom: 6),
              child: SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _ctrl,
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: const InputDecoration(
                        isDense: true,
                        hintText: '想问点什么…',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.all(Radius.circular(12)),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: _sending ? null : _send,
                    icon: const Icon(Icons.send, size: 18),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bubble(_Msg m) {
    return Align(
      alignment: m.fromUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        constraints: const BoxConstraints(maxWidth: 320),
        decoration: BoxDecoration(
          color: m.fromUser ? kqwPrimary : Colors.grey.shade100,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          m.text,
          style: TextStyle(
            fontSize: 14,
            height: 1.5,
            color: m.fromUser ? Colors.white : Colors.black87,
          ),
        ),
      ),
    );
  }
}
