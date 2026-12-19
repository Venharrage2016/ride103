class CommunityPost {
  final String id;
  final String communityId;
  final String communityName;
  final String authorId;
  final String authorName;
  final String authorUsername;
  final String title;
  final String? bodyText;
  final String? imageUrl;
  final String postType;
  final String? linkUrl;
  final List<String>? pollOptions;
  final Map<int, int>? pollResults;
  final int? userPollVote;
  final DateTime createdAt;
  int upvotes;
  int commentsCount;
  bool isUpvoted;
  bool isJoined;

  CommunityPost({
    required this.id,
    required this.communityId,
    required this.communityName,
    required this.authorId,
    required this.authorName,
    required this.authorUsername,
    required this.title,
    this.bodyText,
    this.imageUrl,
    this.postType = 'text',
    this.linkUrl,
    this.pollOptions,
    this.pollResults,
    this.userPollVote,
    required this.createdAt,
    this.upvotes = 0,
    this.commentsCount = 0,
    this.isUpvoted = false,
    this.isJoined = false,
  });

  factory CommunityPost.fromJson(Map<String, dynamic> json) {
    final community = json['communities'] as Map<String, dynamic>?;
    final author = json['profiles'] as Map<String, dynamic>?;

    final rawUsername = author?['username'] ??
        json['author_username'] ??
        json['username'] ??
        '';
    final usernameStr = rawUsername.toString().trim();
    final cleanUsername = usernameStr.startsWith('u/')
        ? usernameStr.substring(2)
        : usernameStr;
    final formattedUsername = cleanUsername.isNotEmpty
        ? 'u/$cleanUsername'
        : 'u/unknown';

    final firstName = author?['first_name'] ?? json['first_name'] ?? '';
    final lastName = author?['last_name'] ?? json['last_name'] ?? '';
    final fullName = '$firstName $lastName'.trim();
    final displayName = formattedUsername != 'u/unknown'
        ? formattedUsername
        : (fullName.isNotEmpty ? fullName : (json['author_name'] ?? 'Unknown'));

    return CommunityPost(
      id: json['id'],
      communityId: json['community_id'] ?? '',
      communityName: community?['name'] ?? json['community_name'] ?? 'Unknown',
      authorId: json['author_id'] ?? '',
      authorName: displayName,
      authorUsername: formattedUsername,
      title: json['title'],
      bodyText: json['body_text'],
      imageUrl: json['image_url'],
      postType: json['post_type'] ?? 'text',
      linkUrl: json['link_url'],
      pollOptions: json['poll_options'] != null
          ? List<String>.from(json['poll_options'])
          : null,
      pollResults: json['poll_results'] != null
          ? (json['poll_results'] as Map).map(
              (k, v) => MapEntry(int.parse(k.toString()), int.parse(v.toString())))
          : null,
      userPollVote: json['user_poll_vote'],
      createdAt: DateTime.parse(json['created_at']),
      upvotes: json['upvotes_count'] is int
          ? json['upvotes_count']
          : (int.tryParse(json['upvotes_count']?.toString() ?? '0') ?? 0),
      commentsCount: json['comments_count'] is int
          ? json['comments_count']
          : (int.tryParse(json['comments_count']?.toString() ?? '0') ?? 0),
      isUpvoted: json['user_has_upvoted'] ?? false,
      isJoined: json['user_is_member'] ?? false,
    );
  }
}
