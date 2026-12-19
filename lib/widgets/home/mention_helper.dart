import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

enum MentionType { community, friend }

class MentionOption {
  final String id;
  final String displayName;
  final String mentionText; // e.g. "@c/Cycling Enthusiasts" or "@john_doe"
  final MentionType type;
  final String? avatarUrl;
  final String? subtitle;

  const MentionOption({
    required this.id,
    required this.displayName,
    required this.mentionText,
    required this.type,
    this.avatarUrl,
    this.subtitle,
  });
}

class MentionQuery {
  final String query;
  final TextRange range;

  const MentionQuery({
    required this.query,
    required this.range,
  });
}

/// Detects if cursor is currently positioned after an '@' token
MentionQuery? getActiveMentionQuery(TextEditingController controller) {
  final text = controller.text;
  final selection = controller.selection;

  if (!selection.isValid || selection.baseOffset != selection.extentOffset) {
    return null;
  }

  final cursorPosition = selection.baseOffset;
  if (cursorPosition <= 0 || cursorPosition > text.length) return null;

  final textBeforeCursor = text.substring(0, cursorPosition);
  final lastAtIndex = textBeforeCursor.lastIndexOf('@');
  if (lastAtIndex == -1) return null;

  // Check character preceding '@' (must be space, start of line, or punctuation)
  if (lastAtIndex > 0) {
    final charBeforeAt = textBeforeCursor[lastAtIndex - 1];
    if (!RegExp(r'[\s\n\(\)\[\]\{\},.]').hasMatch(charBeforeAt)) {
      return null;
    }
  }

  final queryText = textBeforeCursor.substring(lastAtIndex + 1);
  if (queryText.contains('\n')) return null;

  return MentionQuery(
    query: queryText,
    range: TextRange(start: lastAtIndex, end: cursorPosition),
  );
}

/// Replaces the active mention query range in [controller] with the selected [option]
void applyMentionSelection({
  required TextEditingController controller,
  required MentionOption option,
  required MentionQuery query,
}) {
  final text = controller.text;
  final insertText = '${option.mentionText} ';
  final newText = text.replaceRange(query.range.start, query.range.end, insertText);
  final newCursorPosition = query.range.start + insertText.length;

  controller.value = TextEditingValue(
    text: newText,
    selection: TextSelection.collapsed(offset: newCursorPosition),
  );
}

/// Parses text containing mentions (e.g. @c/Community or @user) into rich TextSpans
List<InlineSpan> buildMentionTextSpans({
  required String text,
  required TextStyle defaultStyle,
  required TextStyle mentionStyle,
  Function(String mention)? onMentionTap,
}) {
  final List<InlineSpan> spans = [];
  final RegExp mentionRegex = RegExp(r'(@c\/[^\s@,.:;!?]+|@[A-Za-z0-9._\-]+)');
  int start = 0;

  for (final Match match in mentionRegex.allMatches(text)) {
    if (match.start > start) {
      spans.add(TextSpan(
        text: text.substring(start, match.start),
        style: defaultStyle,
      ));
    }
    final String mentionStr = match.group(0)!;
    spans.add(
      TextSpan(
        text: mentionStr,
        style: mentionStyle,
        recognizer: onMentionTap != null
            ? (TapGestureRecognizer()..onTap = () => onMentionTap(mentionStr))
            : null,
      ),
    );
    start = match.end;
  }

  if (start < text.length) {
    spans.add(TextSpan(
      text: text.substring(start),
      style: defaultStyle,
    ));
  }

  return spans;
}

/// Popup Overlay listing matching mention candidates (Communities & Friends)
class MentionOverlay extends StatelessWidget {
  final List<MentionOption> options;
  final ValueChanged<MentionOption> onSelect;
  final double maxHeight;

  const MentionOverlay({
    super.key,
    required this.options,
    required this.onSelect,
    this.maxHeight = 220.0,
  });

  @override
  Widget build(BuildContext context) {
    if (options.isEmpty) return const SizedBox.shrink();

    return Container(
      constraints: BoxConstraints(maxHeight: maxHeight),
      margin: const EdgeInsets.symmetric(vertical: 6.0),
      decoration: BoxDecoration(
        color: const Color(0xFF1E2822), // Dark sleek overlay background
        borderRadius: BorderRadius.circular(12.0),
        border: Border.all(color: const Color(0xFF2C3B32), width: 1.0),
        boxShadow: const [
          BoxShadow(
            color: Colors.black38,
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12.0),
        child: ListView.separated(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: 4.0),
          itemCount: options.length,
          separatorBuilder: (context, index) => const Divider(
            height: 1,
            color: Color(0xFF2C3B32),
          ),
          itemBuilder: (context, index) {
            final option = options[index];
            final bool isCommunity = option.type == MentionType.community;

            return Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () => onSelect(option),
                hoverColor: Colors.white10,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 10.0),
                  child: Row(
                    children: [
                      // Avatar / Icon Container
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: isCommunity ? const Color(0xFF184938) : const Color(0xFF2A4234),
                        ),
                        child: Center(
                          child: Icon(
                            isCommunity ? Icons.groups_rounded : Icons.person_rounded,
                            size: 20,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12.0),

                      // Name & Subtitle
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              option.mentionText,
                              style: GoogleFonts.inter(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (option.subtitle != null && option.subtitle!.isNotEmpty) ...[
                              const SizedBox(height: 2.0),
                              Text(
                                option.subtitle!,
                                style: GoogleFonts.inter(
                                  fontSize: 11.5,
                                  color: const Color(0xFF9EACA2),
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
