import 'package:flutter/material.dart';

class SecureChatMessage {
  const SecureChatMessage({required this.text, required this.isMine});

  final String text;
  final bool isMine;
}

class SecureChat extends StatefulWidget {
  const SecureChat({required this.messages, required this.onSend, super.key});

  final List<SecureChatMessage> messages;
  final Future<void> Function(String text) onSend;

  @override
  State<SecureChat> createState() => _SecureChatState();
}

class _SecureChatState extends State<SecureChat> {
  final TextEditingController _controller = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await widget.onSend(text);
      if (mounted) _controller.clear();
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: const Color(0xFFE2E8E3)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionLabel('SECURE CHAT'),
        const SizedBox(height: 12),
        SizedBox(
          height: 190,
          child: widget.messages.isEmpty
              ? const Center(
                  child: Text(
                    'Messages are encrypted for this session.',
                    style: TextStyle(color: Color(0xFF77817D), fontSize: 12),
                    textAlign: TextAlign.center,
                  ),
                )
              : ListView.builder(
                  reverse: true,
                  itemCount: widget.messages.length,
                  itemBuilder: (context, index) {
                    final message =
                        widget.messages[widget.messages.length - index - 1];
                    return Align(
                      alignment: message.isMine
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        constraints: const BoxConstraints(maxWidth: 250),
                        decoration: BoxDecoration(
                          color: message.isMine
                              ? const Color(0xFF173B33)
                              : const Color(0xFFE9EFEB),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          message.text,
                          style: TextStyle(
                            color: message.isMine
                                ? Colors.white
                                : const Color(0xFF263732),
                            fontSize: 13,
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _controller,
                enabled: !_sending,
                onSubmitted: (_) => _send(),
                textInputAction: TextInputAction.send,
                decoration: InputDecoration(
                  hintText: 'Write a message',
                  filled: true,
                  fillColor: const Color(0xFFF3F5F1),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(15),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              onPressed: _sending ? null : _send,
              style: IconButton.styleFrom(
                backgroundColor: const Color(0xFF173B33),
                foregroundColor: Colors.white,
              ),
              tooltip: 'Send encrypted message',
              icon: _sending
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.send_rounded, size: 18),
            ),
          ],
        ),
      ],
    ),
  );
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Text(
    label,
    style: const TextStyle(
      color: Color(0xFF75807C),
      fontSize: 10,
      fontWeight: FontWeight.w700,
      letterSpacing: 1.1,
    ),
  );
}
