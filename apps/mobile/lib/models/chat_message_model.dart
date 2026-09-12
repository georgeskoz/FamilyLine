enum ChatMessageType { text, voice, photo, video }

class ChatReplyTo {
  const ChatReplyTo({
    required this.messageId,
    required this.senderName,
    required this.preview,
  });

  final String messageId;
  final String senderName;
  final String preview;

  factory ChatReplyTo.fromMap(Map<String, dynamic>? data) {
    if (data == null) {
      return const ChatReplyTo(messageId: '', senderName: '', preview: '');
    }
    return ChatReplyTo(
      messageId: data['messageId'] as String? ?? '',
      senderName: data['senderName'] as String? ?? '',
      preview: data['preview'] as String? ?? '',
    );
  }

  Map<String, dynamic> toMap() => {
        'messageId': messageId,
        'senderName': senderName,
        'preview': preview,
      };

  bool get isValid => messageId.isNotEmpty;
}

class ChatMessageModel {
  const ChatMessageModel({
    required this.id,
    required this.conversationId,
    required this.senderUid,
    required this.recipientUid,
    required this.type,
    required this.text,
    required this.createdAt,
    required this.read,
    this.url = '',
    this.thumbnailUrl = '',
    this.duration = 0,
    this.replyTo,
    this.reactions = const {},
    this.readBy = const [],
  });

  final String id;
  final String conversationId;
  final String senderUid;
  final String recipientUid;
  final ChatMessageType type;
  final String text;
  final String url;
  final String thumbnailUrl;
  final int duration;
  final ChatReplyTo? replyTo;
  final Map<String, List<String>> reactions;
  final List<String> readBy;
  final int createdAt;
  final bool read;

  bool isMine(String uid) => senderUid == uid;

  bool hasReaction(String emoji, String uid) =>
      (reactions[emoji] ?? const []).contains(uid);

  int reactionCount(String emoji) => (reactions[emoji] ?? const []).length;

  String get previewText {
    switch (type) {
      case ChatMessageType.voice:
        return '🎤 Voice message';
      case ChatMessageType.photo:
        return '📷 Photo';
      case ChatMessageType.video:
        return '🎬 Video';
      case ChatMessageType.text:
        return text.trim().isEmpty ? 'Message' : text.trim();
    }
  }

  factory ChatMessageModel.fromFirestore(
    Map<String, dynamic> data,
    String id, {
    String conversationId = '',
  }) {
    final rawReactions = data['reactions'];
    final reactions = <String, List<String>>{};
    if (rawReactions is Map) {
      rawReactions.forEach((key, value) {
        if (value is List) {
          reactions[key.toString()] =
              value.map((e) => e.toString()).toList();
        }
      });
    }

    final replyRaw = data['replyTo'];
    ChatReplyTo? reply;
    if (replyRaw is Map) {
      reply = ChatReplyTo.fromMap(Map<String, dynamic>.from(replyRaw));
      if (!reply.isValid) reply = null;
    }

    return ChatMessageModel(
      id: id,
      conversationId: conversationId,
      senderUid: data['senderUid'] as String? ?? '',
      recipientUid: data['recipientUid'] as String? ?? '',
      type: parseChatMessageType(data['type'] as String?),
      text: data['text'] as String? ?? '',
      url: data['url'] as String? ?? '',
      thumbnailUrl: data['thumbnailUrl'] as String? ?? '',
      duration: (data['duration'] as num?)?.toInt() ?? 0,
      replyTo: reply,
      reactions: reactions,
      readBy: List<String>.from(data['readBy'] as List? ?? const []),
      createdAt: (data['createdAt'] as num?)?.toInt() ?? 0,
      read: data['read'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toFirestore() => {
        'senderUid': senderUid,
        'recipientUid': recipientUid,
        'type': chatMessageTypeToString(type),
        'text': text,
        if (url.isNotEmpty) 'url': url,
        if (thumbnailUrl.isNotEmpty) 'thumbnailUrl': thumbnailUrl,
        if (duration > 0) 'duration': duration,
        if (replyTo != null && replyTo!.isValid) 'replyTo': replyTo!.toMap(),
        'reactions': reactions,
        'readBy': readBy,
        'createdAt': createdAt,
        'read': read,
      };
}

ChatMessageType parseChatMessageType(String? value) {
  switch (value) {
    case 'voice':
      return ChatMessageType.voice;
    case 'photo':
      return ChatMessageType.photo;
    case 'video':
      return ChatMessageType.video;
    default:
      return ChatMessageType.text;
  }
}

String chatMessageTypeToString(ChatMessageType type) {
  switch (type) {
    case ChatMessageType.text:
      return 'text';
    case ChatMessageType.voice:
      return 'voice';
    case ChatMessageType.photo:
      return 'photo';
    case ChatMessageType.video:
      return 'video';
  }
}

const chatReactionEmojis = ['❤️', '😂', '😮', '😢', '🙏', '👍'];
