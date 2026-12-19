import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'dart:collection';
import '../../services/account_repository.dart';
import '../../models/chat_models.dart';
import '../../screens/home/chatpage.dart';
import '../../services/chat_service.dart';
import 'start_community_wizard.dart';

class CommunityModel {
  final String id;
  final String? creatorId;
  final String name;
  final String description;
  final String category;
  final List<String> topics;
  final String stats;
  final String avatarText;
  final Color avatarBgColor;
  final IconData? icon;
  final String type; // Added
  final bool isMature; // Added
  final String? chatRoomId; // Added
  bool isJoined;
  bool isChatParticipant;

  CommunityModel({
    required this.id,
    this.creatorId,
    required this.name,
    required this.description,
    required this.category,
    List<String>? topics,
    required this.stats,
    required this.avatarText,
    required this.avatarBgColor,
    this.icon,
    this.type = 'Public', // Default
    this.isMature = false, // Default
    this.chatRoomId,
    this.isJoined = false,
    this.isChatParticipant = false,
  }) : topics = topics ?? [category];

  String get displayName => name.startsWith('c/') ? name.substring(2) : name;
  String get prefixedName => name.startsWith('c/') ? name : 'c/$name';
}

class DiscoverCommunitiesView extends StatefulWidget {
  final List<CreatedCommunityData> userCommunities;
  final VoidCallback? onStartCommunity;
  final ValueChanged<CommunityModel>? onCommunityTap;
  final VoidCallback? onOpenDrawer;
  final VoidCallback? onCommunityJoinedChanged;

  const DiscoverCommunitiesView({
    super.key,
    this.userCommunities = const [],
    this.onStartCommunity,
    this.onCommunityTap,
    this.onOpenDrawer,
    this.onCommunityJoinedChanged,
  });

  @override
  State<DiscoverCommunitiesView> createState() =>
      _DiscoverCommunitiesViewState();
}

class _DiscoverCommunitiesViewState extends State<DiscoverCommunitiesView> {
  String _selectedTopic = 'All';
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();
  bool _isLoading = false;
  List<CommunityModel> _communities = [];

  @override
  void initState() {
    super.initState();
    _loadCommunities();
  }

