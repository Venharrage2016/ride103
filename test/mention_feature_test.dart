import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:ridewise/services/account_repository.dart';
import 'package:ridewise/services/local_account_service.dart';
import 'package:ridewise/widgets/home/mention_helper.dart';
import 'package:ridewise/widgets/home/create_post_view.dart';
import 'package:ridewise/widgets/home/post_comments_view.dart';
import 'package:ridewise/widgets/home/discover_communities_view.dart';
import 'package:ridewise/widgets/home/start_community_wizard.dart';

void main() {
  group('Mention Helper Unit Tests', () {
    test('getActiveMentionQuery detects mention triggers correctly', () {
      final controller = TextEditingController(text: 'Hello @');
      controller.selection = const TextSelection.collapsed(offset: 7);

      final query = getActiveMentionQuery(controller);
      expect(query, isNotNull);
      expect(query!.query, equals(''));
      expect(query.range, equals(const TextRange(start: 6, end: 7)));
    });

    test('getActiveMentionQuery detects typed query after @', () {
      final controller = TextEditingController(text: 'Check @cyc out');
      controller.selection = const TextSelection.collapsed(offset: 10);

      final query = getActiveMentionQuery(controller);
      expect(query, isNotNull);
      expect(query!.query, equals('cyc'));
      expect(query.range, equals(const TextRange(start: 6, end: 10)));
    });

    test('getActiveMentionQuery ignores email addresses', () {
      final controller = TextEditingController(text: 'contact@domain.com');
      controller.selection = const TextSelection.collapsed(offset: 14);

      final query = getActiveMentionQuery(controller);
      expect(query, isNull);
    });

    test('applyMentionSelection replaces query text with selected mention option', () {
      final controller = TextEditingController(text: 'Hello @cyc!');
      controller.selection = const TextSelection.collapsed(offset: 10);

      final query = getActiveMentionQuery(controller);
      expect(query, isNotNull);

      const option = MentionOption(
        id: '1',
        displayName: 'c/Cycling Club',
        mentionText: '@c/Cycling Club',
        type: MentionType.community,
      );

      applyMentionSelection(
        controller: controller,
        option: option,
        query: query!,
      );

      expect(controller.text, equals('Hello @c/Cycling Club !'));
    });

    test('buildMentionTextSpans parses mentions and normal text correctly', () {
      const text = 'Hello @c/FixieRiders and @john_doe!';
      const defaultStyle = TextStyle(color: Colors.black);
      const mentionStyle = TextStyle(color: Colors.green, fontWeight: FontWeight.bold);

      final spans = buildMentionTextSpans(
        text: text,
        defaultStyle: defaultStyle,
        mentionStyle: mentionStyle,
      );

      expect(spans.length, equals(5));
      expect((spans[0] as TextSpan).text, equals('Hello '));
      expect((spans[1] as TextSpan).text, equals('@c/FixieRiders'));
      expect((spans[2] as TextSpan).text, equals(' and '));
      expect((spans[3] as TextSpan).text, equals('@john_doe'));
      expect((spans[4] as TextSpan).text, equals('!'));
    });
  });

  group('Mention Widget UI Tests', () {
    testWidgets('CreatePostView displays mention overlay when typing @ for joined communities',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CreatePostView(
              userCommunities: const [
                CreatedCommunityData(
                  id: 'c1',
                  creatorId: 'u1',
                  name: 'c/FixieRiders',
                  description: 'Fixie community',
                  type: 'Public',
                  isMature: false,
                  topics: ['Cycling'],
                ),
              ],
              onClose: () {},
              onPostCreated: (_) {},
            ),
          ),
        ),
      );

      // Find body text input
      final bodyField = find.byWidgetPredicate(
        (widget) => widget is TextField && widget.decoration?.hintText == 'Body text (optional)',
      );
      expect(bodyField, findsOneWidget);

      // Type '@' into body text
      await tester.enterText(bodyField, 'Hello @');
      await tester.pumpAndSettle();

      // Mention overlay should appear showing c/FixieRiders
      expect(find.text('@c/FixieRiders'), findsOneWidget);
      expect(find.text('Joined Community'), findsOneWidget);

      // Tap on mention option
      await tester.tap(find.text('@c/FixieRiders'));
      await tester.pumpAndSettle();

      // Body text field should now contain '@c/FixieRiders '
      final textFieldWidget = tester.widget<TextField>(bodyField);
      expect(textFieldWidget.controller!.text, equals('Hello @c/FixieRiders '));
    });

    testWidgets('CreatePostView shows no dummy mention overlay when user has joined no communities',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CreatePostView(
              userCommunities: const [],
              onClose: () {},
              onPostCreated: (_) {},
            ),
          ),
        ),
      );

      final bodyField = find.byWidgetPredicate(
        (widget) => widget is TextField && widget.decoration?.hintText == 'Body text (optional)',
      );

      await tester.enterText(bodyField, 'Hello @');
      await tester.pumpAndSettle();

      // No dummy communities should be found
      expect(find.text('@c/FixieRiders'), findsNothing);
      expect(find.byType(MentionOverlay), findsNothing);
    });
  });
}
