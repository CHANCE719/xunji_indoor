import 'package:flutter/material.dart';

import 'services/api_service.dart';
import 'xunji_visual_system.dart';

class AiAssistantPage extends StatefulWidget {
  const AiAssistantPage({super.key});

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
  final List<_AiMessage> _messages = [];
  bool _sending = false;
  String? _error;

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
    _scrollToBottom();
    try {
      final reply = await ApiService.chatAssistant(
        _messages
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
    return XunJiScaffold(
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
          content: '你好，我是寻迹 AI 助手。可以问我室内建图、路网和导航使用的问题。',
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
          color: isUser ? XunJiColors.blue : Colors.white.withOpacity(.88),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(isUser ? 18 : 4),
            bottomRight: Radius.circular(isUser ? 4 : 18),
          ),
          border: isUser ? null : Border.all(color: Colors.white, width: 1.2),
          boxShadow: [
            BoxShadow(
              color: XunJiColors.blue.withOpacity(.08),
              blurRadius: 12,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Text(
          content,
          style: TextStyle(
            color: isUser ? Colors.white : XunJiColors.text,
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
        color: XunJiColors.coral.withOpacity(.12),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        _error!,
        style: const TextStyle(color: XunJiColors.coral, fontSize: 12),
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
              style: const TextStyle(color: XunJiColors.ink, fontSize: 14),
              decoration: const InputDecoration(
                hintText: '输入问题…',
                hintStyle: TextStyle(color: XunJiColors.subText),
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
            color: XunJiColors.blue,
          ),
        ],
      ),
    );
  }
}