  Future<void> _loadCommunities() async {
    setState(() => _isLoading = true);
    try {
      AccountRepository? repo;
      try {
        repo = context.read<AccountRepository>();
      } catch (_) {
        repo = null;
      }

      if (repo == null) {
        setState(() => _isLoading = false);
        return;
      }

      final data = await repo.fetchCommunities();

      if (!mounted) return;

      setState(() {
        _communities = data.map((c) {
          final rawName = c['name'] as String;
          final name = rawName.startsWith('c/') ? rawName.substring(2) : rawName;
          final rawTopics = (c['topics'] as List?)?.map((e) => e.toString()).toList() ?? ['General'];
          
          // Extract chatRoomId from the joined chat_rooms table
          String? chatId;
          final chatRooms = c['chat_rooms'];
          if (chatRooms is List && chatRooms.isNotEmpty) {
            chatId = chatRooms.first['id']?.toString();
          } else if (chatRooms is Map) {
            chatId = chatRooms['id']?.toString();
          }

          return CommunityModel(
            id: c['id'] as String,
            creatorId: c['creator_id'] as String?,
            name: name,
            description: c['description'] as String? ?? '',
            category: rawTopics.firstOrNull ?? 'General',
            topics: rawTopics,
            stats: '${c['type'] ?? 'Public'} · ${c['is_mature'] == true ? '18+' : 'All ages'}',
            avatarText: name.isNotEmpty ? name.substring(0, 1).toUpperCase() : 'C',
            avatarBgColor: const Color(0xFF184938),
            type: c['type'] as String? ?? 'Public',
            isMature: c['is_mature'] == true,
            isJoined: c['isJoined'] == true,
            chatRoomId: chatId,
            isChatParticipant: c['isChatParticipant'] == true,
          );
        }).toList();
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<CommunityModel> get _allCommunities {
    final list = <CommunityModel>[];

    // Add communities from repository
    list.addAll(_communities);

    // Add user's newly created communities if not already present
    for (var created in widget.userCommunities) {
      final rawName = created.name;
      final name = rawName.startsWith('c/') ? rawName.substring(2) : rawName;
      if (!list.any((c) =>
          c.id == created.id ||
          c.name == name ||
          c.name == created.name ||
          c.name == 'c/$name')) {
        final rawTopics = created.topics.isNotEmpty ? created.topics : ['General'];
        list.add(CommunityModel(
          id: created.id,
          creatorId: created.creatorId,
          name: name,
          description: created.description,
          category: rawTopics.firstOrNull ?? 'General',
          topics: rawTopics,
          stats: '${created.type} · ${created.isMature ? '18+' : 'All ages'}',
          avatarText:
              name.isNotEmpty ? name.substring(0, 1).toUpperCase() : 'C',
          avatarBgColor: const Color(0xFF184938),
          type: created.type,
          isMature: created.isMature,
          isJoined: true,
          isChatParticipant: false,
        ));
      }
    }

    return list;
  }

  List<String> get _topics {
    final set = LinkedHashSet<String>();
    set.add('All');
    for (final c in _allCommunities) {
      for (final t in c.topics) {
        if (t.trim().isNotEmpty) {
          set.add(t.trim());
        }
      }
    }
    return set.toList();
  }

  List<CommunityModel> get _filteredCommunities {
    return _allCommunities.where((community) {
      // Filter by Topic accurately across all community topics
      if (_selectedTopic != 'All') {
        final matchesTopic = community.topics.any((t) =>
            t.toLowerCase() == _selectedTopic.toLowerCase() ||
            t.toLowerCase().contains(_selectedTopic.toLowerCase()) ||
            _selectedTopic.toLowerCase().contains(t.toLowerCase()));
        if (!matchesTopic) {
          return false;
        }
      }

      // Filter by Search Query
      if (_searchQuery.trim().isNotEmpty) {
        var query = _searchQuery.toLowerCase().trim();
        if (query.startsWith('c/')) {
          query = query.substring(2);
        }
        final matchName = community.name.toLowerCase().contains(query);
        final matchDesc = community.description.toLowerCase().contains(query);
        final matchTopic = community.topics.any((t) => t.toLowerCase().contains(query));
        return matchName || matchDesc || matchTopic;
      }

      return true;
    }).toList();
  }

  Future<void> _toggleJoin(CommunityModel community) async {
    final originalJoinedState = community.isJoined;

    setState(() {
      community.isJoined = !community.isJoined;
      if (!community.isJoined) {
        community.isChatParticipant = false;
      }
    });

    AccountRepository? repo;
    try {
      repo = context.read<AccountRepository>();
    } catch (_) {
      repo = null;
    }

    try {
      if (repo != null) {
        if (community.isJoined) {
          await repo.joinCommunity(community.id);
        } else {
          await repo.leaveCommunity(community.id);
          // Refresh chat rooms to remove the room if the user was in it
          await ChatService().refreshChatRooms();
        }
      }

      if (!mounted) return;

      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            community.isJoined
                ? 'Joined ${community.displayName}'
                : 'Left ${community.displayName}',
            style: GoogleFonts.inter(fontWeight: FontWeight.w600),
          ),
          backgroundColor: community.isJoined
              ? const Color(0xFF184938)
              : const Color(0xFF5E7065),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );

      // Trigger a refresh in parent if needed
      widget.onCommunityJoinedChanged?.call();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        community.isJoined = originalJoinedState;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Failed to ${originalJoinedState ? 'leave' : 'join'} ${community.displayName}',
            style: GoogleFonts.inter(fontWeight: FontWeight.w600),
          ),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  void _openChat(CommunityModel community) async {
    if (community.chatRoomId == null) return;

    try {
      final repo = context.read<AccountRepository>();
      
      // If we don't know for sure they are a participant, check or auto-join
      if (!community.isChatParticipant) {
        // Double check server-side for robustness across devices
        final isParticipant = await repo.isChatParticipant(community.chatRoomId!);
        
        if (!isParticipant) {
          // Auto-join community chat if they are already in the community but clicked chat
          await repo.joinCommunityChat(community.id);
          // Ensure local ChatService is updated so the room shows up in the chat list
          await ChatService().refreshChatRooms();
        }
        
        // Update local model state
        setState(() {
          community.isChatParticipant = true;
        });
      }
      
      if (!mounted) return;
      
      final chatParticipant = ChatParticipant(
        id: 'community_${community.id}',
        username: community.prefixedName,
      );

      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => ChatPage(
            roomId: community.chatRoomId!,
            otherParticipant: chatParticipant,
            roomName: community.prefixedName,
            isGroup: true,
            communityId: community.id,
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to open chat: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final filteredList = _filteredCommunities;

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 20.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Row
          Row(
            children: [
              IconButton(
                icon: const Icon(
                  Icons.menu_rounded,
                  color: Color(0xFF152C22),
                  size: 24,
                ),
                onPressed: widget.onOpenDrawer ??
                    () => Scaffold.of(context).openDrawer(),
                tooltip: 'Open Menu',
              ),
              const SizedBox(width: 8.0),
              Expanded(
                child: Text(
                  'Discover communities',
                  style: GoogleFonts.manrope(
                    fontSize: 24.0,
                    fontWeight: FontWeight.w800,
                    color: const Color(0xFF152C22),
                    letterSpacing: -0.4,
                  ),
                ),
              ),
              if (widget.onStartCommunity != null) ...[
                const SizedBox(width: 12.0),
                ElevatedButton.icon(
                  onPressed: widget.onStartCommunity,
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: Text(
                    'Create',
                    style: GoogleFonts.manrope(
                      fontSize: 12.0,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF184938),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14.0,
                      vertical: 10.0,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12.0),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 20.0),

          // Search Input Bar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14.0, vertical: 2.0),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14.0),
              border: Border.all(color: const Color(0xFFE5EBE6)),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x06000000),
                  blurRadius: 6,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.search_rounded,
                  color: Color(0xFF8A998E),
                  size: 20,
                ),
                const SizedBox(width: 10.0),
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    onChanged: (val) {
                      setState(() {
                        _searchQuery = val;
                      });
                    },
                    style: GoogleFonts.inter(
                      fontSize: 13.0,
                      color: const Color(0xFF152C22),
                    ),
                    decoration: InputDecoration(
                      hintText: 'Search communities, topics, or keywords...',
                      hintStyle: GoogleFonts.inter(
                        fontSize: 13.0,
                        color: const Color(0xFF8A998E),
                      ),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 12.0),
                    ),
                  ),
                ),
                if (_searchQuery.isNotEmpty)
                  GestureDetector(
                    onTap: () {
                      _searchController.clear();
                      setState(() {
                        _searchQuery = '';
                      });
                    },
                    child: const Icon(
                      Icons.close_rounded,
                      color: Color(0xFF8A998E),
                      size: 18,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 24.0),

          // Explore communities by topic
          Text(
            'Explore communities by topic',
            style: GoogleFonts.manrope(
              fontSize: 15.0,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF152C22),
            ),
          ),
          const SizedBox(height: 12.0),

          // Horizontal Topic Chips List
          SizedBox(
            height: 38,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _topics.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8.0),
              itemBuilder: (context, index) {
                final topic = _topics[index];
                final isSelected = _selectedTopic == topic;

                return GestureDetector(
                  onTap: () {
                    setState(() {
                      _selectedTopic = topic;
                    });
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16.0,
                      vertical: 8.0,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? const Color(0xFF184938)
                          : Colors.white,
                      borderRadius: BorderRadius.circular(20.0),
                      border: Border.all(
                        color: isSelected
                            ? const Color(0xFF184938)
                            : const Color(0xFFE5EBE6),
                      ),
                    ),
                    child: Text(
                      topic,
                      style: GoogleFonts.inter(
                        fontSize: 12.0,
                        fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                        color: isSelected ? Colors.white : const Color(0xFF3B4D42),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 28.0),

          // Recommended for you Section
          Text(
            'Recommended for you',
            style: GoogleFonts.manrope(
              fontSize: 16.0,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF152C22),
            ),
          ),
          const SizedBox(height: 14.0),

          if (_isLoading)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(32.0),
                child: CircularProgressIndicator(
                  color: Color(0xFF184938),
                ),
              ),
            )
          else if (filteredList.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(32.0),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16.0),
                border: Border.all(color: const Color(0xFFE5EBE6)),
              ),
              child: Column(
                children: [
                  const Icon(
                    Icons.search_off_rounded,
                    size: 40,
                    color: Color(0xFF8A998E),
                  ),
                  const SizedBox(height: 12.0),
                  Text(
                    'No communities found',
                    style: GoogleFonts.manrope(
                      fontSize: 15.0,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF152C22),
                    ),
                  ),
                  const SizedBox(height: 4.0),
                  Text(
                    'Try searching with a different term or select another topic.',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      fontSize: 12.0,
                      color: const Color(0xFF75877C),
                    ),
                  ),
                ],
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: filteredList.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12.0),
              itemBuilder: (context, index) {
                final community = filteredList[index];
                return _buildCommunityCard(community);
              },
            ),

