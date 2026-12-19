import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../models/chat_models.dart';
import '../../services/chat_service.dart';
import 'shared_media_screen.dart';
import '../profile_screen.dart';

class ChatSettingsScreen extends StatefulWidget {
  final String roomId;
  final ChatParticipant otherParticipant;
  final bool isGroup;

  const ChatSettingsScreen({
    super.key,
    required this.roomId,
    required this.otherParticipant,
    this.isGroup = false,
  });

  @override
  State<ChatSettingsScreen> createState() => _ChatSettingsScreenState();
}

class _ChatSettingsScreenState extends State<ChatSettingsScreen> {
  final ChatService _chatService = ChatService();
  late ChatRoom _room;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadRoomData();
  }

  void _loadRoomData() {
    // Find the room in the service's cache
    final room = _chatService.chatRooms.firstWhere(
      (r) => r.id == widget.roomId,
      orElse: () => ChatRoom(
        id: widget.roomId,
        isGroup: widget.isGroup,
        lastMessageAt: DateTime.now(),
        otherParticipant: widget.otherParticipant,
      ),
    );
    setState(() {
      _room = room;
      _isLoading = false;
    });
  }

  Future<void> _toggleMute(bool value) async {
    try {
      await _chatService.muteChat(widget.roomId, value);
      setState(() {
        _room = _room.copyWith(isMuted: value);
      });
    } catch (e) {
      _showError('Failed to update mute status');
    }
  }

  Future<void> _togglePin(bool value) async {
    try {
      await _chatService.pinChat(widget.roomId, value);
      setState(() {
        _room = _room.copyWith(isPinned: value);
      });
    } catch (e) {
      _showError('Failed to update pin status');
    }
  }

  Future<void> _toggleArchive(bool value) async {
    try {
      await _chatService.archiveChat(widget.roomId, value);
      setState(() {
        _room = _room.copyWith(isArchived: value);
      });
      if (value && mounted) {
        Navigator.pop(context); // Go back if archived
        Navigator.pop(context); 
      }
    } catch (e) {
      _showError('Failed to archive chat');
    }
  }

  Future<void> _editNickname() async {
    final TextEditingController controller = TextEditingController(
      text: _room.otherParticipant.nickname ?? '',
    );

    final newNickname = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Set Nickname', style: GoogleFonts.manrope(fontWeight: FontWeight.bold)),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            hintText: 'Enter nickname...',
            focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: Color(0xFF184938))),
          ),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel', style: TextStyle(color: Colors.grey)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Save', style: TextStyle(color: Color(0xFF184938), fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (newNickname != null) {
      try {
        await _chatService.setNickname(widget.roomId, widget.otherParticipant.id, newNickname.isEmpty ? null : newNickname);
        setState(() {
          _room = _room.copyWith(
            otherParticipant: _room.otherParticipant.copyWith(nickname: newNickname.isEmpty ? null : newNickname),
          );
        });
      } catch (e) {
        _showError('Failed to set nickname');
      }
    }
  }

  Future<void> _blockUser() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Block User', style: GoogleFonts.manrope(fontWeight: FontWeight.bold)),
        content: Text('Are you sure you want to block ${_room.otherParticipant.displayName}? You will no longer receive messages from them.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Block', style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (confirm == true) {
      try {
        await _chatService.blockUser(widget.otherParticipant.id);
        if (mounted) {
          Navigator.pop(context);
          Navigator.pop(context);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('${_room.otherParticipant.displayName} blocked')),
          );
        }
      } catch (e) {
        _showError('Failed to block user');
      }
    }
  }

  Future<void> _leaveChat() async {
    final String actionText = widget.isGroup ? 'Leave' : 'Delete';
    final String titleText = widget.isGroup ? 'Leave Group' : 'Delete Chat';
    final String contentText = widget.isGroup 
        ? 'Are you sure you want to leave this group?' 
        : 'Are you sure you want to delete this chat? This will remove it from your list.';

    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(titleText, style: GoogleFonts.manrope(fontWeight: FontWeight.bold)),
        content: Text(contentText),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(actionText, style: const TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (confirm == true) {
      try {
        await _chatService.deleteChat(widget.roomId);
        if (mounted) {
          Navigator.pop(context); // Close settings
          Navigator.pop(context); // Close chat page
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('${widget.isGroup ? "Left group" : "Chat deleted"} successfully')),
          );
        }
      } catch (e) {
        _showError('Failed to $actionText chat');
      }
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: Colors.redAccent),
    );
  }

  Future<void> _changeTheme() async {
    final colors = [
      const Color(0xFF184938), // Default Green
      const Color(0xFF0084FF), // Messenger Blue
      const Color(0xFFFF5252), // Soft Red
      const Color(0xFF9C27B0), // Purple
      const Color(0xFFFF9800), // Orange
      const Color(0xFF4CAF50), // Light Green
      const Color(0xFF607D8B), // Steel
    ];

    final selectedColor = await showDialog<Color>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Pick a Theme', style: GoogleFonts.manrope(fontWeight: FontWeight.bold)),
        content: SizedBox(
          width: double.maxFinite,
          child: GridView.count(
            crossAxisCount: 4,
            shrinkWrap: true,
            children: colors.map((c) => GestureDetector(
              onTap: () => Navigator.pop(context, c),
              child: Container(
                margin: const EdgeInsets.all(8),
                decoration: BoxDecoration(color: c, shape: BoxShape.circle),
              ),
            )).toList(),
          ),
        ),
      ),
    );

    if (selectedColor != null) {
      final colorHex = '#${selectedColor.value.toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}';
      try {
        await _chatService.updateChatTheme(widget.roomId, colorHex);
        setState(() {
          _room = _room.copyWith(themeColor: colorHex);
        });
      } catch (e) {
        _showError('Failed to update theme');
      }
    }
  }

  Future<void> _changeEmoji() async {
    final emojis = ['👍', '❤️', '😂', '😮', '😢', '🔥', '👏', '🙌', '✨', '💯', '✅', '❌'];

    final selectedEmoji = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Pick an Emoji', style: GoogleFonts.manrope(fontWeight: FontWeight.bold)),
        content: SizedBox(
          width: double.maxFinite,
          child: GridView.count(
            crossAxisCount: 4,
            shrinkWrap: true,
            children: emojis.map((e) => GestureDetector(
              onTap: () => Navigator.pop(context, e),
              child: Center(
                child: Text(e, style: const TextStyle(fontSize: 32)),
              ),
            )).toList(),
          ),
        ),
      ),
    );

    if (selectedEmoji != null) {
      try {
        await _chatService.updateChatEmoji(widget.roomId, selectedEmoji);
        setState(() {
          _room = _room.copyWith(defaultEmoji: selectedEmoji);
        });
      } catch (e) {
        _showError('Failed to update emoji');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF7F9F6),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        title: Text('Settings', style: GoogleFonts.manrope(color: Colors.black, fontWeight: FontWeight.bold)),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.black, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SingleChildScrollView(
        child: Column(
          children: [
            const SizedBox(height: 24),
            // Profile Header
            Center(
              child: Column(
                children: [
                  Container(
                    width: 100,
                    height: 100,
                    decoration: BoxDecoration(
                      color: const Color(0xFF184938),
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.1),
                          blurRadius: 20,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      _room.otherParticipant.displayName[0].toUpperCase(),
                      style: GoogleFonts.manrope(
                        color: Colors.white,
                        fontSize: 40,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    _room.otherParticipant.displayName,
                    style: GoogleFonts.manrope(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      color: const Color(0xFF152C22),
                    ),
                  ),
                  const SizedBox(height: 20),
                  // Quick Actions Row
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _buildQuickAction(
                        icon: _room.isMuted ? Icons.notifications_off : Icons.notifications,
                        label: 'Mute',
                        onTap: () => _toggleMute(!_room.isMuted),
                        isActive: _room.isMuted,
                      ),
                      const SizedBox(width: 24),
                      _buildQuickAction(
                        icon: Icons.person,
                        label: 'Profile',
                        onTap: () async {
                          final repo = _chatService.accountRepository;
                          if (repo != null) {
                            try {
                              final otherAccount = await repo.fetchAccountById(widget.otherParticipant.id);
                              if (otherAccount != null && mounted) {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (context) => ProfileScreen(
                                      account: otherAccount,
                                      repository: repo,
                                    ),
                                  ),
                                );
                              }
                            } catch (e) {
                              _showError('Could not load profile');
                            }
                          }
                        },
                      ),
                      const SizedBox(width: 24),
                      _buildQuickAction(
                        icon: Icons.search,
                        label: 'Search',
                        onTap: () {
                          // Implement search in conversation
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 32),
            
            // Sections
            _buildSection(
              title: 'Customization',
              children: [
                _buildSettingTile(
                  icon: Icons.circle,
                  iconColor: _room.themeColor != null 
                      ? Color(int.parse(_room.themeColor!.replaceFirst('#', ''), radix: 16) | 0xFF000000)
                      : const Color(0xFF184938),
                  title: 'Theme',
                  trailing: Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: _room.themeColor != null 
                          ? Color(int.parse(_room.themeColor!.replaceFirst('#', ''), radix: 16) | 0xFF000000)
                          : const Color(0xFF184938),
                      shape: BoxShape.circle,
                    ),
                  ),
                  onTap: _changeTheme,
                ),
                _buildSettingTile(
                  icon: Icons.emoji_emotions,
                  iconColor: Colors.orange,
                  title: 'Emoji',
                  trailing: Text(_room.defaultEmoji ?? '👍', style: const TextStyle(fontSize: 18)),
                  onTap: _changeEmoji,
                ),
                _buildSettingTile(
                  icon: Icons.text_fields,
                  iconColor: Colors.purple,
                  title: 'Nicknames',
                  onTap: _editNickname,
                ),
              ],
            ),

            _buildSection(
              title: 'More Actions',
              children: [
                _buildSettingTile(
                  icon: Icons.photo_library,
                  iconColor: Colors.green,
                  title: 'View Media, Files & Links',
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => SharedMediaScreen(roomId: widget.roomId),
                      ),
                    );
                  },
                ),
                _buildSettingTile(
                  icon: Icons.push_pin,
                  iconColor: Colors.redAccent,
                  title: 'Pin Chat',
                  trailing: Switch(
                    value: _room.isPinned,
                    onChanged: _togglePin,
                    activeColor: const Color(0xFF184938),
                  ),
                ),
              ],
            ),

            _buildSection(
              title: 'Privacy & Support',
              children: [
                _buildSettingTile(
                  icon: Icons.archive,
                  iconColor: Colors.blueGrey,
                  title: 'Archive Chat',
                  onTap: () => _toggleArchive(true),
                ),
                _buildSettingTile(
                  icon: Icons.block,
                  iconColor: Colors.red,
                  title: 'Block',
                  textColor: Colors.red,
                  onTap: _blockUser,
                ),
                _buildSettingTile(
                  icon: widget.isGroup ? Icons.exit_to_app : Icons.delete_forever,
                  iconColor: Colors.red,
                  title: widget.isGroup ? 'Leave Group' : 'Delete Chat',
                  textColor: Colors.red,
                  onTap: _leaveChat,
                ),
                _buildSettingTile(
                  icon: Icons.warning_rounded,
                  iconColor: Colors.red,
                  title: 'Report',
                  textColor: Colors.red,
                  onTap: () {},
                ),
              ],
            ),
            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickAction({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool isActive = false,
  }) {
    return Column(
      children: [
        GestureDetector(
          onTap: onTap,
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: isActive ? const Color(0xFF184938) : Colors.grey[200],
              shape: BoxShape.circle,
            ),
            child: Icon(
              icon,
              color: isActive ? Colors.white : Colors.black,
              size: 20,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: Colors.black,
          ),
        ),
      ],
    );
  }

  Widget _buildSection({required String title, required List<Widget> children}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
          child: Text(
            title.toUpperCase(),
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: const Color(0xFF75877C),
              letterSpacing: 1.2,
            ),
          ),
        ),
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.03),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            children: children,
          ),
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  Widget _buildSettingTile({
    required IconData icon,
    required String title,
    Widget? trailing,
    VoidCallback? onTap,
    Color? textColor,
    Color? iconColor,
  }) {
    return ListTile(
      leading: Icon(icon, color: iconColor ?? const Color(0xFF184938)),
      title: Text(
        title,
        style: GoogleFonts.manrope(
          fontWeight: FontWeight.w600,
          color: textColor ?? const Color(0xFF152C22),
        ),
      ),
      trailing: trailing ?? const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: Colors.grey),
      onTap: onTap,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    );
  }
}
