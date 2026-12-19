import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:ridewise/models/chat_models.dart';
import 'package:ridewise/models/local_account.dart';
import 'package:ridewise/services/chat_service.dart';
import 'package:ridewise/services/account_repository.dart';

class SupabaseChatService implements ChatService {
  final SupabaseClient client;
  LocalAccount? _currentUser;
  AccountRepository? _accountRepository;
  String? _activeRoomId;

  SupabaseChatService({
    required this.client,
    this._accountRepository,
  });

  @override
  LocalAccount? get currentUser => _currentUser;

  @override
  AccountRepository? get accountRepository => _accountRepository;

  @override
  void setAccountRepository(AccountRepository repo) {
    _accountRepository = repo;
  }

  final StreamController<List<ChatRoom>> _chatRoomsController =
      StreamController<List<ChatRoom>>.broadcast();

  @override
  Stream<List<ChatRoom>> get chatRoomsStream => _chatRoomsController.stream;

  RealtimeChannel? _roomsChannel;
  RealtimeChannel? _messagesChannel;
  RealtimeChannel? _participantsChannel;
  RealtimeChannel? _profilesChannel;
  Timer? _heartbeatTimer;
  final Map<String, ChatRoom> _rooms = {};
  final Map<String, List<ChatMessage>> _messagesCache = {};
  final Map<String, StreamController<List<ChatMessage>>>
      _messageStreamControllers = {};
  final Map<String, StreamController<Set<String>>> _typingStreamControllers = {};
  final Map<String, Set<String>> _typingUsers = {};
  bool _isFetchingRooms = false;
  bool _needsRefetch = false;

  @override
  Stream<List<ChatMessage>> getMessagesStream(String roomId) {
    if (!_messageStreamControllers.containsKey(roomId)) {
      _messageStreamControllers[roomId] =
          StreamController<List<ChatMessage>>.broadcast();
      _fetchInitialMessages(roomId);
    } else {
      final cached = _messagesCache[roomId];
      if (cached != null) {
        Timer.run(() {
          final controller = _messageStreamControllers[roomId];
          if (controller != null && !controller.isClosed) {
            controller.add(List<ChatMessage>.from(cached));
          }
        });
      }
    }
    return _messageStreamControllers[roomId]!.stream;
  }

  Future<void> _fetchInitialMessages(String roomId) async {
    _messagesCache[roomId] ??= [];
    
    try {
      final msgs = await fetchMessages(roomId);
      
      final List<ChatMessage> currentCache = _messagesCache[roomId]!;
      final existingIds = currentCache.map((m) => m.id).toSet();
      
      for (final m in msgs) {
        if (!existingIds.contains(m.id)) {
          currentCache.add(m);
        } else {
          // Update existing message (e.g. for unsent status)
          final idx = currentCache.indexWhere((element) => element.id == m.id);
          if (idx != -1) {
            currentCache[idx] = m;
          }
        }
      }
      
      currentCache.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      
      final controller = _messageStreamControllers[roomId];
      if (controller != null && !controller.isClosed) {
        controller.add(List<ChatMessage>.from(currentCache));
      }
    } catch (e) {
      debugPrint('Error fetching initial messages for room $roomId: $e');
    }
  }

  @override
  List<ChatRoom> get chatRooms => _rooms.values.toList()
    ..sort((a, b) => b.lastMessageAt.compareTo(a.lastMessageAt));

  @override
  void setCurrentUser(LocalAccount? user) {
    if (_currentUser?.id != user?.id) {
      _currentUser = user;
      _clearLocalData();

      if (user != null) {
        _fetchInitialRooms(user.id);
        _subscribeToData(user.id);
      }
    }
  }

  void _clearLocalData() {
    _rooms.clear();
    _messagesCache.clear();
    _roomsChannel?.unsubscribe();
    _messagesChannel?.unsubscribe();
    _participantsChannel?.unsubscribe();
    _profilesChannel?.unsubscribe();
    _heartbeatTimer?.cancel();
    
    for (final channel in _presenceChannels.values) {
      channel.unsubscribe();
    }
    _presenceChannels.clear();

    for (final controller in _messageStreamControllers.values) {
      controller.close();
    }
    _messageStreamControllers.clear();
    for (final controller in _typingStreamControllers.values) {
      controller.close();
    }
    _typingStreamControllers.clear();
    _typingUsers.clear();
    _notify();
  }

  @override
  void clearData() {
    setCurrentUser(null);
  }

