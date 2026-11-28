import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/models/photo_credit.dart';

void main() {
  group('PhotoCredit', () {
    test('photoCreditsFromJson(null) returns empty list', () {
      expect(photoCreditsFromJson(null), isEmpty);
    });

    test('photoCreditsFromJson parses 1-map list with all 5 fields', () {
      final credits = photoCreditsFromJson([
        {
          'file': 'vf_omu_1.jpg',
          'author': 'Ana Pop',
          'license': 'CC BY 4.0',
          'source_name': 'Wikimedia Commons',
          'source_url': 'https://commons.wikimedia.org/wiki/File:Vf_Omu.jpg',
        },
      ]);

      expect(credits, hasLength(1));
      final c = credits.single;
      expect(c.file, 'vf_omu_1.jpg');
      expect(c.author, 'Ana Pop');
      expect(c.license, 'CC BY 4.0');
      expect(c.sourceName, 'Wikimedia Commons');
      expect(c.sourceUrl, 'https://commons.wikimedia.org/wiki/File:Vf_Omu.jpg');
    });

    test('creditForPhotoUrl matches /<file> and returns null otherwise', () {
      const credits = [
        PhotoCredit(
          file: 'vf_omu_1.jpg',
          author: 'Ana',
          license: 'CC BY 4.0',
        ),
      ];

      expect(
        creditForPhotoUrl(
          'https://trasee.skillfy.ro/api/files/trails/abc123/vf_omu_1.jpg?thumb=1200x0',
          credits,
        )?.author,
        'Ana',
      );
      expect(
        creditForPhotoUrl(
          'https://trasee.skillfy.ro/api/files/trails/abc123/other.jpg',
          credits,
        ),
        isNull,
      );
    });

    test('licenseOrSource returns sourceName when license is empty', () {
      const withSourceOnly = PhotoCredit(
        file: 'p1.jpg',
        author: 'Ion',
        license: '',
        sourceName: 'Wikimedia Commons',
      );
      const withLicense = PhotoCredit(
        file: 'p2.jpg',
        author: 'Ion',
        license: 'CC BY-SA 3.0',
        sourceName: 'Wikimedia Commons',
      );

      expect(withSourceOnly.licenseOrSource, 'Wikimedia Commons');
      expect(withLicense.licenseOrSource, 'CC BY-SA 3.0');
    });

    test('fromJson handles non-string and null fields safely', () {
      final c = PhotoCredit.fromJson({'file': 1, 'author': null});
      expect(c.file, '');
      expect(c.author, '');
      expect(c.license, '');
      expect(c.sourceName, '');
      expect(c.sourceUrl, '');
    });

    test('value equality and hashCode compare all five fields', () {
      const a = PhotoCredit(
        file: 'p1.jpg',
        author: 'Ana',
        license: 'CC BY 4.0',
        sourceName: 'Commons',
        sourceUrl: 'https://commons.wikimedia.org/x',
      );
      const b = PhotoCredit(
        file: 'p1.jpg',
        author: 'Ana',
        license: 'CC BY 4.0',
        sourceName: 'Commons',
        sourceUrl: 'https://commons.wikimedia.org/x',
      );
      const c = PhotoCredit(
        file: 'p2.jpg',
        author: 'Ana',
        license: 'CC BY 4.0',
        sourceName: 'Commons',
        sourceUrl: 'https://commons.wikimedia.org/x',
      );

      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(c)));
    });

    test('safeCreditUri allows only http/https with host', () {
      expect(safeCreditUri('javascript:alert(1)'), isNull);
      expect(safeCreditUri('tel:112'), isNull);
      expect(safeCreditUri(''), isNull);
      expect(safeCreditUri('https://'), isNull);
      expect(
        safeCreditUri('https://commons.wikimedia.org/x'),
        Uri.parse('https://commons.wikimedia.org/x'),
      );
      expect(
        safeCreditUri('http://example.com/photo'),
        Uri.parse('http://example.com/photo'),
      );
    });

    test('creditLabel omits missing parts without trailing separator', () {
      expect(creditLabel(author: 'Ana', license: '', sourceName: ''), 'Ana');
      expect(
        creditLabel(author: 'Ana', license: 'CC BY 4.0', sourceName: ''),
        'Ana · CC BY 4.0',
      );
      expect(
        creditLabel(author: 'Ana', license: '', sourceName: 'Carpati.org'),
        'Ana · Carpati.org',
      );
      expect(
        creditLabel(author: '', license: 'CC BY 4.0', sourceName: ''),
        'CC BY 4.0',
      );
      expect(
        creditLabel(author: '', license: '', sourceName: 'Carpati.org'),
        'Carpati.org',
      );
      expect(creditLabel(author: '', license: '', sourceName: ''), '');
    });

    test('parses and round-trips P-8 extended fields cleanly', () {
      final raw = {
        'file': '',
        'author': 'Alice',
        'license': 'Unsplash License',
        'source_name': 'Unsplash',
        'source_url': 'https://unsplash.com/photos/abc123',
        'author_url': 'https://unsplash.com/@alice',
        'license_url': 'https://unsplash.com/license',
        'notice': 'Cropped for hero banner.',
        'match': 'illustrative',
        'hotlink_required': true,
        'image_url': 'https://images.unsplash.com/photo-123?w=1200',
      };

      final credit = PhotoCredit.fromJson(raw);
      expect(credit.authorUrl, 'https://unsplash.com/@alice');
      expect(credit.licenseUrl, 'https://unsplash.com/license');
      expect(credit.notice, 'Cropped for hero banner.');
      expect(credit.match, 'illustrative');
      expect(credit.hotlinkRequired, isTrue);
      expect(credit.imageUrl, 'https://images.unsplash.com/photo-123?w=1200');
      expect(credit.isIllustrative, isTrue);
      expect(credit.isUnsplash, isTrue);
      expect(credit.isPexels, isFalse);

      final roundTripped = PhotoCredit.fromJson(credit.toJson());
      expect(roundTripped, equals(credit));
      expect(roundTripped.hashCode, equals(credit.hashCode));

      const differentMatch = PhotoCredit(
        file: '',
        author: 'Alice',
        license: 'Unsplash License',
        sourceName: 'Unsplash',
        sourceUrl: 'https://unsplash.com/photos/abc123',
        authorUrl: 'https://unsplash.com/@alice',
        licenseUrl: 'https://unsplash.com/license',
        notice: 'Cropped for hero banner.',
        match: 'place',
        hotlinkRequired: true,
        imageUrl: 'https://images.unsplash.com/photo-123?w=1200',
      );
      expect(credit, isNot(equals(differentMatch)));
      expect(differentMatch.isIllustrative, isFalse);
    });

    test('isUnsplash and isPexels detect source name and hosts accurately', () {
      const unsplashByHost = PhotoCredit(
        file: '',
        author: 'Ana',
        license: '',
        imageUrl: 'https://images.unsplash.com/photo-xyz',
      );
      const pexelsByName = PhotoCredit(
        file: 'p1.jpg',
        author: 'Bob',
        license: 'Pexels License',
        sourceName: 'Pexels',
      );
      const pexelsByHost = PhotoCredit(
        file: 'p2.jpg',
        author: 'Bob',
        license: '',
        sourceUrl: 'https://www.pexels.com/photo/123/',
      );
      const commons = PhotoCredit(
        file: 'p3.jpg',
        author: 'Dan',
        license: 'CC BY 4.0',
        sourceName: 'Wikimedia Commons',
        sourceUrl: 'https://commons.wikimedia.org/wiki/File:X.jpg',
      );

      expect(unsplashByHost.isUnsplash, isTrue);
      expect(unsplashByHost.isPexels, isFalse);
      expect(pexelsByName.isPexels, isTrue);
      expect(pexelsByName.isUnsplash, isFalse);
      expect(pexelsByHost.isPexels, isTrue);
      expect(commons.isUnsplash, isFalse);
      expect(commons.isPexels, isFalse);
    });

    test('withUnsplashUtm appends referral UTM only to unsplash hosts', () {
      final profileUri = withUnsplashUtm('https://unsplash.com/@alice');
      expect(profileUri, isNotNull);
      expect(profileUri!.queryParameters['utm_source'], 'hiiko');
      expect(profileUri.queryParameters['utm_medium'], 'referral');

      final subUri = withUnsplashUtm(
        'https://images.unsplash.com/photo-1?w=1080',
      );
      expect(subUri, isNotNull);
      expect(subUri!.queryParameters['w'], '1080');
      expect(subUri.queryParameters['utm_source'], 'hiiko');
      expect(subUri.queryParameters['utm_medium'], 'referral');

      final nonUnsplash = withUnsplashUtm('https://www.pexels.com/photo/42/');
      expect(nonUnsplash, Uri.parse('https://www.pexels.com/photo/42/'));
      expect(nonUnsplash!.queryParameters, isEmpty);

      expect(withUnsplashUtm('javascript:alert(1)'), isNull);
      expect(withUnsplashUtm(''), isNull);
    });

    test('creditForPhotoUrl matches hotlinked imageUrl as well as /<file>', () {
      const credits = [
        PhotoCredit(
          file: '',
          author: 'Alice',
          license: 'Unsplash License',
          sourceName: 'Unsplash',
          hotlinkRequired: true,
          imageUrl: 'https://images.unsplash.com/photo-99?w=1200',
        ),
      ];

      expect(
        creditForPhotoUrl(
          'https://images.unsplash.com/photo-99?w=1200',
          credits,
        )?.author,
        'Alice',
      );
      expect(
        creditForPhotoUrl(
          'https://images.unsplash.com/photo-other',
          credits,
        ),
        isNull,
      );
    });
  });
}
