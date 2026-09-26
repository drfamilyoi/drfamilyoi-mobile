import '../../data/models/chat_messages_model.dart';

class FakeChatRepository {
  Future<List<ChatMessagesModel>> getMessages(String sessionId) async {
    // Fake network delay 1.5 giây
    await Future.delayed(const Duration(milliseconds: 1500)); 

    return [
      ChatMessagesModel(
        id: '1',
        sessionId: sessionId,
        senderId: 'patient_1',
        content: 'Chào bác sĩ, dạo này tôi hay bị chóng mặt và nhức đầu.',
        messageType: 'TEXT',
        isRead: true,
        createdAt: DateTime.now().subtract(const Duration(minutes: 10)),
      ),
      ChatMessagesModel(
        id: '2',
        sessionId: sessionId,
        senderId: 'doctor_1',
        content: 'Chào bạn, tình trạng này kéo dài bao lâu rồi?',
        messageType: 'TEXT',
        isRead: true,
        createdAt: DateTime.now().subtract(const Duration(minutes: 8)),
      ),
      ChatMessagesModel(
        id: '3',
        sessionId: sessionId,
        senderId: 'patient_1',
        content: 'Khoảng 3 ngày nay, đặc biệt là khi đứng lên ngồi xuống.',
        messageType: 'TEXT',
        isRead: false,
        createdAt: DateTime.now().subtract(const Duration(minutes: 1)),
      ),
    ];
  }
}
