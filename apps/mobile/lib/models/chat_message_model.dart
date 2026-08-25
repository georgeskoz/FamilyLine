class ChatMessageModel {
  const ChatMessageModel({
    required this.id,
    required this.conversationId,
    required this.senderUid,
    required this.recipientUid,
    required this.text,
    required this.createdAt,
    required this.read,
  });

  final String id;
  final String conversationId;
  final String senderUid;
  final String recipientUid;
  final String text;
  final int createdAt;
  final bool read;

  bool isMine(String uid) => senderUid == uid;

  factory ChatMessageModel.fromFirestore(
    Map<String, dynamic> data,
    String id, {
    String conversationId = '',
  }) {
    return ChatMessageModel(
      id: id,
      conversationId: conversationId,
      senderUid: data['senderUid'] as String? ?? '',
      recipientUid: data['recipientUid'] as String? ?? '',
      text: data['text'] as String? ?? '',
      createdAt: (data['createdAt'] as num?)?.toInt() ?? 0,
      read: data['read'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toFirestore() => {
        'senderUid': senderUid,
        'recipientUid': recipientUid,
        'text': text,
        'createdAt': createdAt,
        'read': read,
      };
}
