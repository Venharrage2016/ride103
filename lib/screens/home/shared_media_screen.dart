import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../models/chat_models.dart';
import '../../services/chat_service.dart';
import 'video_player_screen.dart';

class SharedMediaScreen extends StatefulWidget {
  final String roomId;

  const SharedMediaScreen({super.key, required this.roomId});

  @override
  State<SharedMediaScreen> createState() => _SharedMediaScreenState();
}

class _SharedMediaScreenState extends State<SharedMediaScreen> {
  final ChatService _chatService = ChatService();
  List<ChatMessage> _media = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadMedia();
  }

  Future<void> _loadMedia() async {
    final media = await _chatService.getSharedMedia(widget.roomId);
    if (mounted) {
      setState(() {
        _media = media;
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        title: Text('Shared Media',
            style: GoogleFonts.manrope(
                color: Colors.black, fontWeight: FontWeight.bold)),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded,
              color: Colors.black, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: Color(0xFF184938)))
          : _media.isEmpty
              ? _buildEmptyState()
              : GridView.builder(
                  padding: const EdgeInsets.all(2),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    crossAxisSpacing: 2,
                    mainAxisSpacing: 2,
                  ),
                  itemCount: _media.length,
                  itemBuilder: (context, index) {
                    final item = _media[index];
                    return GestureDetector(
                      onTap: () => _openMedia(item),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Image.network(
                            item.messageType == 'video'
                                ? _getVideoThumbnail(item.content)
                                : item.content,
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stackTrace) =>
                                Container(
                              color: Colors.grey[200],
                              child: const Icon(Icons.broken_image,
                                  color: Colors.grey),
                            ),
                          ),
                          if (item.messageType == 'video')
                            const Center(
                              child: Icon(Icons.play_circle_outline,
                                  color: Colors.white, size: 32),
                            ),
                        ],
                      ),
                    );
                  },
                ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.photo_library_outlined, size: 64, color: Colors.grey[300]),
          const SizedBox(height: 16),
          Text(
            'No shared media yet',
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

  String _getVideoThumbnail(String videoUrl) {
    // In a real app, you'd use a thumbnail generator or have pre-generated thumbnails.
    // For now, we show a placeholder or a play icon overlay.
    return videoUrl; // Using the video URL directly for the network image will likely fail unless it's an image.
  }

  void _openMedia(ChatMessage item) {
    if (item.messageType == 'video') {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => VideoPlayerScreen(url: item.content),
        ),
      );
    } else {
      // Open full screen image
      showDialog(
        context: context,
        builder: (context) => Dialog.fullscreen(
          backgroundColor: Colors.black,
          child: Stack(
            children: [
              InteractiveViewer(
                child: Center(
                  child: Image.network(item.content),
                ),
              ),
              Positioned(
                top: 40,
                left: 20,
                child: IconButton(
                  icon: const Icon(Icons.close, color: Colors.white, size: 30),
                  onPressed: () => Navigator.pop(context),
                ),
              ),
            ],
          ),
        ),
      );
    }
  }
}
