import 'dart:async';
import '../models/chat_models.dart';
import '../models/local_account.dart';
import 'account_repository.dart';

abstract class ChatService {
  Stream<List<ChatRoom>> get chatRoomsStream;
  List<ChatRoom> get chatRooms;
  LocalAccount? get currentUser;
  AccountRepository? get accountRepository;

  void setCurrentUser(LocalAccount? user);
  void setAccountRepository(AccountRepository repo);
  void clearData();
  
  Future<String> getOrCreate1on1Chat(String otherUserId);
  Future<String> createGroupChat(String name, List<String> participantIds, {String? communityId});
  Future<void> addUserToRoom(String roomId, String userId);
  
  Future<void> sendMessage(String roomId, String content, {
    String type = 'text',
    String? filePath,
  });

  Future<void> deleteMessage(String roomId, String messageId);
  Future<void> deleteMessageForMe(String roomId, String messageId);
  Future<void> deleteMessageForEveryone(String roomId, String messageId);
  
  Future<void> deleteChat(String roomId);
  Future<void> restoreChat(String roomId);
  
  void markAsRead(String roomId);
  void setActiveRoom(String? roomId);
  
  Stream<List<ChatMessage>> getMessagesStream(String roomId);
  
  Future<void> refreshChatRooms();
  
  // Typing indicators
  void setTypingStatus(String roomId, bool isTyping);
  Stream<Set<String>> getTypingUsersStream(String roomId);

  // Messenger-style Settings
  Future<void> muteChat(String roomId, bool muted);
  Future<void> archiveChat(String roomId, bool archived);
  Future<void> pinChat(String roomId, bool pinned);
  Future<void> blockUser(String userId);
  Future<void> unblockUser(String userId);
  Future<List<ChatParticipant>> getBlockedUsers();
  Future<void> setNickname(String roomId, String userId, String? nickname);
  Future<void> updateChatTheme(String roomId, String colorHex);
  Future<void> updateChatEmoji(String roomId, String emoji);
  
  // Shared Media
  Future<List<ChatMessage>> getSharedMedia(String roomId);
  
  // Singleton for simplicity
  static ChatService _instance = LocalChatService();
  factory ChatService() => _instance;

  static void setCurrentService(ChatService service) {
    _instance = service;
  }
}

class LocalChatService implements ChatService {
  LocalAccount? _currentUser;
  AccountRepository? _accountRepository;

  @override
  LocalAccount? get currentUser => _currentUser;

  @override
  AccountRepository? get accountRepository => _accountRepository;

  @override
  void setAccountRepository(AccountRepository repo) {
    _accountRepository = repo;
  }

  final _chatRoomsController = StreamController<List<ChatRoom>>.broadcast();
  
  @override
  Stream<List<ChatRoom>> get chatRoomsStream => _chatRoomsController.stream;

  final Map<String, ChatRoom> _rooms = {};
  final Map<String, List<ChatMessage>> _messages = {};

  @override
  List<ChatRoom> get chatRooms => _rooms.values.toList()
    ..sort((a, b) => b.lastMessageAt.compareTo(a.lastMessageAt));

  @override
  void setCurrentUser(LocalAccount? user) {
    if (_currentUser?.id != user?.id) {
      _currentUser = user;
      _rooms.clear();
      _messages.clear();
      _notify();
    }
  }

  @override
  Future<String> getOrCreate1on1Chat(String otherUserId) async {
    // Check if room exists
    for (var room in _rooms.values) {
      if (!room.isGroup && room.otherParticipant.id == otherUserId) {
        return room.id;
      }
    }

    // Mock create
    final id = 'room_${DateTime.now().millisecondsSinceEpoch}';
    final room = ChatRoom(
      id: id,
      isGroup: false,
      lastMessageAt: DateTime.now(),
      otherParticipant: ChatParticipant(id: otherUserId, username: 'User_$otherUserId'),
    );
    _rooms[id] = room;
    _messages[id] = [];
    _notify();
    return id;
  }

