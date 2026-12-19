import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../models/chat_models.dart';
import '../../models/local_account.dart';
import '../../services/chat_service.dart';
import 'chatpage.dart';
import 'find_users_screen.dart';
import 'create_group_chat_screen.dart';
import 'contact_requests_screen.dart';
import 'chat_management_screen.dart';
import '../profile_screen.dart';

class ChatScreen extends StatefulWidget {
  final VoidCallback? onOpenDrawer;
  const ChatScreen({super.key, this.onOpenDrawer});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  late final ChatService _chatService;
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String _selectedCategory = 'All';
  Set<String> _mutualContactIds = {};

  @override
  void initState() {
    super.initState();
    _chatService = ChatService();
    _loadMutualContacts();
  }

  Future<void> _loadMutualContacts() async {
    final accountRepo = _chatService.accountRepository;
    if (accountRepo != null) {
      try {
        final contacts = await accountRepo.fetchMutualContacts();
        if (mounted) {
          setState(() {
            _mutualContactIds = contacts.map((c) => c.id).toSet();
          });
        }
      } catch (e) {
        debugPrint('Error loading mutual contacts: $e');
      }
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: StreamBuilder<List<ChatRoom>>(
          stream: _chatService.chatRoomsStream,
          initialData: _chatService.chatRooms,
          builder: (context, snapshot) {
            final rooms = snapshot.data ?? [];
            debugPrint('ChatScreen: Stream emitted ${rooms.length} rooms. Filter: $_selectedCategory');
            
            final filtered = rooms.where((r) {
              // Hide archived rooms from main list unless searching specifically
              if (r.isArchived && _searchQuery.isEmpty) return false;

              final roomName = r.name ?? r.otherParticipant.displayName;
              final matchesSearch = roomName.toLowerCase().contains(_searchQuery.toLowerCase()) ||
                  (r.lastMessage?.content.toLowerCase().contains(_searchQuery.toLowerCase()) ?? false);
              
              if (!matchesSearch) return false;

              switch (_selectedCategory) {
                case 'Unread':
                  return r.unreadCount > 0;
                case 'Friends':
                  // Shows all 1-on-1 chats
                  return !r.isGroup;
                case 'Groups':
                  // Shows all group chats
                  return r.isGroup;
                default:
                  return true;
              }
            }).toList();

            return RefreshIndicator(
              onRefresh: () async {
                debugPrint('ChatScreen: Manual refresh triggered');
                await _chatService.refreshChatRooms();
                await _loadMutualContacts();
              },
              color: const Color(0xFF184938),
              child: Column(
                children: [
                  _buildHeader(),
                  Expanded(
                    child: CustomScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      slivers: [
                        SliverToBoxAdapter(child: _buildSearchBar()),
                        
                        // Active users / Recent chats horizontal list
                        SliverToBoxAdapter(child: _buildActiveUsers(rooms)),

                        const SliverToBoxAdapter(child: SizedBox(height: 8)),
                        SliverToBoxAdapter(child: _buildCategories(rooms)),
                        const SliverToBoxAdapter(child: SizedBox(height: 4)),

                        if (snapshot.connectionState == ConnectionState.waiting && rooms.isEmpty)
                          const SliverFillRemaining(
                            hasScrollBody: false,
                            child: Center(
                              child: CircularProgressIndicator(color: Color(0xFF184938)),
                            ),
                          )
                        else if (filtered.isEmpty)
                          SliverFillRemaining(
                            hasScrollBody: false,
                            child: Padding(
                              padding: const EdgeInsets.only(top: 40.0),
                              child: _buildEmptyState(isSearch: _searchQuery.isNotEmpty),
                            ),
                          )
                        else
                          SliverPadding(
                            padding: const EdgeInsets.only(bottom: 20),
                            sliver: SliverList(
                              delegate: SliverChildBuilderDelegate(
                                (context, index) {
                                  final itemIndex = index ~/ 2;
                                  if (index.isOdd) {
                                    return const Divider(
                                      height: 1,
                                      indent: 86,
                                      endIndent: 20,
                                      color: Color(0xFFF0F4F1),
                                    );
                                  }
                                  return _buildChatItem(
                                    context,
                                    filtered[itemIndex],
                                  );
                                },
                                childCount: filtered.length * 2 - 1,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
      bottomNavigationBar: _buildBottomActions(),
    );
  }

  Widget _buildBottomActions() {
    final accountRepo = _chatService.accountRepository;
    if (accountRepo == null) return const SizedBox.shrink();

    return Container(
      padding: EdgeInsets.fromLTRB(16, 8, 16, 8 + MediaQuery.of(context).padding.bottom),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Color(0xFFF0F4F1), width: 1)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _buildMessengerNavItem(
            icon: Icons.person_search_rounded,
            label: 'Find Users',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (context) => FindUsersScreen(accountRepository: accountRepo)),
            ),
          ),
          _buildMessengerNavItem(
            icon: Icons.group_add_rounded,
            label: 'New Group',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (context) => CreateGroupChatScreen(accountRepository: accountRepo)),
            ),
          ),
          FutureBuilder<List<LocalAccount>>(
            future: accountRepo.fetchIncomingRequests(),
            builder: (context, snapshot) {
              final hasRequests = snapshot.hasData && snapshot.data!.isNotEmpty;
              return _buildMessengerNavItem(
                icon: Icons.notifications_rounded,
                label: 'Requests',
                hasBadge: hasRequests,
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => ContactRequestsScreen(accountRepository: accountRepo),
                  ),
                ).then((_) {
                  setState(() {});
                  _loadMutualContacts();
                }),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildMessengerNavItem({
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
    bool hasBadge = false,
  }) {
    return InkWell(
      onTap: onPressed,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 6.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(
                  icon,
                  size: 24,
                  color: const Color(0xFF184938),
                ),
                if (hasBadge)
                  Positioned(
                    right: -4,
                    top: -2,
                    child: Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: const Color(0xFFE53935),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 1.5),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF152C22),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState({bool isSearch = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 40.0),
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 80,
              height: 80,
              decoration: const BoxDecoration(
                color: Color(0xFFEEF5EF),
                shape: BoxShape.circle,
              ),
              child: Icon(
                isSearch ? Icons.search_off_rounded : Icons.chat_bubble_outline_rounded,
                size: 40,
                color: const Color(0xFF184938),
              ),
            ),
            const SizedBox(height: 24),
            Text(
              isSearch ? 'No matches found' : 'No conversations yet',
              textAlign: TextAlign.center,
              style: GoogleFonts.manrope(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: const Color(0xFF152C22),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              isSearch 
                  ? 'We couldn\'t find any messages matching "$_searchQuery". Try a different search term.' 
                  : 'Start a conversation with other riders or fitters to see your messages here.',
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                color: const Color(0xFF5E7065),
                fontSize: 14,
                height: 1.5,
              ),
            ),
            if (!isSearch) ...[
              const SizedBox(height: 24),
              ElevatedButton.icon(
                onPressed: () {
                  final accountRepo = _chatService.accountRepository;
                  if (accountRepo != null) {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => FindUsersScreen(accountRepository: accountRepo),
                      ),
                    ).then((_) => _loadMutualContacts());
                  }
                },
                icon: const Icon(Icons.person_add_rounded),
                label: const Text('Find People'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF184938),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
              const SizedBox(height: 16),
              TextButton(
                onPressed: () {
                  _chatService.refreshChatRooms();
                  _loadMutualContacts();
                },
                child: const Text('Refresh'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          IconButton(
            icon: const Icon(
              Icons.menu_rounded,
              color: Color(0xFF152C22),
              size: 24,
            ),
            onPressed: widget.onOpenDrawer,
            tooltip: 'Open Menu',
          ),
          const SizedBox(width: 8),
          Text(
            'Chats',
            style: GoogleFonts.manrope(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              color: const Color(0xFF152C22),
              letterSpacing: -0.5,
            ),
          ),
          const Spacer(),
          _buildHeaderIconButton(
            icon: Icons.person_outline_rounded,
            onPressed: () {
              final user = _chatService.currentUser;
              final repo = _chatService.accountRepository;
              if (user != null && repo != null) {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => ProfileScreen(
                      account: user,
                      repository: repo,
                      onAccountUpdated: (updated) {
                        setState(() {});
                      },
                    ),
                  ),
                );
              }
            },
          ),
          const SizedBox(width: 8),
          _buildHeaderIconButton(
            icon: Icons.settings_outlined,
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => const ChatManagementScreen()),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildActiveUsers(List<ChatRoom> rooms) {
    final accountRepo = _chatService.accountRepository;
    if (accountRepo == null) return const SizedBox.shrink();

    return FutureBuilder<List<LocalAccount>>(
      future: accountRepo.fetchMutualContacts(),
      builder: (context, contactsSnapshot) {
        final contacts = contactsSnapshot.data ?? [];

        // Merge active 1-on-1 chats and contacts
        final List<dynamic> items = [];
        final Set<String> addedIds = {};

        // Add people from active rooms (1-on-1) first
        for (final room in rooms.where((r) => !r.isGroup)) {
          items.add(room);
          addedIds.add(room.otherParticipant.id);
        }

        // Add contacts who don't have a room yet
        for (final contact in contacts) {
          if (!addedIds.contains(contact.id)) {
            items.add(contact);
            addedIds.add(contact.id);
          }
        }

        if (items.isEmpty) return const SizedBox.shrink();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
              child: Text(
                'CONTACTS & RECENT',
                style: GoogleFonts.manrope(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFF8A998E),
                  letterSpacing: 1.2,
                ),
              ),
            ),
            Container(
              height: 100, // Increased height to accommodate name
              margin: const EdgeInsets.only(bottom: 8.0),
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 20.0),
                itemCount: items.length,
                itemBuilder: (context, index) {
                  final item = items[index];
                  final String id = item is ChatRoom ? item.otherParticipant.id : (item as LocalAccount).id;
                  final String name = item is ChatRoom
                      ? (item.otherParticipant.firstName ?? item.otherParticipant.username)
                      : ((item as LocalAccount).firstName.isNotEmpty ? item.firstName : item.username);
                  final String? avatarUrl = item is ChatRoom ? item.otherParticipant.avatarUrl : (item as LocalAccount).avatarUrl;
                  final bool isOnline = item is ChatRoom ? item.otherParticipant.isOnline : false;

                  return GestureDetector(
                    onTap: () async {
                      final roomId = await _chatService.getOrCreate1on1Chat(id);
                      if (context.mounted) {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => ChatPage(
                              roomId: roomId,
                              otherParticipant: item is ChatRoom
                                  ? item.otherParticipant
                                  : ChatParticipant(
                                      id: id,
                                      username: (item as LocalAccount).username,
                                      firstName: item.firstName,
                                      lastName: item.lastName,
                                      avatarUrl: item.avatarUrl,
                                    ),
                              isGroup: item is ChatRoom ? item.isGroup : false,
                              roomName: item is ChatRoom ? item.name : null,
                              communityId: item is ChatRoom ? item.communityId : null,
                            ),
                          ),
                        );
                      }
                    },
                    child: Container(
                      width: 64,
                      margin: const EdgeInsets.only(right: 20),
                      child: Column(
                        children: [
                          Stack(
                            children: [
                              Container(
                                width: 60,
                                height: 60,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: const Color(0xFFF0F4F1),
                                  border: Border.all(color: const Color(0xFFE4ECE5), width: 1),
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(30),
                                  child: avatarUrl != null && avatarUrl.isNotEmpty
                                      ? Image.network(
                                          avatarUrl,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, __, ___) => _buildAvatarPlaceholder(ChatParticipant(id: id, username: name, firstName: name)),
                                        )
                                      : _buildAvatarPlaceholder(ChatParticipant(id: id, username: name, firstName: name)),
                                ),
                              ),
                              if (isOnline)
                                Positioned(
                                  right: 0,
                                  bottom: 0,
                                  child: Container(
                                    width: 16,
                                    height: 16,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF4CAF50),
                                      shape: BoxShape.circle,
                                      border: Border.all(color: Colors.white, width: 2.5),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF152C22),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildHeaderIconButton({required IconData icon, required VoidCallback onPressed}) {
    return Container(
      width: 44,
      height: 44,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xFFF0F4F1),
        borderRadius: BorderRadius.circular(12),
      ),
      child: IconButton(
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(),
        icon: Icon(icon, color: const Color(0xFF184938), size: 24),
        onPressed: onPressed,
      ),
    );
  }

  Widget _buildGroupAvatarPlaceholder() {
    return Container(
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF184938), Color(0xFF2D6451)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: const Icon(
        Icons.group_rounded,
        color: Colors.white,
        size: 28,
      ),
    );
  }

  Widget _buildAvatarPlaceholder(ChatParticipant participant) {
    final String initial = participant.displayName.isNotEmpty 
        ? participant.displayName[0].toUpperCase() 
        : '?';
    return Container(
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF184938), Color(0xFF2D6451)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Text(
        initial,
        style: GoogleFonts.manrope(
          color: Colors.white,
          fontSize: 20,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  Widget _buildChatItem(BuildContext context, ChatRoom room) {
    final lastMsg = room.lastMessage;
    final isMe = lastMsg?.senderId == _chatService.currentUser?.id;
    
    String timeStr = '';
    final now = DateTime.now();
    final diff = now.difference(room.lastMessageAt);
    
    if (diff.inDays > 7) {
      timeStr = '${room.lastMessageAt.day}/${room.lastMessageAt.month}';
    } else if (diff.inDays > 0) {
      timeStr = '${diff.inDays}d';
    } else if (diff.inHours > 0) {
      timeStr = '${diff.inHours}h';
    } else if (diff.inMinutes > 0) {
      timeStr = '${diff.inMinutes}m';
    } else {
      timeStr = 'now';
    }

    String lastMessageText = 'No messages yet';
    if (lastMsg != null) {
      if (lastMsg.isUnsent) {
        lastMessageText = 'This message was unsent';
      } else {
        switch (lastMsg.messageType) {
          case 'image':
            lastMessageText = '📷 Image';
            break;
          case 'video':
            lastMessageText = '🎥 Video';
            break;
          case 'file':
            lastMessageText = '📁 File';
            break;
          case 'like':
            lastMessageText = '👍';
            break;
          default:
            lastMessageText = lastMsg.content;
        }
      }
      if (isMe && !lastMsg.isUnsent) {
        lastMessageText = 'You: $lastMessageText';
      }
    }

    return InkWell(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => ChatPage(
              roomId: room.id,
              otherParticipant: room.otherParticipant,
              roomName: room.name,
              isGroup: room.isGroup,
              communityId: room.communityId,
            ),
          ),
        );
      },
      onLongPress: () => _showChatOptions(context, room),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 14.0),
        decoration: BoxDecoration(
          color: room.unreadCount > 0 ? const Color(0xFFF0F7F2) : Colors.transparent,
        ),
        child: Row(
          children: [
            Stack(
              children: [
                Container(
                  width: 60,
                  height: 60,
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0F4F1),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: room.unreadCount > 0 ? const Color(0xFF184938).withValues(alpha: 0.2) : const Color(0xFFE4ECE5),
                      width: 1.5,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(30),
                    child: room.isGroup && room.otherParticipant.avatarUrl == null
                        ? _buildGroupAvatarPlaceholder()
                        : (room.otherParticipant.avatarUrl != null
                            ? Image.network(
                                room.otherParticipant.avatarUrl!,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => _buildAvatarPlaceholder(room.otherParticipant),
                              )
                            : _buildAvatarPlaceholder(room.otherParticipant)),
                  ),
                ),
                if (!room.isGroup && room.otherParticipant.isOnline)
                  Positioned(
                    right: 2,
                    bottom: 2,
                    child: Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: const Color(0xFF4CAF50),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2.5),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            Flexible(
                              child: Text(
                                room.name ?? room.otherParticipant.displayName,
                                style: GoogleFonts.manrope(
                                  fontSize: 16,
                                  fontWeight: room.unreadCount > 0 ? FontWeight.w800 : FontWeight.w700,
                                  color: const Color(0xFF152C22),
                                  letterSpacing: -0.2,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (room.communityId != null) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF184938).withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                    color: const Color(0xFF184938).withValues(alpha: 0.2),
                                    width: 0.5,
                                  ),
                                ),
                                child: Text(
                                  'COMMUNITY',
                                  style: GoogleFonts.inter(
                                    fontSize: 8,
                                    fontWeight: FontWeight.w800,
                                    color: const Color(0xFF184938),
                                    letterSpacing: 0.5,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        timeStr,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: room.unreadCount > 0 ? const Color(0xFF184938) : const Color(0xFF8A998E),
                          fontWeight: room.unreadCount > 0 ? FontWeight.w700 : FontWeight.w400,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          lastMessageText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 14,
                            color: room.unreadCount > 0 
                                ? const Color(0xFF152C22) 
                                : const Color(0xFF5E7065),
                            fontWeight: room.unreadCount > 0 ? FontWeight.w600 : FontWeight.w400,
                            fontStyle: lastMsg?.isUnsent == true ? FontStyle.italic : FontStyle.normal,
                          ),
                        ),
                      ),
                      if (room.unreadCount > 0) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: const Color(0xFF184938),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '${room.unreadCount}',
                            style: GoogleFonts.inter(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showChatOptions(BuildContext context, ChatRoom room) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  color: Colors.grey[300],
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.push_pin_outlined),
                title: Text(room.isPinned ? 'Unpin Chat' : 'Pin Chat'),
                onTap: () {
                  Navigator.pop(context);
                  _chatService.pinChat(room.id, !room.isPinned);
                },
              ),
              ListTile(
                leading: Icon(room.isMuted ? Icons.notifications_active_outlined : Icons.notifications_off_outlined),
                title: Text(room.isMuted ? 'Unmute Notifications' : 'Mute Notifications'),
                onTap: () {
                  Navigator.pop(context);
                  _chatService.muteChat(room.id, !room.isMuted);
                },
              ),
              ListTile(
                leading: const Icon(Icons.archive_outlined),
                title: const Text('Archive Chat'),
                onTap: () {
                  Navigator.pop(context);
                  _chatService.archiveChat(room.id, true);
                },
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.delete_outline, color: Colors.red),
                title: Text(
                  room.isGroup ? 'Leave Group' : 'Delete Chat',
                  style: const TextStyle(color: Colors.red),
                ),
                onTap: () {
                  Navigator.pop(context);
                  _showDeleteConfirmation(context, room);
                },
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  void _showDeleteConfirmation(BuildContext context, ChatRoom room) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(room.isGroup ? 'Leave Group' : 'Delete Chat'),
        content: Text(
          room.isGroup
              ? 'Are you sure you want to leave this group? You will no longer receive messages.'
              : 'Are you sure you want to delete this conversation? This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(context);
              try {
                await _chatService.deleteChat(room.id);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(room.isGroup ? 'Left group' : 'Conversation deleted'),
                      backgroundColor: const Color(0xFF184938),
                    ),
                  );
                }
              } catch (e) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
                  );
                }
              }
            },
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: Text(room.isGroup ? 'Leave' : 'Delete'),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 12.0),
      child: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 14.0),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16.0),
          border: Border.all(color: const Color(0xFFE4ECE5)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.03),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            const Icon(Icons.search_rounded, color: Color(0xFF8A998E), size: 22),
            const SizedBox(width: 10.0),
            Expanded(
              child: TextField(
                controller: _searchController,
                onChanged: (value) {
                  setState(() {
                    _searchQuery = value;
                  });
                },
                style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w500, color: const Color(0xFF152C22)),
                decoration: InputDecoration(
                  hintText: 'Search chats...',
                  hintStyle: GoogleFonts.inter(
                    color: const Color(0xFF8A998E),
                    fontSize: 14,
                  ),
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ),
            if (_searchQuery.isNotEmpty) ...[
              const SizedBox(width: 8.0),
              GestureDetector(
                onTap: () {
                  _searchController.clear();
                  setState(() {
                    _searchQuery = '';
                  });
                },
                child: const Icon(Icons.clear_rounded, color: Color(0xFF8A998E), size: 18),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildCategories(List<ChatRoom> rooms) {
    final categories = ['All', 'Unread', 'Friends', 'Groups'];
    final totalUnread = rooms.fold<int>(0, (sum, r) => sum + r.unreadCount);

    return Container(
      height: 40,
      margin: const EdgeInsets.symmetric(vertical: 4.0),
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 20.0),
        itemCount: categories.length,
        itemBuilder: (context, index) {
          final category = categories[index];
          final isSelected = category == _selectedCategory;
          
          // Show unread indicator on the "Unread" tab or "All" tab if desired
          final int badgeCount = (category == 'Unread' || category == 'All') ? totalUnread : 0;

          return Padding(
            padding: const EdgeInsets.only(right: 10.0),
            child: FilterChip(
              selected: isSelected,
              label: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(category),
                  if (badgeCount > 0) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: isSelected ? Colors.white : const Color(0xFF184938),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '$badgeCount',
                        style: GoogleFonts.inter(
                          color: isSelected ? const Color(0xFF184938) : Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              onSelected: (bool selected) {
                setState(() {
                  _selectedCategory = category;
                });
                if (category == 'Friends') _loadMutualContacts();
              },
              backgroundColor: const Color(0xFFF0F4F1),
              selectedColor: const Color(0xFF184938),
              labelStyle: GoogleFonts.inter(
                color: isSelected ? Colors.white : const Color(0xFF5E7065),
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                fontSize: 13,
              ),
              checkmarkColor: Colors.white,
              showCheckmark: false,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(
                  color: isSelected ? const Color(0xFF184938) : Colors.transparent,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
