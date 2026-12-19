import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../models/chat_models.dart';
import '../../services/chat_service.dart';
import 'chatpage.dart';

class ChatManagementScreen extends StatefulWidget {
  final bool showArchived;

  const ChatManagementScreen({super.key, this.showArchived = true});

  @override
  State<ChatManagementScreen> createState() => _ChatManagementScreenState();
}

class _ChatManagementScreenState extends State<ChatManagementScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final ChatService _chatService = ChatService();
  List<ChatParticipant> _blockedUsers = [];
  bool _isLoadingBlocked = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    if (!widget.showArchived) {
      _tabController.index = 1;
    }
    _loadBlockedUsers();
  }

  Future<void> _loadBlockedUsers() async {
    setState(() => _isLoadingBlocked = true);
    final users = await _chatService.getBlockedUsers();
    if (mounted) {
      setState(() {
        _blockedUsers = users;
        _isLoadingBlocked = false;
      });
    }
  }

  Future<void> _unarchiveChat(String roomId) async {
    await _chatService.archiveChat(roomId, false);
    setState(() {});
  }

  Future<void> _unblockUser(String userId) async {
    await _chatService.unblockUser(userId);
    _loadBlockedUsers();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        title: Text('Manage Chats',
            style: GoogleFonts.manrope(
                color: Colors.black, fontWeight: FontWeight.bold)),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded,
              color: Colors.black, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        bottom: TabBar(
          controller: _tabController,
          labelColor: const Color(0xFF184938),
          unselectedLabelColor: Colors.grey,
          indicatorColor: const Color(0xFF184938),
          tabs: const [
            Tab(text: 'Archived'),
            Tab(text: 'Blocked'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildArchivedList(),
          _buildBlockedList(),
        ],
      ),
    );
  }

  Widget _buildArchivedList() {
    final archivedRooms =
        _chatService.chatRooms.where((r) => r.isArchived).toList();

    if (archivedRooms.isEmpty) {
      return _buildEmptyState(Icons.archive_outlined, 'No archived chats');
    }

    return ListView.builder(
      itemCount: archivedRooms.length,
      itemBuilder: (context, index) {
        final room = archivedRooms[index];
        return ListTile(
          leading: CircleAvatar(
            backgroundColor: const Color(0xFF184938),
            child: Text(room.otherParticipant.displayName[0].toUpperCase(),
                style: const TextStyle(color: Colors.white)),
          ),
          title: Text(room.otherParticipant.displayName,
              style: GoogleFonts.manrope(fontWeight: FontWeight.bold)),
          subtitle: const Text('Archived'),
          trailing: TextButton(
            onPressed: () => _unarchiveChat(room.id),
            child: const Text('Unarchive',
                style: TextStyle(color: Color(0xFF184938))),
          ),
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => ChatPage(
                  roomId: room.id,
                  otherParticipant: room.otherParticipant,
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildBlockedList() {
    if (_isLoadingBlocked) {
      return const Center(
          child: CircularProgressIndicator(color: Color(0xFF184938)));
    }

    if (_blockedUsers.isEmpty) {
      return _buildEmptyState(Icons.block_flipped, 'No blocked users');
    }

    return ListView.builder(
      itemCount: _blockedUsers.length,
      itemBuilder: (context, index) {
        final user = _blockedUsers[index];
        return ListTile(
          leading: CircleAvatar(
            backgroundColor: Colors.grey[200],
            child: Text(user.displayName[0].toUpperCase(),
                style: const TextStyle(color: Colors.black54)),
          ),
          title: Text(user.displayName,
              style: GoogleFonts.manrope(fontWeight: FontWeight.bold)),
          subtitle: Text('@${user.username}'),
          trailing: OutlinedButton(
            onPressed: () => _unblockUser(user.id),
            style: OutlinedButton.styleFrom(
              side: const BorderSide(color: Colors.redAccent),
            ),
            child: const Text('Unblock',
                style: TextStyle(color: Colors.redAccent)),
          ),
        );
      },
    );
  }

  Widget _buildEmptyState(IconData icon, String message) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 64, color: Colors.grey[300]),
          const SizedBox(height: 16),
          Text(
            message,
            style: GoogleFonts.manrope(
              fontSize: 16,
              color: Colors.grey,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
