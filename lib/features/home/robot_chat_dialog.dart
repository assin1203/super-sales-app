import 'package:flutter/material.dart';

import '../../core/robot_chat_api.dart';
import '../../core/theme.dart';

/// 机器人客服聊天对话框：直连本地 ai-customer-service 的 `/api/chat`。
///
/// [sessionId] 由调用方给（登录用户用账号 id，未登录用 guest），服务端按它
/// 保留多轮上下文；[api] 供测试注入打桩客户端。
Future<void> showRobotChatDialog(
  BuildContext context, {
  required String sessionId,
  RobotChatApi? api,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => RobotChatDialog(sessionId: sessionId, api: api),
  );
}

class _Msg {
  const _Msg(this.fromUser, this.text);

  final bool fromUser;
  final String text;
}

class RobotChatDialog extends StatefulWidget {
  const RobotChatDialog({super.key, required this.sessionId, this.api});

  final String sessionId;
  final RobotChatApi? api;

  @override
  State<RobotChatDialog> createState() => _RobotChatDialogState();
}

class _RobotChatDialogState extends State<RobotChatDialog> {
  late final RobotChatApi _api = widget.api ?? RobotChatApi();

  final List<_Msg> _messages = [
    const _Msg(false, '你好！我是超级展业智能助手，有问题直接问我。'),
  ];
  final TextEditingController _ctrl = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _ctrl.text.trim();
    if (text.isEmpty || _sending) return;
    _ctrl.clear();
    setState(() {
      _sending = true;
      _messages.add(_Msg(true, text));
    });
    try {
      final res = await _api.chat(sessionId: widget.sessionId, message: text);
      if (!mounted) return;
      setState(() => _messages.add(_Msg(false, res.answer)));
    } on RobotChatException catch (e) {
      // 连不上 / 服务报错也作为一条机器人气泡展示，不打断对话
      if (!mounted) return;
      setState(() => _messages.add(_Msg(false, e.message)));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480, maxHeight: 460),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 8, 10),
              child: Row(
                children: [
                  Image.asset('assets/icons/robot.png', width: 28, height: 28),
                  const SizedBox(width: 8),
                  const Text('智能助手',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  const Spacer(),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close,
                        size: 18, color: Colors.black45),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                itemCount: _messages.length,
                itemBuilder: (_, i) => _bubble(_messages[i]),
              ),
            ),
            if (_sending)
              const Padding(
                padding: EdgeInsets.only(bottom: 4),
                child: SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _ctrl,
                      minLines: 1,
                      maxLines: 3,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: const InputDecoration(
                        isDense: true,
                        hintText: '想问点什么…',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.all(Radius.circular(10)),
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
          ],
        ),
      ),
    );
  }

  Widget _bubble(_Msg m) {
    return Align(
      alignment: m.fromUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        constraints: const BoxConstraints(maxWidth: 300),
        decoration: BoxDecoration(
          color: m.fromUser ? kqwPrimary : Colors.grey.shade100,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          m.text,
          style: TextStyle(
            fontSize: 13,
            height: 1.5,
            color: m.fromUser ? Colors.white : Colors.black87,
          ),
        ),
      ),
    );
  }
}
