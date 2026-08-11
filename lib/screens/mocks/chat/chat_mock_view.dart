import 'package:flutter/material.dart';
import '../../../data/mocks/fake_chat_repository.dart';
import '../../../data/models/chat_messages_model.dart';
import 'widgets/chat_bubble.dart';
import 'widgets/chat_input.dart';

class ChatMockView extends StatefulWidget {
  const ChatMockView({super.key});

  @override
  State<ChatMockView> createState() => _ChatMockViewState();
}

class _ChatMockViewState extends State<ChatMockView> {
  final FakeChatRepository _chatRepo = FakeChatRepository();
  List<ChatMessagesModel> _messages = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadMessages();
  }

  Future<void> _loadMessages() async {
    setState(() => _isLoading = true);
    
    final msgs = await _chatRepo.getMessages('session_mock_1');
    
    setState(() {
      _messages = msgs;
      _isLoading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mock Chat UI'),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: _messages.length,
                    itemBuilder: (context, index) {
                      final msg = _messages[index];
                      final isMe = msg.senderId == 'patient_1';

                      return ChatBubble(
                        message: msg,
                        isMe: isMe,
                      );
                    },
                  ),
                ),
                const ChatInput(),
              ],
            ),
    );
  }
}