  @override
  Future<String> createGroupChat(String name, List<String> participantIds, {String? communityId}) async {
    final id = 'group_${DateTime.now().millisecondsSinceEpoch}';
    final room = ChatRoom(
      id: id,
      name: name,
      isGroup: true,
      lastMessageAt: DateTime.now(),
      otherParticipant: ChatParticipant(id: 'group', username: name),
      communityId: communityId,
    );
    _rooms[id] = room;
    _messages[id] = [];
    _notify();
    return id;
  }

  @override
  Future<void> addUserToRoom(String roomId, String userId) async {
    // No-op for local mock
  }

  @override
  void clearData() {
    _currentUser = null;
    _rooms.clear();
    _messages.clear();
    _notify();
  }

  @override
  Future<void> sendMessage(String roomId, String content, {String type = 'text', String? filePath}) async {
    final msg = ChatMessage(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      roomId: roomId,
      senderId: _currentUser?.id ?? 'me',
      content: content,
      messageType: type,
      isRead: false,
      createdAt: DateTime.now(),
    );

    _messages[roomId] = [msg, ...(_messages[roomId] ?? [])];
    
    final room = _rooms[roomId];
    if (room != null) {
      _rooms[roomId] = ChatRoom(
        id: room.id,
        name: room.name,
        isGroup: room.isGroup,
        lastMessageAt: msg.createdAt,
        otherParticipant: room.otherParticipant,
        lastMessage: msg,
      );
    }
    
    _notify();
  }

  @override
  Future<void> deleteMessage(String roomId, String messageId) async {
    _messages[roomId]?.removeWhere((m) => m.id == messageId);
    _notify();
  }

  @override
  Future<void> deleteMessageForMe(String roomId, String messageId) async {
    _messages[roomId]?.removeWhere((m) => m.id == messageId);
    _notify();
  }

  @override
  Future<void> deleteMessageForEveryone(String roomId, String messageId) async {
    _messages[roomId]?.removeWhere((m) => m.id == messageId);
    _notify();
  }

  @override
  void markAsRead(String roomId) {
    // Local mock doesn't track unread precisely per message yet
    _notify();
  }

  @override
  void setActiveRoom(String? roomId) {
    // No-op for local
  }

  @override
  void setTypingStatus(String roomId, bool isTyping) {
    // No-op for local
  }

  @override
  Stream<Set<String>> getTypingUsersStream(String roomId) {
    return Stream.value({});
  }

  @override
  Future<void> muteChat(String roomId, bool muted) async {}

  @override
  Future<void> archiveChat(String roomId, bool archived) async {}

  @override
  Future<void> pinChat(String roomId, bool pinned) async {}

  @override
  Future<void> setNickname(String roomId, String userId, String? nickname) async {}

  @override
  Future<void> updateChatTheme(String roomId, String colorHex) async {
    final room = _rooms[roomId];
    if (room != null) {
      _rooms[roomId] = room.copyWith(themeColor: colorHex);
      _notify();
    }
  }

  @override
  Future<void> updateChatEmoji(String roomId, String emoji) async {
    final room = _rooms[roomId];
    if (room != null) {
      _rooms[roomId] = room.copyWith(defaultEmoji: emoji);
      _notify();
    }
  }

  @override
  Future<void> blockUser(String userId) async {}

  @override
  Future<void> unblockUser(String userId) async {}

  @override
  Future<List<ChatParticipant>> getBlockedUsers() async {
    return [];
  }

  @override
  Future<List<ChatMessage>> getSharedMedia(String roomId) async {
    return (_messages[roomId] ?? [])
        .where((m) => m.messageType == 'image' || m.messageType == 'video')
        .toList();
  }

  @override
  Future<void> deleteChat(String roomId) async {
    _rooms.remove(roomId);
    _messages.remove(roomId);
    _notify();
  }

  @override
  Future<void> restoreChat(String roomId) async {
    // Local mock doesn't have a way to fetch back a deleted room easily
    // but we can just notify.
    _notify();
  }

  void _notify() {
    if (!_chatRoomsController.isClosed) {
      _chatRoomsController.add(chatRooms);
    }
  }

  @override
  Stream<List<ChatMessage>> getMessagesStream(String roomId) {
    // In a real app, this would be a separate stream or handled by the room
    return Stream.value(_messages[roomId] ?? []);
  }

  @override
  Future<void> refreshChatRooms() async {
    _notify();
  }
}
