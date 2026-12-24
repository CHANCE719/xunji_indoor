import 'package:flutter/material.dart';

import 'services/api_service.dart';
import 'services/assistant_chat_store.dart';
import 'miji_visual_system.dart';

class AiAssistantPage extends StatefulWidget {
  /// 从首页输入框带入的首句提问，进入后自动发送。
  final String? initialMessage;

  const AiAssistantPage({super.key, this.initialMessage});

  @override
  State<AiAssistantPage> createState() => _AiAssistantPageState();
}

class _AiMessage {
  final String role;
  final String content;

  const _AiMessage(this.role, this.content);
}

class _AiAssistantPageState extends State<AiAssistantPage> {
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final AssistantChatStore _store = AssistantChatStore();
  final List<_AiMessage> _messages = [];
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  /// 先恢复当前账号的历史对话，再处理从首页带入的首句提问。
  Future<void> _restore() async {
    final saved = await _store.load();
    if (!mounted) return;
    if (saved.isNotEmpty) {
      setState(() {
        _messages.addAll(
          saved.map(
            (item) => _AiMessage(
              (item['role'] ?? 'user').toString(),
              (item['content'] ?? '').toString(),
            ),
          ),
        );
      });
      _scrollToBottom();
    }
    final initial = widget.initialMessage?.trim();
    if (initial != null && initial.isNotEmpty) {
      _input.text = initial;
      await _send();
    }
  }

  /// 每次对话变化后落盘，按账号隔离，最多保留最近 200 条。
  void _persist() {
    _store.save(
      _messages
          .map((message) => {
                'role': message.role,
                'content': message.content,
              })
          .toList(),
    );
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    _input.clear();
    setState(() {
      _messages.add(_AiMessage('user', text));
      _sending = true;
      _error = null;
    });
    _persist();
    _scrollToBottom();
    try {
      // 只把最近 20 条发给模型，避免历史越长越慢、越贵。
      final recent = _messages.length > 20
          ? _messages.sublist(_messages.length - 20)
          : _messages;
      final reply = await ApiService.chatAssistant(
        recent
            .map((message) => {
                  'role': message.role,
                  'content': message.content,
                })
            .toList(),
      );
      if (!mounted) return;
      setState(() {
        _messages.add(_AiMessage('assistant', reply));
        _sending = false;
      });
      _persist();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _sending = false;
      });
    }
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return MijiScaffold(
      title: 'AI 助手',
      subtitle: '室内建图与导航问题咨询',
      child: Column(
        children: [
          Expanded(child: _buildMessages()),
          if (_error != null) _buildError(),
          const SizedBox(height: 10),
          _buildInput(),
        ],
      ),
    );
  }

  Widget _buildMessages() {
    return ListView(
      controller: _scroll,
      padding: const EdgeInsets.only(bottom: 8),
      children: [
        _bubble(
          role: 'assistant',
          content: '你好，我是觅迹 AI 助手。可以问我怎么录制建图、跨楼层导航、3D 总览、离线使用和分享地图等具体操作。',
        ),
        ..._messages.map(
          (message) => _bubble(role: message.role, content: message.content),
        ),
        if (_sending)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2.4)),
          ),
      ],
    );
  }

  Widget _bubble({required String role, required String content}) {
    final isUser = role == 'user';
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * .78,
        ),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: isUser ? MijiColors.blue : Colors.white.withOpacity(.88),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(isUser ? 18 : 4),
            bottomRight: Radius.circular(isUser ? 4 : 18),
          ),
          border: isUser ? null : Border.all(color: Colors.white, width: 1.2),
          boxShadow: [
            BoxShadow(
              color: MijiColors.blue.withOpacity(.08),
              blurRadius: 12,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Text(
          content,
          style: TextStyle(
            color: isUser ? Colors.white : MijiColors.text,
            fontSize: 14,
            height: 1.45,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }

  Widget _buildError() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: MijiColors.coral.withOpacity(.12),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        _error!,
        style: const TextStyle(color: MijiColors.coral, fontSize: 12),
      ),
    );
  }

  Widget _buildInput() {
    return FrostCard(
      radius: 22,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: TextField(
              controller: _input,
              minLines: 1,
              maxLines: 4,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _send(),
              style: const TextStyle(color: MijiColors.ink, fontSize: 14),
              decoration: const InputDecoration(
                hintText: '输入问题…',
                hintStyle: TextStyle(color: MijiColors.subText),
                border: InputBorder.none,
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              ),
            ),
          ),
          const SizedBox(width: 6),
          IconButton(
            onPressed: _sending ? null : _send,
            icon: const Icon(Icons.send_rounded),
            color: MijiColors.blue,
          ),
        ],
      ),
    );
  }
}