  Future<void> _fetchInitialRooms(String userId) async {
    if (_isFetchingRooms) {
      _needsRefetch = true;
      return;
    }
    _isFetchingRooms = true;
    _needsRefetch = false;

    try {
      debugPrint('Fetching chat rooms for user: $userId');
      
      // AUTO-FIX: Check if there are orphaned records for this user's email
      await _attemptIdentityRepair(userId);

      // Step 1: Fetch participant records...
      final List<dynamic> participantData;
      try {
        // Log the actual UID being used
        debugPrint('DB QUERY: chat_participants for user_id: $userId');
        
        participantData = await client
            .from('chat_participants')
            .select('room_id, is_muted, is_archived, is_pinned, nickname')
            .eq('user_id', userId);
        
        debugPrint('RESULT: Found ${participantData.length} rooms for user $userId');
        if (participantData.isNotEmpty) {
          debugPrint('First room ID found: ${participantData.first['room_id']}');
        }
      } catch (e) {
        if (e is PostgrestException && e.code == '42P17') {
          debugPrint('CRITICAL: Infinite recursion detected in RLS policies. This happens when a SECURITY DEFINER function is inlined. Please run the PLPGSQL fix in Supabase.');
        }
        rethrow;
      }

      debugPrint('Found ${participantData.length} participant records for user $userId');
      
      if (participantData.isEmpty) {
        debugPrint('No chat participants found in DB for user $userId. Check if RLS allows selecting from chat_participants.');
        _rooms.clear();
        _notify();
        return;
      }

      final List<String> roomIds =
          participantData.map((item) => item['room_id'].toString()).toList();
      final Map<String, dynamic> userSettings = {
        for (var p in participantData) p['room_id'].toString(): p
      };
      debugPrint('User is in rooms: $roomIds');

      // Step 2: Fetch room details
      final roomsResponse = await client
          .from('chat_rooms')
          .select()
          .inFilter('id', roomIds);
      
      final List<dynamic> roomsData = roomsResponse;
      debugPrint('Fetched ${roomsData.length} room details from ${roomIds.length} IDs');
      final Map<String, dynamic> roomMap = {
        for (var r in roomsData) r['id'].toString(): r
      };

      // Step 2.5: Fetch Blocked Users to filter the list
      final List<String> blockedUserIds = [];
      try {
        final blockedResponse = await client
            .from('blocked_users')
            .select('blocked_id')
            .eq('blocker_id', userId);
        for (var b in blockedResponse) {
          blockedUserIds.add(b['blocked_id'].toString());
        }
      } catch (e) {
        debugPrint('Error fetching blocked users for filtering: $e');
      }

      // Step 3: Fetch other participants for metadata
      final othersResponse = await client
          .from('chat_participants')
          .select('room_id, user_id, nickname, profiles(*)')
          .inFilter('room_id', roomIds)
          .neq('user_id', userId);

      final List<dynamic> othersData = othersResponse;
      final Map<String, List<ChatParticipant>> roomParticipants = {};
      
      for (final item in othersData) {
        final rId = item['room_id'].toString();
        final profileData = item['profiles'];
        if (profileData != null) {
          final profileMap = profileData is List ? (profileData.isNotEmpty ? profileData.first : null) : profileData;
          if (profileMap != null) {
            final participant = ChatParticipant.fromJson(
                Map<String, dynamic>.from(profileMap as Map));
            // Add nickname if present
            final pWithNickname = participant.copyWith(nickname: item['nickname']);
            roomParticipants[rId] ??= [];
            roomParticipants[rId]!.add(pWithNickname);
          }
        }
      }

      // Step 4: Fetch unread counts
      // ... (rest of the code unchanged until construction)
      final Map<String, int> unreadCounts = {};
      try {
        final unreadResponse = await client
            .from('messages')
            .select('room_id')
            .eq('is_read', false)
            .neq('sender_id', userId)
            .inFilter('room_id', roomIds);
        
        for (final item in unreadResponse as List) {
          final rid = item['room_id'].toString();
          unreadCounts[rid] = (unreadCounts[rid] ?? 0) + 1;
        }
      } catch (e) {
        debugPrint('Error fetching unread counts: $e');
      }

      // Step 5: Fetch last messages
      final Map<String, ChatMessage?> lastMessages = {};
      final List<Future<void>> lastMsgFutures = roomIds.map((roomId) async {
        try {
          final res = await client
              .from('messages')
              .select()
              .eq('room_id', roomId)
              .order('created_at', ascending: false)
              .limit(1)
              .maybeSingle();
          if (res != null) {
            lastMessages[roomId] = ChatMessage.fromJson(res);
          }
        } catch (e) {
          debugPrint('Error fetching last message for room $roomId: $e');
        }
      }).toList();

      await Future.wait(lastMsgFutures);

      // Step 6: Construct objects
      final Set<String> currentRoomIds = {};
      for (final roomId in roomIds) {
        final roomData = roomMap[roomId];
        if (roomData == null) continue;

        currentRoomIds.add(roomId);
        final bool isGroup = roomData['is_group'] as bool? ?? false;
        
        // For 1-on-1, otherParticipant is the only other person.
        // For groups, we use the first other person as a representative or construct a "Group" participant.
        final List<ChatParticipant> others = roomParticipants[roomId] ?? [];
        ChatParticipant otherParticipant;
        
        if (isGroup) {
          String groupDisplayName = roomData['name'] as String? ?? '';
          if (groupDisplayName.isEmpty) {
            // Fallback: list of participant first names
            groupDisplayName = others.map((p) => p.firstName ?? p.username).join(', ');
            if (groupDisplayName.length > 30) {
              groupDisplayName = '${groupDisplayName.substring(0, 27)}...';
            }
          }
          if (groupDisplayName.isEmpty) groupDisplayName = 'Group Chat';
          
          otherParticipant = ChatParticipant(
            id: 'group_$roomId',
            username: 'group',
            firstName: groupDisplayName,
            avatarUrl: roomData['avatar_url'] as String?, // Use room's own avatar if it exists
          );
        } else {
          // If it's 1-on-1 and we don't have the other person yet, 
          // we might need to fetch them specifically if they were somehow missed.
          if (others.isEmpty) {
            try {
              // Try to find the other participant record even if it doesn't have a profile yet (unlikely)
              final fallbackRes = await client
                  .from('chat_participants')
                  .select('user_id')
                  .eq('room_id', roomId)
                  .neq('user_id', userId)
                  .maybeSingle();
              
              if (fallbackRes != null) {
                final otherUid = fallbackRes['user_id'].toString();
                otherParticipant = ChatParticipant(id: otherUid, username: 'User', firstName: 'Loading...');
              } else {
                otherParticipant = ChatParticipant(id: 'unknown', username: 'User', firstName: 'Unknown User');
              }
            } catch (e) {
              otherParticipant = ChatParticipant(id: 'unknown', username: 'User', firstName: 'Unknown User');
            }
          } else {
            otherParticipant = others.first;
          }
        }

        final settings = userSettings[roomId];
        
        // Filter out rooms with blocked users (if 1-on-1)
        if (!isGroup && blockedUserIds.contains(otherParticipant.id)) {
          continue; 
        }

        _rooms[roomId] = ChatRoom(
          id: roomId,
          name: roomData['name'] as String?,
          isGroup: isGroup,
          lastMessageAt: roomData['last_message_at'] != null
              ? DateTime.parse(roomData['last_message_at'].toString())
              : (lastMessages[roomId]?.createdAt ?? 
                 (roomData['created_at'] != null 
                    ? DateTime.parse(roomData['created_at'].toString()) 
                    : DateTime.now())),
          otherParticipant: otherParticipant,
          lastMessage: lastMessages[roomId],
          unreadCount: unreadCounts[roomId] ?? 0,
          communityId: roomData['community_id']?.toString(),
          isMuted: settings?['is_muted'] ?? false,
          isArchived: settings?['is_archived'] ?? false,
          isPinned: settings?['is_pinned'] ?? false,
          themeColor: roomData['theme_color'] as String?,
          defaultEmoji: roomData['default_emoji'] as String?,
        );
      }
      
      _rooms.removeWhere((id, _) => !currentRoomIds.contains(id));
      debugPrint('Successfully processed ${_rooms.length} chat rooms');
      _notify();
    } catch (e) {
      debugPrint('ERROR in _fetchInitialRooms: $e');
      if (e is PostgrestException) {
        debugPrint('DB Error Code: ${e.code} - Message: ${e.message}');
        if (e.code == '42P17') {
          debugPrint('RECURSION DETECTED: Ensure you ran the PLPGSQL SQL fix.');
        }
      }
      // If we got an error, ensure we notify so the UI stops showing loading
      _notify();
    } finally {
      _isFetchingRooms = false;
      if (_needsRefetch) {
        _needsRefetch = false;
        _fetchInitialRooms(userId);
      }
    }
  }

