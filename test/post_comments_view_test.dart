import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:ridewise/services/account_repository.dart';
import 'package:ridewise/services/local_account_service.dart';
import 'package:ridewise/widgets/home/post_comments_view.dart';

void main() {
  testWidgets('PostCommentsView renders header, post details, and input bar',
      (WidgetTester tester) async {
    bool backed = false;

    await tester.pumpWidget(
      Provider<AccountRepository>.value(
        value: LocalAccountService(),
        child: MaterialApp(
          home: Scaffold(
            body: PostCommentsView(
              postId: 'post_1',
              communityName: 'c/FixieRiders',
              author: 'u/spokesmith_dan',
              timeAgo: '2d',
              title: 'Best gear ratio for city riding with a few hills?',
              bodyText:
                  'Currently on 48×16 and finding the climbs a little tough. Thinking of switching to 46×17.',
              initialUpvotes: 48,
              initialCommentsCount: 0,
              currentUserHandle: 'spokes_and_coffee',
              onBack: () => backed = true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Header bar & Post title
    expect(find.text('c/FixieRiders'), findsOneWidget);
    expect(find.text('Best gear ratio for city riding with a few hills?'), findsOneWidget);

    // Post action pills & Comment Counter
    expect(find.text('48'), findsOneWidget);
    expect(find.text('Share'), findsOneWidget);
    expect(find.text('0 comments'), findsOneWidget);

    // Bottom input bar
    expect(find.text('Join the conversation'), findsOneWidget);

    // Type a new comment
    final inputField = find.byType(TextField);
    await tester.enterText(inputField, 'Great discussion!');
    await tester.pumpAndSettle();

    // Tap send icon
    await tester.tap(find.byIcon(Icons.send_rounded));
    await tester.pumpAndSettle();

    // Verify comment added with user handle
    expect(find.text('Great discussion!'), findsOneWidget);
    expect(find.text('u/spokes_and_coffee'), findsWidgets);
    expect(find.text('1 comments'), findsOneWidget);
  });
}
