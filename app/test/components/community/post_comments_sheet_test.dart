import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/community/post_comments_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';

Widget _host({
  required Widget child,
  double textScale = 1.0,
}) {
  return MaterialApp(
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('ro'),
    builder: (context, appChild) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(textScale),
      ),
      child: appChild!,
    ),
    home: Scaffold(body: child),
  );
}

List<PostComment> _makeComments(int count) => List.generate(
  count,
  (i) => PostComment(
    id: 'c-$i',
    authorName: i == 0 ? 'Ioana M.' : 'Drumeț $i',
    created: DateTime.now().subtract(Duration(hours: i + 1)),
    text: 'Comentariu de test #$i pe Valea Cerbului.',
    likeCount: 12 - (i % 5),
    likedByMe: i == 0,
  ),
);

void main() {
  group('PostCommentsSheet (E06)', () {
    testWidgets('uses Romanian ICU plural for 24, 3, 1, and 0 comments', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          child: PostCommentsSheet(
            initialComments: _makeComments(24),
            currentUserName: 'Grigore',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('24 de comentarii'), findsOneWidget);

      await tester.pumpWidget(
        _host(child: PostCommentsSheet(initialComments: _makeComments(3))),
      );
      await tester.pumpAndSettle();
      expect(find.text('3 comentarii'), findsOneWidget);

      await tester.pumpWidget(
        _host(child: PostCommentsSheet(initialComments: _makeComments(1))),
      );
      await tester.pumpAndSettle();
      expect(find.text('1 comentariu'), findsOneWidget);

      await tester.pumpWidget(
        _host(child: const PostCommentsSheet(initialComments: [])),
      );
      await tester.pumpAndSettle();
      expect(find.text('0 comentarii'), findsOneWidget);
      expect(find.text('Niciun comentariu până acum'), findsOneWidget);
    });

    testWidgets('toggles comment heart state, reply target, and submits new comment', (
      tester,
    ) async {
      PostComment? toggled;
      String? submittedText;
      PostComment? submittedReplyTo;

      await tester.pumpWidget(
        _host(
          child: PostCommentsSheet(
            initialComments: _makeComments(2),
            currentUserName: 'Grigore',
            onToggleLike: (c) => toggled = c,
            onSubmitComment: (text, replyTo) {
              submittedText = text;
              submittedReplyTo = replyTo;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // First comment starts liked in HiikoTokens.record.
      final firstHeart = tester.widget<Icon>(
        find.descendant(
          of: find.byKey(const Key('post-comment-like-c-0')),
          matching: find.byType(Icon),
        ),
      );
      expect(firstHeart.icon, Icons.favorite);
      expect(firstHeart.color, HiikoTokens.record);

      // Tap second comment's heart to like it.
      await tester.tap(find.byKey(const Key('post-comment-like-c-1')));
      await tester.pumpAndSettle();
      expect(toggled?.id, 'c-1');
      expect(toggled?.likedByMe, isTrue);

      // Tap "Răspunde" on first comment.
      await tester.tap(find.byKey(const Key('post-comment-reply-c-0')));
      await tester.pumpAndSettle();
      expect(find.text('Răspunde lui Ioana M.…'), findsWidgets);

      // Type and send new comment.
      await tester.enterText(
        find.byKey(const Key('post-comments-input')),
        'Mulțumesc de pont!',
      );
      await tester.tap(find.byKey(const Key('post-comments-send-btn')));
      await tester.pumpAndSettle();

      expect(submittedText, 'Mulțumesc de pont!');
      expect(submittedReplyTo?.id, 'c-0');
      expect(find.text('Mulțumesc de pont!'), findsOneWidget);
      expect(find.text('3 comentarii'), findsOneWidget);
    });

    testWidgets('zero overflow at 320x568 @ 1.3x text scale', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _host(
          textScale: 1.3,
          child: PostCommentsSheet(
            initialComments: _makeComments(6),
            currentUserName: 'Grigore',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('post-comments-sheet')), findsOneWidget);
    });
  });
}