  void _subscribeToData(String userId) {
    _startPresenceHeartbeat();

    _roomsChannel = client
        .channel('public:chat_rooms')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'chat_rooms',
          callback: (payload) {
            _handleRoomChange(payload, userId);
          },
        )
        .subscribe();

    _participantsChannel = client
        .channel('public:chat_participants')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'chat_participants',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'user_id',
            value: userId,
          ),
          callback: (payload) {
            if (payload.eventType == PostgresChangeEvent.delete) {
              final roomId = (payload.oldRecord['room_id'] ?? payload.newRecord['room_id'])?.toString();
              if (roomId != null) {
                _rooms.remove(roomId);
                _notify();
              }
            } else {
              _fetchInitialRooms(userId);
            }
          },
        )
        .subscribe();

    _messagesChannel = client
        .channel('public:messages')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'messages',
          callback: (payload) async {
            if (payload.newRecord.isEmpty) return;
            try {
              final ChatMessage newMessage =
                  ChatMessage.fromJson(payload.newRecord);

              if (!_rooms.containsKey(newMessage.roomId)) {
                await _fetchInitialRooms(userId);
              }
              _handleNewIncomingMessage(newMessage);
            } catch (e) {
              debugPrint('Error handling realtime message: $e');
            }
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'messages',
          callback: (payload) {
            _handleMessageUpdate(payload.newRecord);
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.delete,
          schema: 'public',
          table: 'messages',
          callback: (payload) {
            final roomId = (payload.oldRecord['room_id'] ?? payload.newRecord['room_id'])?.toString();
            final messageId = (payload.oldRecord['id'] ?? payload.newRecord['id'])?.toString();
            if (roomId != null && messageId != null) {
              _handleMessageDelete(roomId, messageId);
            }
          },
        )
        .subscribe();

    _profilesChannel = client
        .channel('public:profiles')
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'profiles',
          callback: (payload) {
            _handleProfileChange(payload.newRecord);
          },
        )
        .subscribe();
  }

  void _startPresenceHeartbeat() {
    _heartbeatTimer?.cancel();
    _updatePresence();
    _heartbeatTimer = Timer.periodic(const Duration(minutes: 1), (timer) {
      _updatePresence();
    });
  }

  Future<void> _updatePresence() async {
    try {
      await client.rpc('update_user_presence');
    } catch (e) {
      debugPrint('Error updating presence: $e');
    }
  }

  void _handleProfileChange(Map<String, dynamic> data) {
    final String profileId = data['id'].toString();
    final DateTime? lastSeenAt = data['last_seen_at'] != null
        ? DateTime.parse(data['last_seen_at'].toString())
        : null;

    bool changed = false;
    for (final roomId in _rooms.keys) {
      final room = _rooms[roomId]!;
      if (room.otherParticipant.id == profileId) {
        if (room.otherParticipant.lastSeenAt != lastSeenAt) {
          _rooms[roomId] = room.copyWith(
            otherParticipant: room.otherParticipant.copyWith(lastSeenAt: lastSeenAt),
          );
          changed = true;
        }
      }
    }

    if (changed) {
      _notify();
    }
  }

  void _handleRoomChange(PostgresChangePayload payload, String userId) {
    final String roomId =
        (payload.newRecord['id'] ?? payload.oldRecord['id']).toString();

    if (payload.eventType == PostgresChangeEvent.insert) {
      _fetchInitialRooms(userId);
    } else if (payload.eventType == PostgresChangeEvent.update) {
      final room = _rooms[roomId];
      if (room != null) {
        _rooms[roomId] = room.copyWith(
          name: payload.newRecord['name'] as String?,
          isGroup: payload.newRecord['is_group'] as bool? ?? false,
          lastMessageAt: payload.newRecord['last_message_at'] != null
              ? DateTime.parse(payload.newRecord['last_message_at'].toString())
              : room.lastMessageAt,
          communityId: payload.newRecord['community_id']?.toString(),
          themeColor: payload.newRecord['theme_color'] as String?,
          defaultEmoji: payload.newRecord['default_emoji'] as String?,
        );
        _notify();
      }
    } else if (payload.eventType == PostgresChangeEvent.delete) {
      if (_rooms.containsKey(roomId)) {
        _rooms.remove(roomId);
        _notify();
      }
    }
  }

  void _handleMessageUpdate(Map<String, dynamic> data) {
    final ChatMessage updatedMsg = ChatMessage.fromJson(data);
    final String roomId = updatedMsg.roomId;
    bool changed = false;

    if (_messagesCache.containsKey(roomId)) {
      final List<ChatMessage> cachedMessages = _messagesCache[roomId]!;
      final index = cachedMessages.indexWhere((m) => m.id == updatedMsg.id);
      if (index != -1) {
        final oldMsg = cachedMessages[index];
        
        // Update if read status OR unsent status OR content changed
        if (oldMsg.isRead != updatedMsg.isRead || 
            oldMsg.isUnsent != updatedMsg.isUnsent ||
            oldMsg.content != updatedMsg.content) {
          cachedMessages[index] = updatedMsg;
          changed = true;

          if (!oldMsg.isRead &&
              updatedMsg.isRead &&
              updatedMsg.senderId != _currentUser?.id) {
            final room = _rooms[roomId];
            if (room != null && room.unreadCount > 0) {
              _rooms[roomId] = room.copyWith(unreadCount: room.unreadCount - 1);
            }
          }
          _messageStreamControllers[roomId]?.add(List<ChatMessage>.from(cachedMessages));
        }
      }
    }

    final room = _rooms[roomId];
    if (room != null && room.lastMessage?.id == updatedMsg.id) {
      if (room.lastMessage?.isRead != updatedMsg.isRead || 
          room.lastMessage?.isUnsent != updatedMsg.isUnsent ||
          room.lastMessage?.content != updatedMsg.content) {
        _rooms[roomId] = room.copyWith(lastMessage: updatedMsg);
        changed = true;
      }
    }

    if (changed) {
      _notify();
    }
  }

  void _handleNewIncomingMessage(ChatMessage msg) {
    final bool isCurrentlyInRoom = _activeRoomId == msg.roomId;
    final bool isFromMe = msg.senderId == _currentUser?.id;

    debugPrint('Realtime message received: ${msg.id} for room ${msg.roomId} (fromMe: $isFromMe)');

    if (isCurrentlyInRoom && !isFromMe) {
      markAsRead(msg.roomId);
    }

    final ChatMessage msgToStore = (isCurrentlyInRoom && !isFromMe)
        ? msg.copyWith(isRead: true)
        : msg;

    _messagesCache[msg.roomId] ??= [];
    final List<ChatMessage> cachedMessages = _messagesCache[msg.roomId]!;
    
    // Check if we already have this message by ID (e.g. from a successful insert response)
    final existingIndex = cachedMessages.indexWhere((m) => m.id == msg.id);
    if (existingIndex != -1) {
      debugPrint('Message ${msg.id} already exists in cache, updating metadata.');
      cachedMessages[existingIndex] = msgToStore;
    } else {
      // Remove the temp message that matches this content
      cachedMessages.removeWhere((m) =>
          m.id.startsWith('temp_') &&
          m.content.trim() == msg.content.trim() &&
          m.senderId == msg.senderId);

      cachedMessages.insert(0, msgToStore);
      debugPrint('Inserted new message ${msg.id} into cache.');
    }
    
    cachedMessages.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    
    final controller = _messageStreamControllers[msg.roomId];
    if (controller != null && !controller.isClosed) {
      controller.add(List<ChatMessage>.from(cachedMessages));
    }

    // Update the room's last message in the main list
    final ChatRoom? room = _rooms[msg.roomId];
    if (room != null) {
      final bool isNewMessageUnread = !isFromMe && !msg.isRead && !isCurrentlyInRoom;
      _rooms[msg.roomId] = room.copyWith(
        lastMessageAt: msg.createdAt,
        lastMessage: msgToStore,
        unreadCount: isNewMessageUnread ? room.unreadCount + 1 : room.unreadCount,
      );
      _notify();
    }
  }

  void _handleMessageDelete(String roomId, String messageId) async {
    if (_messagesCache.containsKey(roomId)) {
      _messagesCache[roomId]!.removeWhere((m) => m.id == messageId);
      _messageStreamControllers[roomId]
          ?.add(List<ChatMessage>.from(_messagesCache[roomId]!));
    }

    final room = _rooms[roomId];
    if (room?.lastMessage?.id == messageId) {
      try {
        final newLastMsg = await client
            .from('messages')
            .select()
            .eq('room_id', roomId)
            .order('created_at', ascending: false)
            .limit(1)
            .maybeSingle();
        
        if (newLastMsg != null) {
          _rooms[roomId] = room!.copyWith(lastMessage: ChatMessage.fromJson(newLastMsg));
        } else {
          _rooms[roomId] = room!.copyWith(lastMessage: null);
        }
        _notify();
      } catch (e) {
        debugPrint('Error refreshing last message after delete: $e');
      }
    }
  }

  @override
  Future<String> getOrCreate1on1Chat(String otherUserId) async {
    try {
      final response = await client.rpc('get_or_create_1on1_chat', params: {
        'other_user_id': otherUserId,
      });

      final String roomId = response.toString();
      if (!_rooms.containsKey(roomId)) {
        if (_currentUser != null) {
          _fetchInitialRooms(_currentUser!.id);
        }
      }
      return roomId;
    } catch (e) {
      debugPrint('Error in getOrCreate1on1Chat: $e');
      rethrow;
    }
  }

  @override
  Future<String> createGroupChat(String name, List<String> participantIds, {String? communityId}) async {
    try {
      final response = await client.rpc('create_group_chat', params: {
        'group_name': name,
        'participant_ids': participantIds,
        'p_community_id': communityId,
      });

      final String roomId = response.toString();
      if (!_rooms.containsKey(roomId)) {
        if (_currentUser != null) {
          _fetchInitialRooms(_currentUser!.id);
        }
      }
      return roomId;
    } catch (e) {
      debugPrint('Error in createGroupChat: $e');
      rethrow;
    }
  }

  @override
  Future<void> addUserToRoom(String roomId, String userId) async {
    try {
      await client.rpc('add_user_to_room', params: {
        'p_room_id': roomId,
        'p_user_id': userId,
      });
    } catch (e) {
      debugPrint('Error in addUserToRoom: $e');
      rethrow;
    }
  }

  @override
  Future<void> sendMessage(String roomId, String content,
      {String type = 'text', String? filePath}) async {
    final String? myId = _currentUser?.id;
    if (myId == null) return;

    String finalContent = content;
    
    if ((type == 'image' || type == 'video' || type == 'file') && filePath != null) {
      try {
        final file = File(filePath);
        final extension = filePath.split('.').last;
        final fileName = '${DateTime.now().millisecondsSinceEpoch}.$extension';
        final storagePath = '$myId/$roomId/$fileName';
        
        await client.storage.from('chat-attachments').upload(
          storagePath,
          file,
          fileOptions: const FileOptions(cacheControl: '3600', upsert: false),
        );
        
        finalContent = client.storage.from('chat-attachments').getPublicUrl(storagePath);
      } catch (e) {
        debugPrint('Error uploading chat attachment: $e');
        rethrow;
      }
    }

    final optimisticMsg = ChatMessage(
      id: 'temp_${DateTime.now().millisecondsSinceEpoch}',
      roomId: roomId,
      senderId: myId,
      content: finalContent,
      messageType: type,
      isRead: true,
      createdAt: DateTime.now(),
    );

    final room = _rooms[roomId];
    if (room != null) {
      _rooms[roomId] = room.copyWith(
        lastMessageAt: DateTime.now(),
        lastMessage: optimisticMsg,
      );
    }

    _messagesCache[roomId] ??= [];
    _messagesCache[roomId]!.insert(0, optimisticMsg);
    _messageStreamControllers[roomId]
        ?.add(List<ChatMessage>.from(_messagesCache[roomId]!));

    _notify();

    try {
      final Map<String, dynamic> msgData = {
        'room_id': roomId,
        'sender_id': myId,
        'content': finalContent,
        'message_type': type,
        'is_read': false,
        'is_unsent': false,
      };

      final response = await client.from('messages').insert(msgData).select().single();
      debugPrint('Message saved to database: ${response['id']}');
      
      // Update the optimistic message with the real ID from database
      final index = _messagesCache[roomId]?.indexWhere((m) => m.id == optimisticMsg.id) ?? -1;
      if (index != -1) {
        _messagesCache[roomId]![index] = ChatMessage.fromJson(response);
        _messageStreamControllers[roomId]?.add(List<ChatMessage>.from(_messagesCache[roomId]!));
      }
    } catch (e) {
      debugPrint('Error saving message to database: $e');
      if (e is PostgrestException) {
        debugPrint('Postgrest Error Details: ${e.message} - ${e.details} - ${e.hint}');
        if (e.code == '42501') {
          if (e.message.contains('message_deletions')) {
            debugPrint('CRITICAL: Missing GRANT on table message_deletions. Please run the SQL GRANT fix.');
          } else {
            debugPrint('RLS PERMISSION DENIED: Check if you are a participant in room $roomId');
          }
        }
      }
      // Remove optimistic message on failure
      _messagesCache[roomId]?.removeWhere((m) => m.id == optimisticMsg.id);
      _messageStreamControllers[roomId]?.add(List<ChatMessage>.from(_messagesCache[roomId]!));
      _notify();
      rethrow;
    }
  }

  @override
  Future<void> deleteMessage(String roomId, String messageId) async {
    await deleteMessageForEveryone(roomId, messageId);
  }

  @override
  Future<void> deleteMessageForMe(String roomId, String messageId) async {
    final myId = _currentUser?.id;
    if (myId == null) return;

    try {
      await client.from('message_deletions').insert({
        'message_id': messageId,
        'user_id': myId,
      });

      if (_messagesCache.containsKey(roomId)) {
        _messagesCache[roomId]!.removeWhere((m) => m.id == messageId);
        _messageStreamControllers[roomId]
            ?.add(List<ChatMessage>.from(_messagesCache[roomId]!));
      }

      final room = _rooms[roomId];
      if (room?.lastMessage?.id == messageId) {
        try {
          final newLastMsg = await client
              .from('messages')
              .select()
              .eq('room_id', roomId)
              .order('created_at', ascending: false)
              .limit(1)
              .maybeSingle();
          
          if (newLastMsg != null) {
            _rooms[roomId] = room!.copyWith(lastMessage: ChatMessage.fromJson(newLastMsg));
          } else {
            _rooms[roomId] = room!.copyWith(lastMessage: null);
          }
        } catch (e) {
          debugPrint('Error refreshing last message after delete for me: $e');
        }
      }

      _notify();
    } catch (e) {
      debugPrint('Error in deleteMessageForMe: $e');
      rethrow;
    }
  }

  @override
  Future<void> deleteMessageForEveryone(String roomId, String messageId) async {
    final myId = _currentUser?.id;
    if (myId == null) return;

    try {
      // Messenger Style Unsend: Update the message instead of deleting the row
      await client
          .from('messages')
          .update({
            'content': 'This message was unsent',
            'message_type': 'text',
            'is_unsent': true,
          })
          .eq('id', messageId)
          .eq('sender_id', myId);
      
      debugPrint('Message $messageId unsent successfully');
    } catch (e) {
      debugPrint('Error in deleteMessageForEveryone: $e');
      rethrow;
    }
  }

  @override
  Future<void> deleteChat(String roomId) async {
    final myId = _currentUser?.id;
    if (myId == null) return;

    try {
      // Hide the chat for this user using the new RPC
      await client.rpc('delete_chat_for_me', params: {
        'p_room_id': roomId,
      });

      _rooms.remove(roomId);
      _notify();
      debugPrint('Chat room $roomId hidden successfully for user $myId');
    } catch (e) {
      debugPrint('Error in deleteChat: $e');
      rethrow;
    }
  }

  @override
  Future<void> restoreChat(String roomId) async {
    final myId = _currentUser?.id;
    if (myId == null) return;

    try {
      await client.rpc('restore_chat_for_me', params: {
        'p_room_id': roomId,
      });
      
      // Trigger a refetch to show the restored chat
      await refreshChatRooms();
      debugPrint('Chat room $roomId restored successfully for user $myId');
    } catch (e) {
      debugPrint('Error in restoreChat: $e');
      rethrow;
    }
  }

  @override
  void markAsRead(String roomId) {
    final String? myId = _currentUser?.id;
    if (myId == null) return;

    final room = _rooms[roomId];
    if (room != null && room.unreadCount == 0) {
      final lastMsg = room.lastMessage;
      if (lastMsg == null || lastMsg.senderId == myId || lastMsg.isRead) {
        return;
      }
    }

    client
        .from('messages')
        .update({'is_read': true})
        .eq('room_id', roomId)
        .neq('sender_id', myId)
        .eq('is_read', false)
        .then((_) {
      final updatedRoom = _rooms[roomId];
      if (updatedRoom != null && updatedRoom.unreadCount > 0) {
        _rooms[roomId] = updatedRoom.copyWith(unreadCount: 0);
        _notify();
      }
    }).catchError((dynamic e) {
      debugPrint('Error marking as read: $e');
    });
  }

  @override
  void setActiveRoom(String? roomId) {
    _activeRoomId = roomId;
    if (roomId != null) {
      markAsRead(roomId);
      _subscribeToRoomPresence(roomId);
    }
  }

  final Map<String, RealtimeChannel> _presenceChannels = {};

  void _subscribeToRoomPresence(String roomId) {
    final String? myId = _currentUser?.id;
    if (myId == null) return;

    if (_presenceChannels.containsKey(roomId)) return;

    final channel = client.channel('room_presence:$roomId');
    _presenceChannels[roomId] = channel;
    
    channel.onPresenceSync((_) {
      final presenceState = channel.presenceState();
      final Set<String> typing = {};
      
      for (final state in presenceState) {
        for (final presence in state.presences) {
          final map = presence.payload;
          if (map['is_typing'] == true && map['user_id'] != myId) {
            typing.add(map['user_id'].toString());
          }
        }
      }

      _typingUsers[roomId] = typing;
      _typingStreamControllers[roomId]?.add(typing);
    }).subscribe();
  }

  @override
  void setTypingStatus(String roomId, bool isTyping) {
    final String? myId = _currentUser?.id;
    if (myId == null) return;

    client.channel('room_presence:$roomId').track({
      'user_id': myId,
      'is_typing': isTyping,
    });
  }

  @override
  Stream<Set<String>> getTypingUsersStream(String roomId) {
    if (!_typingStreamControllers.containsKey(roomId)) {
      _typingStreamControllers[roomId] = StreamController<Set<String>>.broadcast();
    }
    return _typingStreamControllers[roomId]!.stream;
  }

  @override
  Future<void> muteChat(String roomId, bool muted) async {
    final myId = _currentUser?.id;
    if (myId == null) return;

    try {
      await client
          .from('chat_participants')
          .update({'is_muted': muted})
          .eq('room_id', roomId)
          .eq('user_id', myId);

      final room = _rooms[roomId];
      if (room != null) {
        _rooms[roomId] = room.copyWith(isMuted: muted);
        _notify();
      }
    } catch (e) {
      debugPrint('Error muting chat: $e');
      rethrow;
    }
  }

  @override
  Future<void> archiveChat(String roomId, bool archived) async {
    final myId = _currentUser?.id;
    if (myId == null) return;

    try {
      await client
          .from('chat_participants')
          .update({'is_archived': archived})
          .eq('room_id', roomId)
          .eq('user_id', myId);

      final room = _rooms[roomId];
      if (room != null) {
        _rooms[roomId] = room.copyWith(isArchived: archived);
        _notify();
      }
    } catch (e) {
      debugPrint('Error archiving chat: $e');
      rethrow;
    }
  }

  @override
  Future<void> pinChat(String roomId, bool pinned) async {
    final myId = _currentUser?.id;
    if (myId == null) return;

    try {
      await client
          .from('chat_participants')
          .update({'is_pinned': pinned})
          .eq('room_id', roomId)
          .eq('user_id', myId);

      final room = _rooms[roomId];
      if (room != null) {
        _rooms[roomId] = room.copyWith(isPinned: pinned);
        _notify();
      }
    } catch (e) {
      debugPrint('Error pinning chat: $e');
      rethrow;
    }
  }

  @override
  Future<void> setNickname(String roomId, String userId, String? nickname) async {
    try {
      await client
          .from('chat_participants')
          .update({'nickname': nickname})
          .eq('room_id', roomId)
          .eq('user_id', userId);

      final room = _rooms[roomId];
      if (room != null && room.otherParticipant.id == userId) {
        _rooms[roomId] = room.copyWith(
          otherParticipant: room.otherParticipant.copyWith(nickname: nickname),
        );
        _notify();
      }
    } catch (e) {
      debugPrint('Error setting nickname: $e');
      rethrow;
    }
  }

  @override
  Future<void> updateChatTheme(String roomId, String colorHex) async {
    try {
      await client
          .from('chat_rooms')
          .update({'theme_color': colorHex})
          .eq('id', roomId);

      final room = _rooms[roomId];
      if (room != null) {
        _rooms[roomId] = room.copyWith(themeColor: colorHex);
        _notify();
      }
    } catch (e) {
      debugPrint('Error updating chat theme: $e');
      rethrow;
    }
  }

  @override
  Future<void> updateChatEmoji(String roomId, String emoji) async {
    try {
      await client
          .from('chat_rooms')
          .update({'default_emoji': emoji})
          .eq('id', roomId);

      final room = _rooms[roomId];
      if (room != null) {
        _rooms[roomId] = room.copyWith(defaultEmoji: emoji);
        _notify();
      }
    } catch (e) {
      debugPrint('Error updating chat emoji: $e');
      rethrow;
    }
  }

  @override
  Future<void> blockUser(String userId) async {
    try {
      await client.from('blocked_users').insert({
        'blocker_id': client.auth.currentUser!.id,
        'blocked_id': userId,
      });
      // Optionally refresh rooms or notify UI
      _notify();
    } catch (e) {
      debugPrint('Error blocking user: $e');
      rethrow;
    }
  }

  @override
  Future<void> unblockUser(String userId) async {
    try {
      await client
          .from('blocked_users')
          .delete()
          .eq('blocker_id', client.auth.currentUser!.id)
          .eq('blocked_id', userId);
      _notify();
    } catch (e) {
      debugPrint('Error unblocking user: $e');
      rethrow;
    }
  }

  @override
  Future<List<ChatParticipant>> getBlockedUsers() async {
    try {
      final response = await client
          .from('blocked_users')
          .select('blocked:profiles!blocked_id(*)')
          .eq('blocker_id', client.auth.currentUser!.id);

      final List<dynamic> data = response;
      return data
          .map((item) => ChatParticipant.fromJson(item['blocked'] as Map<String, dynamic>))
          .toList();
    } catch (e) {
      debugPrint('Error fetching blocked users: $e');
      return [];
    }
  }

  @override
  Future<List<ChatMessage>> getSharedMedia(String roomId) async {
    try {
      final response = await client
          .from('messages')
          .select()
          .eq('room_id', roomId)
          .inFilter('message_type', ['image', 'video'])
          .eq('is_unsent', false)
          .order('created_at', ascending: false);

      final List<dynamic> data = response;
      return data.map((m) => ChatMessage.fromJson(m as Map<String, dynamic>)).toList();
    } catch (e) {
      debugPrint('Error fetching shared media: $e');
      return [];
    }
  }

  Future<void> _attemptIdentityRepair(String userId) async {
    try {
      final userEmail = client.auth.currentUser?.email;
      if (userEmail == null) return;

      debugPrint('Identity Sync: Checking if repair is needed for $userId ($userEmail)...');
      
      // We call the repair RPC on EVERY initial fetch if the user has no rooms yet, 
      // OR we can just call it once per session. 
      // Calling it when rooms are empty is a good trigger.
      
      final response = await client
          .from('chat_participants')
          .select('room_id')
          .eq('user_id', userId);

      final count = (response as List).length;
      
      if (count == 0) {
        debugPrint('Identity Sync: No rooms found for $userId. Triggering repair RPC...');
        await client.rpc('repair_chat_identity_by_email', params: {
          'p_new_id': userId,
          'p_email': userEmail,
        });
        debugPrint('Identity Sync: Repair RPC completed.');
        
        // After repair, we need to re-fetch rooms immediately to show the claimed ones
        _isFetchingRooms = false; // Reset flag to allow immediate refetch
        return _fetchInitialRooms(userId);
      }
    } catch (e) {
      debugPrint('Identity Sync Note: Repair RPC skipped or not found: $e');
    }
  }

  @override
  Future<void> refreshChatRooms() async {
    final String? myId = _currentUser?.id;
    if (myId != null) {
      _needsRefetch = false;
      await _fetchInitialRooms(myId);
    }
  }

  void _notify() {
    if (!_chatRoomsController.isClosed) {
      _chatRoomsController.add(chatRooms);
    }
  }

  Future<List<ChatMessage>> fetchMessages(String roomId) async {
    try {
      debugPrint('Fetching messages for room: $roomId');
      final response = await client
          .from('messages')
          .select()
          .eq('room_id', roomId)
          .order('created_at', ascending: false);

      final List<dynamic> data = response;
      debugPrint('Fetched ${data.length} messages for room $roomId');
      return data
          .map((m) => ChatMessage.fromJson(m as Map<String, dynamic>))
          .toList();
    } catch (e) {
      debugPrint('Error in fetchMessages for room $roomId: $e');
      if (e is PostgrestException) {
        debugPrint('Postgrest Error: ${e.message} - ${e.details}');
      }
      return [];
    }
  }
}
