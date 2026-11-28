import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/trail/page/trail_photo_strip.dart';
import 'package:hiiko/components/trail/photo_collage.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/routes/photo_gallery_screen.dart';

Trail _sampleTrail() => Trail(
  id: 'tr-photo-1',
  name: 'Bucegi',
  created: DateTime.utc(2026, 1, 1),
  updated: DateTime.utc(2026, 1, 1),
);

Widget _wrap(List<String> photoUrls) => MaterialApp(
  localizationsDelegates: const [
    AppLocalizations.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  supportedLocales: AppLocalizations.supportedLocales,
  locale: const Locale('en'),
  home: Scaffold(
    body: TrailPhotoStrip(trail: _sampleTrail(), photoUrls: photoUrls),
  ),
);

void main() {
  testWidgets('hides cleanly when photoUrls is empty', (tester) async {
    await tester.pumpWidget(_wrap(const []));
    final l10n = lookupAppLocalizations(const Locale('en'));
    expect(find.text(l10n.trail_photos_title), findsNothing);
  });

  testWidgets(
    'shows up to 3 thumbnails and pushes PhotoGalleryScreen on All tap',
    (tester) async {
      final urls = [
        'https://example.com/1.jpg',
        'https://example.com/2.jpg',
        'https://example.com/3.jpg',
        'https://example.com/4.jpg',
      ];
      await tester.pumpWidget(_wrap(urls));
      final l10n = lookupAppLocalizations(const Locale('en'));

      expect(find.text(l10n.trail_photos_title), findsOneWidget);
      expect(find.text(l10n.trail_photos_all(4)), findsOneWidget);
      expect(find.byKey(const ValueKey('trail-photo-thumb-0')), findsOneWidget);
      expect(find.byKey(const ValueKey('trail-photo-thumb-1')), findsOneWidget);
      expect(find.byKey(const ValueKey('trail-photo-thumb-2')), findsOneWidget);
      expect(find.byKey(const ValueKey('trail-photo-thumb-3')), findsNothing);

      await tester.tap(find.text(l10n.trail_photos_all(4)));
      await tester.pumpAndSettle();
      expect(find.byType(PhotoGalleryScreen), findsOneWidget);
    },
  );

  testWidgets(
    'gallery opened from TrailPhotoStrip shows credit chip for matching photo',
    (tester) async {
      final urls = [
        'https://trasee.skillfy.ro/api/files/trails/t1/p1.jpg?thumb=1200x0',
      ];
      const credits = [
        PhotoCredit(
          file: 'p1.jpg',
          author: 'Ana',
          license: 'CC BY 4.0',
          sourceUrl: 'https://commons.wikimedia.org/wiki/File:P1.jpg',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ro'),
          home: Scaffold(
            body: TrailPhotoStrip(
              trail: _sampleTrail(),
              photoUrls: urls,
              credits: credits,
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const ValueKey('trail-photo-thumb-0')));
      await tester.pumpAndSettle();

      expect(find.byType(PhotoGalleryScreen), findsOneWidget);
      expect(find.byKey(const ValueKey('gallery-photo-credit-0')), findsOneWidget);
      expect(find.text('Foto: Ana · CC BY 4.0'), findsOneWidget);
    },
  );

  testWidgets(
    'PhotoGalleryScreen shows license-only/source-only credit and ignores unsafe URL',
    (tester) async {
      Uri? launched;
      final photos = [
        const PhotoSource.network(
          'https://example.com/1.jpg',
          credit: PhotoCredit(
            file: '1.jpg',
            author: '',
            license: 'CC BY-SA 4.0',
            sourceUrl: 'javascript:alert(1)',
          ),
        ),
        const PhotoSource.network(
          'https://example.com/2.jpg',
          credit: PhotoCredit(
            file: '2.jpg',
            author: '',
            license: '',
            sourceName: 'Carpati.org',
            sourceUrl: 'https://carpati.org/foto/2',
          ),
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ro'),
          home: PhotoGalleryScreen(
            photos: photos,
            initialIndex: 0,
            title: 'Test',
            urlLauncher: (uri) async {
              launched = uri;
              return true;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('gallery-photo-credit-0')), findsOneWidget);
      expect(find.text('Foto: CC BY-SA 4.0'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('gallery-photo-credit-0')));
      await tester.pumpAndSettle();
      expect(launched, isNull);
    },
  );
}
