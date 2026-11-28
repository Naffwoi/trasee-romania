import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/app_notification.dart';

void main() {
  group('AppNotification.fromJson', () {
    test('parses expand.author and coerces metadata values to String', () {
      final n = AppNotification.fromJson({
        'id': 'notif-1',
        'type': 'trail_like',
        'seen': false,
        'created': '2026-11-20 09:11:57.123Z',
        'author': 'actor-1',
        'metadata': {
          'trail_id': 'abc',
          'trail_name': 'Creasta Pietrei Craiului',
          'count': 42,
          'flag': true,
          'empty_null': null,
        },
        'expand': {
          'author': {
            'id': 'actor-1',
            'username': 'Ana Pop',
            'preferred_username': 'ana',
            'domain': 'trasee.skillfy.ro',
            'icon': 'https://example.com/ana.png',
          },
        },
      });

      expect(n.id, 'notif-1');
      expect(n.type, AppNotificationType.trailLike);
      expect(n.seen, isFalse);
      expect(n.authorName, 'Ana Pop');
      expect(n.authorHandle, '@ana@trasee.skillfy.ro');
      expect(n.authorAvatar, 'https://example.com/ana.png');
      expect(n.metadata['trail_id'], 'abc');
      expect(n.metadata['trail_name'], 'Creasta Pietrei Craiului');
      expect(n.metadata['count'], '42');
      expect(n.metadata['flag'], 'true');
      expect(n.metadata.containsKey('empty_null'), isFalse);
      expect(n.created.toUtc().year, 2026);
    });

    test('handles missing expand.author, null metadata, and unknown type', () {
      final n = AppNotification.fromJson({
        'id': 'notif-2',
        'type': 'some_future_event',
        'seen': null,
        'metadata': null,
        'created': '2026-11-20T10:00:00Z',
      });

      expect(n.id, 'notif-2');
      expect(n.type, AppNotificationType.unknown);
      expect(n.authorName, '');
      expect(n.authorHandle, '');
      expect(n.authorAvatar, isNull);
      expect(n.metadata, isEmpty);
      expect(n.seen, isFalse);
    });

    test('formats local authorHandle without domain when domain is empty', () {
      final n = AppNotification.fromJson({
        'id': 'notif-3',
        'type': 'new_follower',
        'seen': true,
        'created': '2026-11-20T10:00:00Z',
        'expand': {
          'author': {
            'id': 'actor-2',
            'username': 'Ion',
            'preferred_username': 'ion',
            'domain': '',
            'icon': '',
          },
        },
      });

      expect(n.authorHandle, '@ion');
      expect(n.authorAvatar, isNull);
      expect(n.seen, isTrue);
    });
  });

  group('notificationTarget', () {
    AppNotification makeNotif(
      AppNotificationType type, {
      Map<String, String> metadata = const {},
      String authorHandle = '@ana',
    }) {
      return AppNotification(
        id: 'n1',
        type: type,
        authorName: 'Ana',
        authorHandle: authorHandle,
        authorAvatar: null,
        metadata: metadata,
        seen: false,
        created: DateTime.utc(2026, 11, 20),
      );
    }

    test('maps trail_id-based types to /trail/<trail_id> only', () {
      const trailTypes = [
        AppNotificationType.trailLike,
        AppNotificationType.trailComment,
        AppNotificationType.summitLogCreate,
        AppNotificationType.commentMention,
        AppNotificationType.trailMention,
        AppNotificationType.summitLogMention,
      ];

      for (final type in trailTypes) {
        expect(
          notificationTarget(makeNotif(type, metadata: {'trail_id': 'abc'})),
          '/trail/abc',
          reason: '$type with trail_id',
        );
        expect(
          notificationTarget(makeNotif(type, metadata: {'id': 'only-id'})),
          type == AppNotificationType.trailMention ? '/trail/only-id' : isNull,
          reason: 'only trailMention falls back to metadata[id] ($type)',
        );
        expect(
          notificationTarget(makeNotif(type, metadata: {'trail_id': ''})),
          isNull,
          reason: '$type with empty trail_id',
        );
      }
    });

    test('maps newFollower to /profile/<follower> or authorHandle fallback', () {
      expect(
        notificationTarget(
          makeNotif(
            AppNotificationType.newFollower,
            metadata: {'follower': '@mihai@remote.ro'},
            authorHandle: '@ana',
          ),
        ),
        '/profile/@mihai@remote.ro',
      );
      expect(
        notificationTarget(
          makeNotif(
            AppNotificationType.newFollower,
            metadata: {'follower': ''},
            authorHandle: '@ana',
          ),
        ),
        '/profile/@ana',
      );
      expect(
        notificationTarget(
          makeNotif(
            AppNotificationType.newFollower,
            metadata: const {},
            authorHandle: '',
          ),
        ),
        isNull,
      );
    });

    test('maps trailShare to /trail/<id ?? trail_id>', () {
      expect(
        notificationTarget(
          makeNotif(
            AppNotificationType.trailShare,
            metadata: {'id': 'tr-1', 'trail_id': 'tr-2'},
          ),
        ),
        '/trail/tr-1',
      );
      expect(
        notificationTarget(
          makeNotif(
            AppNotificationType.trailShare,
            metadata: {'trail_id': 'tr-2'},
          ),
        ),
        '/trail/tr-2',
      );
      expect(
        notificationTarget(makeNotif(AppNotificationType.trailShare)),
        isNull,
      );
    });

    test('maps listShare to /list/<id> and unknown to null', () {
      expect(
        notificationTarget(
          makeNotif(AppNotificationType.listShare, metadata: {'id': 'lst-9'}),
        ),
        '/list/lst-9',
      );
      expect(
        notificationTarget(makeNotif(AppNotificationType.listShare)),
        isNull,
      );
      expect(
        notificationTarget(
          makeNotif(
            AppNotificationType.unknown,
            metadata: {'id': 'x', 'trail_id': 'y'},
          ),
        ),
        isNull,
      );
    });
  });

  group('notificationText', () {
    final l10nRo = lookupAppLocalizations(const Locale('ro'));
    final l10nEn = lookupAppLocalizations(const Locale('en'));

    AppNotification makeNotif(
      AppNotificationType type, {
      String authorName = 'Ana',
      Map<String, String> metadata = const {'trail_name': 'Vf. Omu'},
    }) {
      return AppNotification(
        id: 'n1',
        type: type,
        authorName: authorName,
        authorHandle: '@ana',
        authorAvatar: null,
        metadata: metadata,
        seen: false,
        created: DateTime.utc(2026, 11, 20),
      );
    }

    test('formats all 9 known types and unknown in ro and en', () {
      expect(
        notificationText(l10nRo, makeNotif(AppNotificationType.trailLike)),
        'Ana ți-a dat Bravo la Vf. Omu',
      );
      expect(
        notificationText(l10nEn, makeNotif(AppNotificationType.trailLike)),
        'Ana cheered Vf. Omu',
      );
      expect(
        notificationText(l10nRo, makeNotif(AppNotificationType.trailComment)),
        'Ana a scris la Vf. Omu',
      );
      expect(
        notificationText(l10nRo, makeNotif(AppNotificationType.newFollower)),
        'Ana te urmărește acum',
      );
      expect(
        notificationText(l10nRo, makeNotif(AppNotificationType.trailShare)),
        'Ana ți-a trimis un traseu',
      );
      expect(
        notificationText(l10nRo, makeNotif(AppNotificationType.listShare)),
        'Ana ți-a trimis o listă',
      );
      expect(
        notificationText(
          l10nRo,
          makeNotif(AppNotificationType.summitLogCreate),
        ),
        'Ana a făcut tura Vf. Omu',
      );
      expect(
        notificationText(l10nRo, makeNotif(AppNotificationType.commentMention)),
        'Ana te-a pomenit la Vf. Omu',
      );
      expect(
        notificationText(l10nRo, makeNotif(AppNotificationType.trailMention)),
        'Ana te-a pomenit la Vf. Omu',
      );
      expect(
        notificationText(
          l10nRo,
          makeNotif(AppNotificationType.summitLogMention),
        ),
        'Ana te-a pomenit la Vf. Omu',
      );
      // trail_mention rows carry {id, author} and no trail name.
      final bare = notificationText(
        l10nRo,
        makeNotif(
          AppNotificationType.trailMention,
          metadata: {'id': 't1', 'author': '@ana@x.ro'},
        ),
      );
      expect(bare.trim(), isNot(endsWith('la')));
      expect(bare, l10nRo.settings_notification_trail_mention);
      expect(
        notificationText(l10nRo, makeNotif(AppNotificationType.unknown)),
        isNotEmpty,
      );
      expect(
        notificationText(
          l10nRo,
          makeNotif(AppNotificationType.unknown, authorName: ''),
        ),
        isNotEmpty,
      );
    });
  });
}