          const SizedBox(height: 32.0),
        ],
      ),
    );
  }

  Widget _buildCommunityCard(CommunityModel community) {
    return GestureDetector(
      onTap: () => widget.onCommunityTap?.call(community),
      child: Container(
        padding: const EdgeInsets.all(16.0),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16.0),
          border: Border.all(color: const Color(0xFFE5EBE6)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x06000000),
              blurRadius: 6,
              offset: Offset(0, 2),
            ),
          ],
        ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // Avatar Badge
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: community.avatarBgColor,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: community.icon != null
                    ? Icon(
                        community.icon,
                        color: Colors.white,
                        size: 20,
                      )
                    : Text(
                        community.avatarText,
                        style: GoogleFonts.manrope(
                          fontSize: 15.0,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
              ),
              const SizedBox(width: 14.0),

              // Title and Visitors Stats
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      community.displayName,
                      style: GoogleFonts.manrope(
                        fontSize: 15.0,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF152C22),
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2.0),
                    Text(
                      community.stats,
                      style: GoogleFonts.inter(
                        fontSize: 11.0,
                        color: const Color(0xFF75877C),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10.0),

              // Chat button for joined communities
              if (community.isJoined && community.chatRoomId != null)
                IconButton(
                  onPressed: () => _openChat(community),
                  icon: Icon(
                    community.isChatParticipant
                        ? Icons.chat_bubble_rounded
                        : Icons.chat_bubble_outline_rounded,
                    color: const Color(0xFF184938),
                    size: 20,
                  ),
                  tooltip: community.isChatParticipant ? 'Open Chat' : 'Join Chat',
                ),

              const SizedBox(width: 4.0),

              // Join / Joined Button
              OutlinedButton(
                onPressed: () => _toggleJoin(community),
                style: OutlinedButton.styleFrom(
                  backgroundColor: community.isJoined
                      ? const Color(0xFFEEF5EF)
                      : const Color(0xFF184938),
                  foregroundColor: community.isJoined
                      ? const Color(0xFF184938)
                      : Colors.white,
                  side: BorderSide(
                    color: community.isJoined
                        ? const Color(0xFF86CE90)
                        : const Color(0xFF184938),
                  ),
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18.0,
                    vertical: 8.0,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20.0),
                  ),
                ),
                child: Text(
                  community.isJoined ? 'Joined ✓' : 'Join',
                  style: GoogleFonts.inter(
                    fontSize: 12.0,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10.0),

          // Short Description
          Text(
            community.description,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              fontSize: 12.0,
              color: const Color(0xFF5E7065),
              height: 1.35,
            ),
          ),
        ],
      ),
    ),
  );
}
}
