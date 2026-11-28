// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for German (`de`).
class AppLocalizationsDe extends AppLocalizations {
  AppLocalizationsDe([String locale = 'de']) : super(locale);

  @override
  String get about => 'Über';

  @override
  String get about_discord_subtitle => 'Chat with the community';

  @override
  String get about_github_subtitle => 'Source code, issues and contributions';

  @override
  String get about_license => 'License';

  @override
  String get about_licenses => 'Open source licenses';

  @override
  String get about_privacy_policy => 'Privacy policy';

  @override
  String get about_report_bug => 'Report a bug';

  @override
  String about_version(String version) {
    return 'Version $version';
  }

  @override
  String get appearance => 'Darstellung';

  @override
  String get account => 'Konto';

  @override
  String get account_delete_confirm =>
      'Du bist dabei, dein Konto zu löschen. Alle deine Routen werden ebenfalls gelöscht. Möchtest du fortfahren?';

  @override
  String get account_privacy => 'Privatsphäre des Kontos';

  @override
  String get add_bio => 'Bio hinzufügen';

  @override
  String get add_waypoint => 'Wegpunkt hinzufügen';

  @override
  String get after => 'Nach';

  @override
  String get all => 'Alle';

  @override
  String get altitude => 'Höhe';

  @override
  String get author => 'Autor';

  @override
  String get background_location_body =>
      'hiiko erfasst Standortdaten im Hintergrund, damit deine Tour weiter aufgezeichnet wird, wenn der Bildschirm aus ist oder du die App schließt. Deine Aufzeichnung bleibt auf deinem Gerät, bis du die Tour speicherst.\n\nAndroid bietet das nur in den Systemeinstellungen an: Öffne „Berechtigungen“ → „Standort“ und wähle „Immer zulassen“.';

  @override
  String get background_location_confirm => 'Einstellungen öffnen';

  @override
  String get background_location_title =>
      'Aufzeichnung im Hintergrund fortsetzen';

  @override
  String get basic_info => 'Basisinformation';

  @override
  String get before => 'Vor';

  @override
  String get by => 'von';

  @override
  String get cancel => 'Abbrechen';

  @override
  String get discard => 'Verwerfen';

  @override
  String get discard_trail_confirm =>
      'Diese Route und ihre Änderungen verwerfen?';

  @override
  String card(num n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'Karten',
      one: 'Karte',
    );
    return '$_temp0';
  }

  @override
  String get categories => 'Kategorien';

  @override
  String get category => 'Kategorie';

  @override
  String get change_email => 'Email ändern';

  @override
  String get change_password => 'Passwort ändern';

  @override
  String get clear_all => 'Alle ausblenden';

  @override
  String get close => 'Schließen';

  @override
  String comment(num n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'Kommentare',
      one: 'Kommentar',
    );
    return '$_temp0';
  }

  @override
  String get completed => 'Abgeschlossen';

  @override
  String get completion_status => 'Abschlussstatus';

  @override
  String get couldnt_start_navigation =>
      'Navigation konnte nicht gestartet werden. Prüfe deine Verbindung und versuche es erneut.';

  @override
  String get location_services_disabled =>
      'Ortungsdienste sind deaktiviert. Bitte aktiviere GPS, um die Navigation zu nutzen.';

  @override
  String get location_permission_denied =>
      'Für die Navigation wird eine Standortberechtigung benötigt.';

  @override
  String get location_permission_permanently_denied =>
      'Die Standortberechtigung wurde dauerhaft verweigert. Bitte aktiviere sie in den Einstellungen.';

  @override
  String get location_unavailable =>
      'Standort konnte nicht ermittelt werden. Bitte versuchen Sie es erneut.';

  @override
  String get copy_link => 'Link kopieren';

  @override
  String get create_waypoint => 'Wegpunkt erstellen';

  @override
  String get creation_date => 'Erstellungsdatum';

  @override
  String get current_password => 'Aktuelles Passwort';

  @override
  String get danger_zone => 'Gefahrenzone';

  @override
  String get date => 'Datum';

  @override
  String get delete => 'Löschen';

  @override
  String get not_now => 'Jetzt nicht';

  @override
  String get open => 'Öffnen';

  @override
  String get delete_trail_confirm =>
      'Möchtest Du diese Route wirklich löschen? Diese Aktion kann nicht rückgängig gemacht werden.';

  @override
  String get delete_blocked_while_uploading =>
      'Diese Route wird gerade hochgeladen. Warten Sie, bis der Upload beendet ist, und versuchen Sie es erneut.';

  @override
  String get delete_unsynced_trail_confirm =>
      'Diese Route löschen? Sie wurde noch nicht hochgeladen und kann daher nicht rückgängig gemacht werden.';

  @override
  String get delete_needs_connection =>
      'Diese Route ist bereits auf dem Server. Verbinden Sie sich mit dem Internet, um sie zu löschen.';

  @override
  String get description => 'Beschreibung';

  @override
  String get difficult => 'Schwer';

  @override
  String get difficulty => 'Schwierigkeit';

  @override
  String get directions => 'Wegbeschreibung';

  @override
  String get distance => 'Distanz';

  @override
  String get download => 'Herunterladen';

  @override
  String get duration => 'Dauer';

  @override
  String get easy => 'Einfach';

  @override
  String get edit => 'Bearbeiten';

  @override
  String get edit_needs_connection =>
      'Bearbeiten funktioniert auf der Server-Kopie dieser Route. Verbinde dich mit dem Internet, um sie zu bearbeiten.';

  @override
  String get edit_waypoint => 'Wegpunkt bearbeiten';

  @override
  String get edited => 'bearbeitet';

  @override
  String get elevation_gain => 'Höhenunterschied (aufw.)';

  @override
  String get elevation_loss => 'Höhenunterschied (abw.)';

  @override
  String get elevation_profile => 'Höhenprofil';

  @override
  String get email => 'E-Mail';

  @override
  String get email_not_unique => 'Diese Email_Adresse wird bereits verwendet';

  @override
  String get email_updated => 'E_Mail aktualisiert';

  @override
  String get error_deleting_trail => 'Fehler beim Löschen der Route';

  @override
  String get error_reading_file => 'Fehler beim Lesen der Datei';

  @override
  String get error_saving_settings => 'Fehler beim Speichern der Einstellungen';

  @override
  String get error_saving_trail => 'Fehler beim Speichern der Route';

  @override
  String get error_updating_password =>
      'Fehler beim Aktualisieren des Passworts';

  @override
  String get explore => 'Erkunden';

  @override
  String get exit_navigation => 'Beenden';

  @override
  String get stop_recording => 'Aufnahme stoppen';

  @override
  String get filter_category_deselect_hint =>
      'Press and hold to deselect a category';

  @override
  String get filter_tags => 'Tags filtern';

  @override
  String get filter_trails => 'Routen filtern';

  @override
  String get finish => 'Ziel';

  @override
  String get finish_disabled_hint =>
      'Fügen Sie mindestens 2 Ankerpunkte hinzu, um Ihre Route abzuschließen.';

  @override
  String get follow => 'Folgen';

  @override
  String get followers => 'Follower';

  @override
  String get following => 'Folgt';

  @override
  String get from_photos => 'Aus Fotos';

  @override
  String get help => 'Hilfe';

  @override
  String get hiking => 'Wandern';

  @override
  String get home => 'Zuhause';

  @override
  String get icon => 'Icon';

  @override
  String get imperial => 'Imperial';

  @override
  String get joined => 'Beigetreten';

  @override
  String get language => 'Sprache';

  @override
  String get latitude => 'Breitengrad';

  @override
  String get like_status => '\"Gefällt mir\" Status';

  @override
  String get liked => 'Gefällt mir';

  @override
  String get likes => 'Likes';

  @override
  String list(num n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'Listen',
      one: 'Liste',
    );
    return '$_temp0';
  }

  @override
  String get location => 'Standort';

  @override
  String get locations => 'Orte';

  @override
  String get center_on_my_location => 'Auf meinen Standort zentrieren';

  @override
  String get location_tracking_notification_title => 'hiiko';

  @override
  String get location_tracking_notification_text => 'Route wird aufgezeichnet';

  @override
  String location_tracking_notification_text_navigating(String trail) {
    return 'Navigation: $trail';
  }

  @override
  String get login => 'Login';

  @override
  String get logout => 'Logout';

  @override
  String get longitude => 'Längengrad';

  @override
  String get map => 'Karte';

  @override
  String get metric => 'Metrisch';

  @override
  String get moderate => 'Mittel';

  @override
  String get my_account => 'Mein Konto';

  @override
  String in_distance(String distance) {
    return 'in $distance';
  }

  @override
  String get name => 'Name';

  @override
  String get navigate => 'Navigieren';

  @override
  String get new_password => 'Neues Passwort';

  @override
  String get new_password_success => 'Neues Passwort wurde gesetzt';

  @override
  String get new_trail => 'Neue Route';

  @override
  String get trail_source_planner => 'Routen-Planer öffnen';

  @override
  String get trail_source_import_error =>
      'Datei konnte nicht importiert werden';

  @override
  String get trail_source_offline_import_error =>
      'Offline können nur GPX-Dateien importiert werden';

  @override
  String get no_comments_so_far => 'Bisher keine Kommentare';

  @override
  String get no_data => 'Keine Daten';

  @override
  String get no_description_for_now => 'Noch keine Beschreibung';

  @override
  String get no_gps_data_in_image => 'Keine GPS Daten im Bild';

  @override
  String get no_preference => 'Keine Präferenz';

  @override
  String get no_trails_found => 'Keine Routen gefunden';

  @override
  String get not_completed => 'Nicht abgeschlossen';

  @override
  String get notifications => 'Benachrichtigungen';

  @override
  String get only_me => 'Nur ich';

  @override
  String get or => 'oder';

  @override
  String get own_trails_empty_body =>
      'Routen, die du offline aufnimmst oder speicherst, erscheinen hier und werden automatisch hochgeladen, sobald du wieder online bist.';

  @override
  String get own_trails_empty_title => 'Noch nichts gespeichert';

  @override
  String get own_trails_offline_banner =>
      'Offline — zeigt nur Routen auf diesem Gerät an.';

  @override
  String get trails_on_device => 'Routen (auf Gerät)';

  @override
  String get pause => 'Pausieren';

  @override
  String get password => 'Passwort';

  @override
  String get password_confirm => 'Passwort bestätigen';

  @override
  String get passwords_must_match => 'Passwörter müssen übereinstimmen';

  @override
  String photo_copy_failed_toast(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Route gespeichert, aber $count Fotos konnten nicht gespeichert werden.',
      one: 'Route gespeichert, aber 1 Foto konnte nicht gespeichert werden.',
    );
    return '$_temp0';
  }

  @override
  String get photos => 'Fotos';

  @override
  String photos_skipped_no_gps(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Fotos übersprungen — keine GPS-Daten',
      one: '1 Foto übersprungen — keine GPS-Daten',
    );
    return '$_temp0';
  }

  @override
  String get privacy => 'Privatsphäre';

  @override
  String get private => 'Privat';

  @override
  String get profile => 'Profil';

  @override
  String get public => 'Öffentlich';

  @override
  String get reached_end_of_trail => 'Du hast das Ende des Wegs erreicht.';

  @override
  String get register => 'Registrieren';

  @override
  String get reorder_photos_hint =>
      'Lange drücken und ziehen, um Fotos neu zu ordnen.';

  @override
  String get reset => 'Zurücksetzen';

  @override
  String get resume => 'Fortsetzen';

  @override
  String resume_navigation_prompt(String trail) {
    return 'Navigation von $trail fortsetzen?';
  }

  @override
  String get resume_recording_prompt => 'Aufnahme fortsetzen?';

  @override
  String route(num n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'Routen',
      one: 'Route',
    );
    return '$_temp0';
  }

  @override
  String get follow_roads => 'Straßen folgen';

  @override
  String get follow_roads_description =>
      'Passen Sie die aufgezeichnete Route an die nächstgelegenen Straßen und Wege an.';

  @override
  String get recalculate_heights => 'Höhen neu berechnen';

  @override
  String get recalculate_heights_description =>
      'Ersetzen Sie die aufgezeichnete GPS-Höhe durch genauere Werte aus Kartendaten.';

  @override
  String get track_transform_failed =>
      'Couldn\'t adjust the track. Check your connection and try again.';

  @override
  String get save => 'Speichern';

  @override
  String get search => 'Suche';

  @override
  String get search_for_trails_places => 'Suche nach Routen, Listen, Orten';

  @override
  String get select_date => 'Datum auswählen';

  @override
  String get settings => 'Einstellungen';

  @override
  String get settings_notification_comment_mention =>
      'Jemand hat dich in einem Kommentar erwähnt';

  @override
  String get settings_notification_list_share =>
      'Jemand hat eine Liste mit Dir geteilt';

  @override
  String get settings_notification_new_follower =>
      'Du hast einen neuen Follower';

  @override
  String get settings_notification_summit_log_create =>
      'Jemand hat einen Gipfelbuch_Eintrag zu deiner Route erstellt';

  @override
  String get settings_notification_summit_log_mention =>
      'Jemand hat dich in einem Gipfelbuch Eintrag erwähnt';

  @override
  String get settings_notification_trail_comment =>
      'Jemand hat einen Kommentar zu Deiner Route hinterlassen';

  @override
  String get settings_notification_trail_like =>
      'Jemand hat deiner Route ein \"Gefällt mir\" gegeben';

  @override
  String get settings_notification_trail_mention =>
      'Jemand hat dich in einer Route erwähnt';

  @override
  String get settings_notification_trail_share =>
      'Jemand hat eine Route mit Dir geteilt';

  @override
  String get settings_privacy_account_private =>
      'Nur Du kannst dein Profil sehen. Du wirst nicht in den Suchergebnissen angezeigt. Andere Benutzer können Dir nicht folgen oder Routen mit Dir teilen. Du kannst weiterhin Routen oder Listen veröffentlichen.';

  @override
  String get settings_privacy_account_public =>
      'Jeder kann Dein Profil sehen. Du erscheinst in den Suchergebnissen. Andere Benutzer können Dir folgen und Routen mit Dir teilen.';

  @override
  String get settings_privacy_lists_private =>
      'Deine Listen sind standardmäßig privat. Niemand außer Dir kann sie sehen. Du kannst diese Einstellung jederzeit für einzelne Listen ändern.';

  @override
  String get settings_privacy_lists_public =>
      'Deine Listen sind standardmäßig öffentlich. Jeder kann sie sehen. Du kannst diese Einstellung jederzeit für einzelne Listen ändern.';

  @override
  String get settings_privacy_trails_private =>
      'Deine Routen sind standardmäßig privat. Niemand außer Dir kann sie sehen. Du kannst diese Einstellung jederzeit für einzelne Routen ändern.';

  @override
  String get settings_privacy_trails_public =>
      'Deine Trails sind standardmäßig öffentlich. Jeder kann sie sehen. Du kannst diese Einstellung jederzeit für einzelne Routen ändern.';

  @override
  String get share => 'Teilen';

  @override
  String get share_profile => 'Profil teilen';

  @override
  String get shared => 'Geteilt';

  @override
  String get shortcut_new_trail => 'New trail';

  @override
  String get show_on_map => 'Auf der Karte anzeigen';

  @override
  String signout_unsynced_warning(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Du hast $count Routen noch nicht hochgeladen. Abmelden löscht sie nicht — sie sind immer noch hier, wenn du wiederkommst — aber sie werden bis dahin nicht hochgeladen.',
      one: 'Du hast 1 Route noch nicht hochgeladen. Abmelden löscht sie nicht – sie ist immer noch hier, wenn du wiederkommst –, aber sie wird bis dahin nicht hochgeladen.',
    );
    return '$_temp0';
  }

  @override
  String get slogan => 'Deine Routen. Deine Daten. Dein Server.';

  @override
  String get sort => 'Sortieren';

  @override
  String get speed => 'Geschwindigkeit';

  @override
  String get start => 'Start';

  @override
  String get subcategories => 'Unterkategorien';

  @override
  String get summit_book => 'Gipfelbuch';

  @override
  String get sync_discard_draft_confirm =>
      'Diese Aufnahme löschen? Sie wurde nirgends hochgeladen.';

  @override
  String get sync_draft => 'Entwurf';

  @override
  String get sync_failed => 'Upload fehlgeschlagen · Zum Wiederholen tippen';

  @override
  String get sync_pending => 'Warten auf Upload';

  @override
  String get sync_section_failed_body =>
      'Der Upload hat nicht geklappt. Versuche es erneut.';

  @override
  String get sync_section_pending_online_body =>
      'Wird gleich automatisch hochgeladen.';

  @override
  String get sync_section_uploading_body =>
      'Diese Route wird an deinen Server gesendet.';

  @override
  String get sync_section_draft_body =>
      'Diese Aufnahme ist nur auf diesem Gerät gespeichert.';

  @override
  String get sync_section_draft_title => 'Noch nicht hochgeladen';

  @override
  String get sync_section_failed_title => 'Upload fehlgeschlagen';

  @override
  String get sync_section_pending_offline_body =>
      'Wird hochgeladen, sobald du wieder online bist';

  @override
  String get sync_section_retry => 'Erneut versuchen';

  @override
  String get sync_section_upload => 'Hochladen';

  @override
  String get sync_section_upload_now => 'Jetzt hochladen';

  @override
  String get sync_uploading => 'Wird hochgeladen…';

  @override
  String get tags => 'Tags';

  @override
  String get theme_dark => 'Dunkel';

  @override
  String get theme_light => 'Hell';

  @override
  String get theme_system => 'System folgen';

  @override
  String get time_in_motion => 'Zeit in Bewegung';

  @override
  String trail(num n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'Routen',
      one: 'Route',
    );
    return '$_temp0';
  }

  @override
  String get trail_saved_successfully => 'Route gespeichert';

  @override
  String get trail_not_on_this_device =>
      'Dieser Route ist nicht mehr auf diesem Gerät.';

  @override
  String get trail_uploaded_reopen_to_edit =>
      'Diese Route wurde hochgeladen. Öffne sie erneut von deinen Routen, um sie weiter zu bearbeiten.';

  @override
  String get some_waypoints_failed_to_save =>
      'Route gespeichert, aber einige Wegpunkte konnten nicht gespeichert werden';

  @override
  String get units => 'Einheiten';

  @override
  String get users => 'Benutzer';

  @override
  String get username => 'Nutzername';

  @override
  String get username_not_unique =>
      'Dieser Nutzername ist bereits vergeben. Bitte versuche es mit einem anderen.';

  @override
  String get visibilty_status => 'Sichtbarkeit';

  @override
  String get web => 'Web';

  @override
  String waypoints(num n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'Wegpunkte',
      one: 'Wegpunkt',
    );
    return '$_temp0';
  }

  @override
  String get wrong_username_or_password =>
      'Falscher Nutzername oder falsches Passwort';

  @override
  String get oauth_provider_unavailable =>
      'This server no longer offers this sign-in option.';

  @override
  String get oauth_login_rate_limited =>
      'Too many sign-in attempts from your network. Try again in a minute.';

  @override
  String oauth_login_rate_limited_seconds(int seconds) {
    String _temp0 = intl.Intl.pluralLogic(
      seconds,
      locale: localeName,
      other: '$seconds seconds',
      one: '1 second',
    );
    return 'Too many sign-in attempts from your network. Try again in $_temp0.';
  }

  @override
  String get oauth_login_server_unavailable =>
      'The server is temporarily unavailable. Try signing in again later.';

  @override
  String get oauth_login_rejected =>
      'The server could not start this sign-in. Try again, and update the app if it keeps failing.';

  @override
  String get server_incompatible_title => 'Server nicht unterstützt';

  @override
  String get server_incompatible =>
      'Auf diesem Server läuft eine hiiko-Version, die die App nicht unterstützt. Anmelden ist möglich, sobald er aktualisiert wurde.';

  @override
  String server_incompatible_version(String version) {
    return 'Serverversion: $version';
  }

  @override
  String get you_have_arrived => 'Angekommen';

  @override
  String get settings_categories_confirm_disable_title =>
      'Diese Kategorie trotzdem ausblenden?';

  @override
  String get settings_categories_confirm_disable_subcategory_title =>
      'Diese Unterkategorie trotzdem ausblenden?';

  @override
  String settings_categories_confirm_disable_body(int count) {
    return '$count Ihrer Trails verwenden diese Kategorie. Sie bleiben veröffentlicht, aber dieser Filter wird nicht angezeigt.';
  }

  @override
  String get settings_categories_confirm_view_trails => 'Routen anzeigen';

  @override
  String get settings_categories_confirm_disable_confirm =>
      'Trotzdem deaktivieren';

  @override
  String get settings_categories_empty_title => 'Keine Unter-Kategorien';

  @override
  String get settings_categories_empty_body =>
      'Diese Kategorie hat keine zu konfigurierenden Unterkategorien.';

  @override
  String get settings_categories_reorder_hint =>
      'Kategorien bestimmen, welche Routentypen Sie sehen und in welcher Reihenfolge. Schalten Sie eine aus, um sie in Filtern zu verstecken — Ihre Routen bleiben veröffentlicht, sie erscheinen einfach nicht unter dieser Kategorie. Tippen Sie auf eine Kategorie, um ihre Unterkategorien individuell zu verwalten.\n\nUm die Reihenfolge zu ändern, drücken und halten Sie eine Zeile und ziehen Sie sie dann an eine neue Position. Die Reihenfolge, die Sie hier einstellen, wird überall verwendet, wo Kategorien angezeigt werden.';

  @override
  String get something_went_wrong => 'Etwas ist schief gelaufen';

  @override
  String get technical_details => 'Technische Details';

  @override
  String get link => 'Verknüpfen';

  @override
  String get url => 'URL';

  @override
  String get open_in_new_tab => 'In neuem Tab öffnen';

  @override
  String get remove => 'Entfernen';

  @override
  String get remove_download_confirm_body =>
      'Dies entfernt die heruntergeladene Kopie von diesem Gerät. Die Route selbst wird nicht gelöscht — Sie müssen sie erneut herunterladen, um sie offline nutzen zu können.';

  @override
  String get apply => 'Anwenden';

  @override
  String get add_at_least_2_anchors_hint =>
      'Fügen Sie mindestens 2 Ankerpunkte hinzu, um das Höhenprofil zu sehen.';

  @override
  String get reverse_direction => 'Richtung umkehren';

  @override
  String get delete_all => 'Alle löschen';

  @override
  String get auto_routing => 'Auto-Routing aktivieren';

  @override
  String get auto_routing_hint =>
      'Automatisch den Straßen und Pfaden zwischen den Ankerpunkten folgen.';

  @override
  String get travel_profile => 'Fortbewegungsmittel';

  @override
  String get no_elevation_data => 'No elevation data';

  @override
  String get available_offline => 'Offline verfügbar';

  @override
  String get search_for_a_location => 'Nach einem Ort suchen';

  @override
  String no_results_for_query(String query) {
    return 'Keine Ergebnisse für „$query“';
  }

  @override
  String get filter => 'Filter';

  @override
  String get no_bio_yet => 'Noch keine Biografie.';

  @override
  String get show_more => 'Mehr anzeigen';

  @override
  String get show_less => 'Weniger anzeigen';

  @override
  String get feed => 'Feed';

  @override
  String get profile_feed_empty_own => 'Du hast noch keine Aktivitäten.';

  @override
  String profile_feed_empty_other(String username) {
    return '$username hat noch keine Aktivitäten.';
  }

  @override
  String get find_people => 'Find people';

  @override
  String get profile_trails_empty_other_title => 'No public trails yet';

  @override
  String profile_trails_empty_other_body(String username) {
    return 'Trails $username makes public will appear here.';
  }

  @override
  String get profile_lists_empty_own_title => 'No lists yet';

  @override
  String get profile_lists_empty_own_body =>
      'Lists group trails into collections, like a multi-day trek or your local favorites. You can create them in the web app.';

  @override
  String get profile_lists_empty_other_title => 'No public lists yet';

  @override
  String profile_lists_empty_other_body(String username) {
    return 'Lists $username makes public will appear here.';
  }

  @override
  String get profile_following_empty_title => 'Not following anyone yet';

  @override
  String get profile_following_empty_own_body =>
      'Follow people to stay up to date with their newest public trails, including people on other instances.';

  @override
  String profile_following_empty_other_body(String username) {
    return 'Accounts $username follows will appear here.';
  }

  @override
  String get profile_followers_empty_title => 'No followers yet';

  @override
  String get profile_followers_empty_own_body =>
      'People who follow you will appear here and stay up to date with your newest public trails.';

  @override
  String profile_followers_empty_other_body(String username) {
    return 'People who follow $username will appear here.';
  }

  @override
  String get library_empty_title => 'Keine heruntergeladenen Routen';

  @override
  String get library_empty_body =>
      'Routen, die du herunterlädst, werden hier gespeichert, damit du sie offline öffnen kannst.';

  @override
  String get library_empty_search_body =>
      'Versuche einen anderen Suchbegriff oder setze die Filter zurück.';

  @override
  String get search_location => 'Ort suchen';

  @override
  String get search_library => 'Bibliothek durchsuchen…';

  @override
  String language_and_units(String language, String units) {
    return '$language & $units';
  }

  @override
  String get edit_route => 'Route bearbeiten';

  @override
  String get undo => 'Rückgängig';

  @override
  String get redo => 'Wiederholen';

  @override
  String get bold => 'Fett';

  @override
  String get italic => 'Kursiv';

  @override
  String get underline => 'Unterstrichen';

  @override
  String get bullet_list => 'Aufzählung';

  @override
  String get ordered_list => 'Geordnete Liste';

  @override
  String get blockquote => 'Zitat';

  @override
  String get library => 'Bibliothek';

  @override
  String get settings_offline_regions_title => 'Offline-Karten / Regionen';

  @override
  String get regions_search_hint => 'Nach Region suchen';

  @override
  String get regions_update_available => 'Update verfügbar';

  @override
  String get regions_update_action => 'Aktualisieren';

  @override
  String get regions_retry => 'Erneut versuchen';

  @override
  String get regions_not_yet_available => 'Noch nicht verfügbar';

  @override
  String get regions_build_failed => 'Build fehlgeschlagen';

  @override
  String regions_delete_confirm_title(String name) {
    return '$name löschen?';
  }

  @override
  String get regions_delete_confirm_body =>
      'Dies entfernt die heruntergeladene Karte und die Höhendaten für diese Region. Sie müssen sie erneut herunterladen, um sie offline zu nutzen.';

  @override
  String get regions_delete_confirm_action => 'Löschen';

  @override
  String regions_disk_usage_summary(String size, num count) {
    return '$size in $count heruntergeladenen Region(en)';
  }

  @override
  String get regions_empty_search_title => 'Keine passenden Regionen';

  @override
  String get regions_empty_search_body =>
      'Versuchen Sie es mit einem anderen Suchbegriff.';

  @override
  String get regions_empty_catalog_title => 'Keine Offline-Regionen verfügbar';

  @override
  String get regions_empty_catalog_body =>
      'Fragen Sie den Administrator Ihrer hiiko Instanz, die herunterladbaren Regionen zu konfigurieren.';

  @override
  String get regions_vector_tile_title => 'Vektor';

  @override
  String get regions_dem_tile_title => 'Höhenandaten';

  @override
  String get regions_download_failed => 'Download fehlgeschlagen';

  @override
  String get regions_dem_locked_subtitle => 'Zuerst Kartendaten herunterladen';

  @override
  String get regions_offline_unavailable_title =>
      'Regionen können nicht geladen werden';

  @override
  String get regions_offline_unavailable_body =>
      'Verbinden Sie sich mit dem Internet, um herunterladbare Regionen zu durchsuchen und zu verwalten.';

  @override
  String get regions_map_geometry_failed =>
      'Konnte die Regionsumrandung nicht laden';

  @override
  String get regions_map_back_label => 'Zurück zu den Regionen';

  @override
  String regions_group_expand_label(String name) {
    return '$name ausklappen';
  }

  @override
  String regions_group_collapse_label(String name) {
    return '$name einklappen';
  }

  @override
  String get offline_title => 'Sie sind Offline';

  @override
  String get offline_try_again => 'Erneut versuchen';

  @override
  String get offline_map_body =>
      'Verbinde dich mit dem Internet, um die Karte zu laden. Heruntergeladene Routen sind verfügbar.';

  @override
  String get offline_list_body =>
      'Verbinden Sie sich mit dem Internet, um Listen zu laden.';

  @override
  String get offline_profile_body =>
      'Verbinden Sie sich mit dem Internet, um Ihr vollständiges Profil zu laden.';

  @override
  String get offline_settings_banner =>
      'Sie sind offline. Einstellungen sind schreibgeschützt, bis Sie sich wieder verbinden.';

  @override
  String get offline_action_unavailable =>
      'Du bist offline — versuche es erneut, sobald du wieder online bist.';

  @override
  String get offline_categories_body =>
      'Verbinden Sie sich mit dem Internet, um Kategorien zu verwalten.';

  @override
  String get offline_trail_search_body =>
      'Verbinde dich mit dem Internet, um nach Routen zu suchen. Heruntergeladene Routen sind verfügbar.';

  @override
  String get selected_location => 'Ausgewählter Ort';

  @override
  String distance_from_your_location(String distance) {
    return '$distance von deinem Standort';
  }

  @override
  String get plan_route_from_here => 'Route von hier planen';

  @override
  String get recent_searches => 'Letzte Suchanfragen';

  @override
  String get clear_search_history => 'Suchverlauf löschen';

  @override
  String get clear_search_history_confirm =>
      'Alle letzten Suchanfragen entfernen?';

  @override
  String get nav_remaining => 'Remaining';

  @override
  String get nav_arrival => 'Arrival';

  @override
  String get nav_climb_left => 'Climb left';

  @override
  String get group_tab_plan => 'Schedule a hike';

  @override
  String group_code_share(String code) {
    return 'Group code: $code';
  }

  @override
  String get trail_source_group_title => 'Go with friends';

  @override
  String get report_take_photo => 'Take a photo';

  @override
  String get nav_battery_saver => 'Battery saver';

  @override
  String get nav_group_short => 'Group';

  @override
  String get trail_weather_title => 'Weather on the trail';

  @override
  String get trail_access_title => 'Getting to the start';

  @override
  String salvamont_more_numbers(int count) {
    return 'Other Salvamont numbers ($count)';
  }

  @override
  String get nav_exit_title => 'Finished your hike?';

  @override
  String get nav_exit_discard => 'Exit without saving';

  @override
  String get nav_exit_leave => 'Exit navigation';

  @override
  String get nav_exit_continue => 'Keep going';

  @override
  String get off_trail_title => 'You left the trail';

  @override
  String off_trail_body(int meters) {
    return 'The trail is $meters m away';
  }

  @override
  String get off_trail_back => 'You\'re back on the trail';

  @override
  String get off_trail_snooze => 'I know, I\'m going this way';

  @override
  String get nav_map_layers => 'Map layers';

  @override
  String get nav_peak_finder => 'Which peak is that?';

  @override
  String get sos_locating => 'Finding your location…';

  @override
  String get sos_location_approximate => 'Last known location (approximate)';

  @override
  String get welcome_continue_guest => 'Continue without an account';

  @override
  String get welcome_sign_in => 'Sign in';

  @override
  String get welcome_create_account => 'Create account';

  @override
  String get welcome_tagline =>
      'Trails, navigation and SOS for Romania\'s mountains';

  @override
  String get account_needed_title => 'You need an account';

  @override
  String get account_needed_publish =>
      'Create an account to publish your hike.';

  @override
  String get account_needed_like =>
      'Create an account to save favourites everywhere.';

  @override
  String get account_needed_follow =>
      'Create an account to follow other hikers.';

  @override
  String get account_needed_group => 'Create an account to start a group.';

  @override
  String get account_needed_profile =>
      'Create an account to see your hikes and stats.';

  @override
  String get account_not_now => 'Not now';

  @override
  String get register_title => 'Create account';

  @override
  String get register_display_name => 'Name';

  @override
  String get register_email => 'Email';

  @override
  String get register_password => 'Password';

  @override
  String get register_password_hint => 'At least 8 characters';

  @override
  String get register_accept_terms => 'I agree to the Terms';

  @override
  String get register_accept_privacy => 'I have read the Privacy policy';

  @override
  String get register_submit => 'Create account';

  @override
  String get register_check_email => 'Check your email to confirm the account.';

  @override
  String get consent_updated_title => 'Our policies changed';

  @override
  String get consent_accept => 'I agree';

  @override
  String get legal_privacy => 'Privacy policy';

  @override
  String get legal_terms => 'Terms';

  @override
  String get legal_draft_notice => 'This text is still being written.';

  @override
  String get profile_title => 'Your profile';

  @override
  String get profile_phone => 'Phone';

  @override
  String get profile_city => 'City';

  @override
  String get profile_language => 'Language';

  @override
  String get profile_experience => 'Hiking experience';

  @override
  String get experience_beginner => 'Beginner';

  @override
  String get experience_intermediate => 'Intermediate';

  @override
  String get experience_advanced => 'Advanced';

  @override
  String get emergency_title => 'Emergency contact';

  @override
  String get emergency_name => 'Contact name';

  @override
  String get emergency_phone => 'Contact phone';

  @override
  String get emergency_relation => 'Relation';

  @override
  String get emergency_medical => 'Medical notes (optional)';

  @override
  String get emergency_medical_consent =>
      'I agree that these notes are stored so I can view them and show them to rescuers.';

  @override
  String get account_export => 'Download my data';

  @override
  String get account_delete => 'Delete account';

  @override
  String get guest_upload_title => 'Save your hikes to your account?';

  @override
  String guest_upload_body(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'You recorded $count hikes without an account.',
      one: 'You recorded 1 hike without an account.',
    );
    return '$_temp0';
  }

  @override
  String get guest_upload_yes => 'Save them';

  @override
  String get guest_upload_later => 'Later';

  @override
  String get guest_trails_section_title => 'Hikes without an account';

  @override
  String get session_expired_message =>
      'Your session expired, please sign in again.';

  @override
  String get delete_account_reauth =>
      'For your safety, sign in again and then delete the account.';

  @override
  String nav_sunset_safe(String time) {
    return 'sunset $time · on time';
  }

  @override
  String nav_sunset_hurry(String time) {
    return 'sunset $time · hurry up';
  }

  @override
  String get active_hikers_none => 'Nobody right now';

  @override
  String active_hikers_count(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count hikers on trail now',
      one: '1 hiker on trail now',
    );
    return '$_temp0';
  }

  @override
  String get trail_conditions_today => 'Trail conditions today';

  @override
  String get sos_sending => 'Sending SOS…';

  @override
  String get sos_expired_title => 'SOS expired on the server';

  @override
  String get sos_resend => 'Resend SOS';

  @override
  String get sos_resend_pending => 'Resending SOS... waiting for a connection';

  @override
  String sos_last_seen_minutes(int n) {
    return 'Last sign $n min ago';
  }

  @override
  String sos_no_sign_hours(int n) {
    return 'No sign for $n h';
  }

  @override
  String get sos_send_failed_title => 'SOS was not sent';

  @override
  String get sos_send_failed_body =>
      'We couldn\'t send the alert. Call directly:';

  @override
  String get sos_call_112 => 'Call 112';

  @override
  String get sos_alert_nearby => 'Alert people nearby';

  @override
  String get sos_details_hint => 'Short details (optional)...';

  @override
  String get offline_edit_saved =>
      'Saved on the phone. It will be sent when you have signal.';

  @override
  String get offline_edit_needs_network =>
      'Points and the route can only be changed with internet. You can save the other changes now.';

  @override
  String get edit_conflict_title => 'The trail changed on the server';

  @override
  String get edit_conflict_body =>
      'It was changed from another device while you were offline.';

  @override
  String get edit_conflict_body_online =>
      'It was changed from another device in the meantime.';

  @override
  String get edit_conflict_keep_mine => 'Keep my version';

  @override
  String get edit_conflict_take_server => 'Use the server version';

  @override
  String get live_report_queued =>
      'Report saved. It will be sent when you have signal.';

  @override
  String get connected_devices_title => 'Connected devices';

  @override
  String get connected_devices_this => 'This device';

  @override
  String connected_devices_last_used(String when) {
    return 'Last used $when';
  }

  @override
  String get connected_devices_revoke => 'Sign out';

  @override
  String get connected_devices_revoke_others => 'Sign out other devices';

  @override
  String get connected_devices_revoke_others_confirm =>
      'Sign out of your account on all other devices?';

  @override
  String get connected_devices_empty => 'No connected devices.';

  @override
  String get session_revoked_message => 'You were signed out on this device.';

  @override
  String get update_required_title => 'Update the app';

  @override
  String get update_required_body =>
      'A new version is available. Some features need the update.';

  @override
  String get update_required_action => 'Update';

  @override
  String get update_required_later => 'Later';

  @override
  String get tab_community => 'Community';

  @override
  String get tab_saved => 'Saved';

  @override
  String get tab_me => 'Me';

  @override
  String get plus_open_a11y => 'Add: record, draw or import a hike';

  @override
  String get plus_title => 'What do you want to do?';

  @override
  String get plus_record_title => 'Record a hike';

  @override
  String get plus_record_body => 'Start now, no trail needed';

  @override
  String get plus_draw_title => 'Draw a route';

  @override
  String get plus_draw_body => 'Pick the points on the map';

  @override
  String get plus_group_body => 'Create a group or join with a code';

  @override
  String get plus_import_title => 'Add a file';

  @override
  String get plus_import_body => 'GPX, KML or FIT from your phone';

  @override
  String get explore_search_hint => 'Where are you going today?';

  @override
  String get explore_search_a11y => 'Search trails or places';

  @override
  String get explore_filters_a11y => 'Filters';

  @override
  String get map_layers_a11y => 'Map layers';

  @override
  String get map_3d_a11y => '3D mode';

  @override
  String get map_3d => '3D';

  @override
  String get my_location_a11y => 'My location';

  @override
  String get map_3d_hint => 'Tilt the map with two fingers moving up.';

  @override
  String get explore_sheet_title => 'Trails around';

  @override
  String explore_count_nearest(int count) {
    return '$count · closest first';
  }

  @override
  String explore_count(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count trails',
      one: '1 trail',
    );
    return '$_temp0';
  }

  @override
  String get chip_near_me => 'Near me';

  @override
  String get chip_by_train => 'By train';

  @override
  String get chip_under_4h => 'Under 4 hours';

  @override
  String trail_where_from_you(String place, String distance) {
    return '$place · $distance from you';
  }

  @override
  String group_active_pill(String code) {
    return 'Your group · $code';
  }

  @override
  String get save_a11y => 'Save';

  @override
  String train_chip(String distance) {
    return 'By train · $distance';
  }

  @override
  String get train_sheet_title => 'By train to the start';

  @override
  String train_sheet_body(String station, String distance) {
    return '$station station · $distance on foot · blue line';
  }

  @override
  String get train_go_station => 'Take me to the station';

  @override
  String get train_see_trains => 'See the trains';

  @override
  String rail_station_label(String name) {
    return '$name station';
  }

  @override
  String get saved_downloaded => 'Downloaded';

  @override
  String get saved_favorites => 'Favorites';

  @override
  String get saved_collections => 'Collections';

  @override
  String get saved_mine => 'Mine';

  @override
  String get saved_empty_downloaded =>
      'Trails you download show up here, also without signal.';

  @override
  String get saved_empty_favorites =>
      'Tap the heart on a trail to keep it here.';

  @override
  String get saved_empty_collections =>
      'Group trails, e.g. „Weekend în Bucegi”.';

  @override
  String get saved_empty_mine =>
      'Hikes you record, draw or import show up here.';

  @override
  String get collection_new => 'New collection';

  @override
  String get collection_name_hint => 'Name';

  @override
  String get collection_rename => 'Rename';

  @override
  String get collection_delete => 'Delete collection';

  @override
  String collection_delete_confirm(String name) {
    return 'Delete „$name”? The trails stay.';
  }

  @override
  String get collection_public => 'Anyone can see it';

  @override
  String get collection_remove_trail => 'Remove from collection';

  @override
  String get save_sheet_title => 'Save to…';

  @override
  String get save_sheet_download => 'Download for offline';

  @override
  String get account_needed_collections =>
      'Sign in to keep favorites and collections on every phone.';

  @override
  String auto_trail_name_route(String from, String to) {
    return '$from → $to';
  }

  @override
  String auto_trail_name_date(String date) {
    return 'Hike on $date';
  }

  @override
  String get duration_explainer => 'Walking time, no breaks';

  @override
  String get salvamont_dispatch_label => 'Salvamont 0725 826 668';

  @override
  String get sos_tooltip => 'SOS';

  @override
  String get layers_title => 'Layers';

  @override
  String get layers_base_vector => 'Map';

  @override
  String get layers_base_satellite => 'Satellite';

  @override
  String get layers_base_sentinel => 'Satellite, no clouds';

  @override
  String get layers_base_topo => 'Topographic';

  @override
  String get layers_section_safety => 'Safety';

  @override
  String get layers_salvamont => 'Salvamont bases';

  @override
  String get layers_slope => 'Slopes over 30°';

  @override
  String get layers_sun_shadow => 'Sun and shade';

  @override
  String get layers_section_live => 'From satellite';

  @override
  String get layers_snow => 'Snow';

  @override
  String get layers_daily_sat => 'Satellite photo';

  @override
  String get layers_sat_date => 'Yesterday';

  @override
  String get layers_sat_date_label => 'Satellite pass date';

  @override
  String get layers_radar => 'Rain radar';

  @override
  String get layers_forest_loss => 'Recent logging';

  @override
  String get layers_waymarks => 'Trail markings';

  @override
  String get slope_legend_title => 'Slopes over 30°';

  @override
  String get slope_legend_note =>
      'Based on ~30 m DEM (Mapterhorn). Narrow <30 m features may be steeper.';

  @override
  String solar_shadows_time(String time) {
    return 'Solar shadows · $time';
  }

  @override
  String solar_alt_az(int alt, int az) {
    return 'Alt $alt° · Az $az°';
  }

  @override
  String trail_photos_count(num n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n photos from hikers',
      one: '1 photo from hikers',
    );
    return '$_temp0';
  }

  @override
  String get trail_train_chip => 'By train';

  @override
  String trail_reviews_count(num n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n reviews',
      one: '1 review',
    );
    return '$_temp0';
  }

  @override
  String get trail_stat_length => 'length';

  @override
  String get trail_stat_climb => 'climb';

  @override
  String get trail_stat_estimated => 'estimated';

  @override
  String get trail_stat_type => 'type';

  @override
  String get trail_type_linear => 'One way';

  @override
  String get trail_type_loop => 'Loop';

  @override
  String get trail_read_more => 'More';

  @override
  String get trail_time_title => 'Do I have time?';

  @override
  String trail_time_arrive_top(String time) {
    return 'If you leave now, you reach the top at $time.';
  }

  @override
  String trail_time_late(String time) {
    return 'You won\'t be back before dark. Leave by $time.';
  }

  @override
  String trail_train_row(String name, String distance) {
    return '$name station · $distance on foot';
  }

  @override
  String get trail_train_timetable => 'See train times';

  @override
  String get trail_parking_title => 'Parking at the start';

  @override
  String get trail_parking_free => 'Free';

  @override
  String get trail_parking_paid => 'Paid';

  @override
  String trail_parking_spaces(int n) {
    return '$n spaces';
  }

  @override
  String trail_parking_distance(String distance) {
    return '$distance from the start';
  }

  @override
  String get trail_cabins_title => 'Cabins on the way';

  @override
  String trail_cabin_eta(String duration) {
    return '$duration from the start';
  }

  @override
  String get trail_cabin_open => 'Open';

  @override
  String get trail_cabin_closed => 'Closed';

  @override
  String get trail_cabin_call => 'Call the cabin';

  @override
  String trail_weather_at_top(String time, int temp, int rain) {
    return 'At the top at $time: $temp° · rain $rain%';
  }

  @override
  String trail_weather_ridge_wind(int n) {
    return 'Ridge wind $n km/h';
  }

  @override
  String trail_weather_sunset(String time) {
    return 'Sunset $time';
  }

  @override
  String trail_weather_mud(int mm) {
    return 'Likely mud: $mm mm of rain in 3 days';
  }

  @override
  String trail_weather_snow_3d(int mm) {
    return 'Recent snow: $mm mm precipitation in 3 days';
  }

  @override
  String trail_weather_feels_like(int t) {
    return 'Feels like $t°';
  }

  @override
  String get trail_weather_storm => 'Storm risk';

  @override
  String trail_weather_gorge(String ratio) {
    return 'High water in the gorge ($ratio×)';
  }

  @override
  String trail_conditions_from(int n) {
    return 'from $n hikers';
  }

  @override
  String get trail_condition_marcaj_bun => 'Good markings';

  @override
  String get trail_condition_marcaj_sters => 'Faded markings';

  @override
  String get trail_condition_noroi => 'Mud';

  @override
  String get trail_condition_gheata => 'Ice';

  @override
  String get trail_condition_zapada => 'Snow';

  @override
  String get trail_condition_copac_cazut => 'Fallen tree';

  @override
  String get trail_condition_izvorul_curge => 'Spring flowing';

  @override
  String get trail_condition_aglomerat => 'Crowded';

  @override
  String get trail_condition_liniste => 'Quiet';

  @override
  String trail_condition_at_km(String label, String km) {
    return '$label at km $km';
  }

  @override
  String get ascents_title => 'Ascent log';

  @override
  String ascents_count(num n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n ascents',
      one: '1 ascent',
    );
    return '$_temp0';
  }

  @override
  String ascents_my_best(String peak) {
    return 'Your best time to $peak';
  }

  @override
  String ascents_faster(int min) {
    return '$min min faster than last time';
  }

  @override
  String ascents_rank(int rank, int total) {
    return '#$rank of $total';
  }

  @override
  String get ascents_month => 'This month';

  @override
  String get ascents_all => 'All time';

  @override
  String get ascents_friends => 'Friends';

  @override
  String get ascents_you => 'You';

  @override
  String ascents_rules(String peak) {
    return 'Only GPS-recorded hikes count, from the start to $peak. Breaks are not subtracted.';
  }

  @override
  String get ascents_see_all => 'See the whole log';

  @override
  String get ascents_peak_fallback => 'the top';

  @override
  String salvamont_base_title(String name) {
    return 'Salvamont $name';
  }

  @override
  String salvamont_distance_only(String distance) {
    return '$distance from the trail';
  }

  @override
  String get salvamont_signal_good => 'good signal on the whole trail';

  @override
  String get salvamont_signal_unknown =>
      'Signal: unknown (missing terrain data)';

  @override
  String get salvamont_call_short => 'Call · 0725 826 668';

  @override
  String get trail_photos_title => 'Photos from the trail';

  @override
  String trail_photos_all(int n) {
    return 'All $n';
  }

  @override
  String get reviews_title => 'Reviews';

  @override
  String reviews_summary(String reviews, num tours) {
    String _temp0 = intl.Intl.pluralLogic(
      tours,
      locale: localeName,
      other: '$tours hikes done',
      one: '1 hike done',
    );
    return '$reviews · $_temp0';
  }

  @override
  String reviews_stars_semantics(String x) {
    return '$x out of 5 stars';
  }

  @override
  String get reviews_write => 'Write a review';

  @override
  String get reviews_see_all => 'See all';

  @override
  String get review_thanks => 'Thank you!';

  @override
  String get review_queued =>
      'Review saved. It will be sent when you have signal.';

  @override
  String get review_rating_q => 'How would you rate the trail?';

  @override
  String get review_today_q => 'How was it today?';

  @override
  String get review_tip_hint => 'A tip for those coming after you';

  @override
  String get trail_action_offline => 'Download for offline';

  @override
  String get trail_action_start => 'Start';

  @override
  String get trail_action_group => 'Go with friends';

  @override
  String get trail_action_share => 'Send';

  @override
  String get trail_action_save => 'Save';

  @override
  String get trail_action_back => 'Back';

  @override
  String get share_private_confirm => 'Anyone with the link can see the trail.';

  @override
  String get offline_map_missing =>
      'The map around isn\'t on the phone. Download it from Saved.';

  @override
  String nav_exit_so_far(String distance, String time, String gain) {
    return 'So far you walked $distance in $time and climbed $gain.';
  }

  @override
  String get stat_distance => 'distance';

  @override
  String get stat_time => 'time';

  @override
  String get stat_climb => 'climb';

  @override
  String get stat_meters_climbed => 'metres climbed';

  @override
  String get tour_done_congrats => 'Well done!';

  @override
  String get tour_done_finished => 'You finished the hike';

  @override
  String tour_done_peak(String peak, int ele) {
    return 'You climbed $peak · $ele m';
  }

  @override
  String get tour_done_photos_title => 'Your photos from the trail';

  @override
  String tour_done_photos_found(int n) {
    return 'found $n';
  }

  @override
  String get tour_done_add_photos => 'Add photos';

  @override
  String get tour_done_photos_note =>
      'We pick them by the time and place of the hike. The exact photo location is not published.';

  @override
  String get tour_done_publish => 'Share with the community';

  @override
  String get tour_done_keep_private => 'Just save it for me';

  @override
  String get tour_done_queued => 'Saved. It will be sent when you have signal.';

  @override
  String marking_label(String shape, String color) {
    String _temp0 = intl.Intl.selectLogic(color, {
      'red': 'Red',
      'yellow': 'Yellow',
      'blue': 'Blue',
      'green': 'Green',
      'black': 'Black',
      'orange': 'Orange',
      'white': 'White',
      'other': '',
    });
    String _temp1 = intl.Intl.selectLogic(shape, {
      'band': 'stripe',
      'cross': 'cross',
      'triangle': 'triangle',
      'dot': 'dot',
      'other': 'marking',
    });
    return '$_temp0 $_temp1';
  }

  @override
  String marking_follow(String shape, String color) {
    String _temp0 = intl.Intl.selectLogic(color, {
      'red': 'red',
      'yellow': 'yellow',
      'blue': 'blue',
      'green': 'green',
      'black': 'black',
      'orange': 'orange',
      'white': 'white',
      'other': '',
    });
    String _temp1 = intl.Intl.selectLogic(shape, {
      'band': 'stripe',
      'cross': 'cross',
      'triangle': 'triangle',
      'dot': 'dot',
      'other': 'marking',
    });
    return 'Follow the $_temp0 $_temp1';
  }

  @override
  String get sos_screen_title => 'Need help?';

  @override
  String get sos_no_signal => 'No signal';

  @override
  String sos_no_signal_for(int minutes) {
    return 'No signal for $minutes min';
  }

  @override
  String get sos_you_are_here => 'You are here';

  @override
  String sos_near_place_alt(String place, String ele) {
    return 'near $place · $ele m altitude';
  }

  @override
  String get sos_copy_coords => 'Copy coordinates';

  @override
  String get sos_copied => 'Copied';

  @override
  String get sos_more_formats => 'Other formats';

  @override
  String get sos_reason_title => 'What happened?';

  @override
  String get sos_reason_lost => 'I\'m lost';

  @override
  String get sos_reason_injury => 'I\'m injured';

  @override
  String get sos_reason_exhaustion => 'Exhausted or no water';

  @override
  String get sos_reason_other => 'Something else';

  @override
  String get sos_add_details => 'Add a few words';

  @override
  String get sos_alert_nearby_body =>
      'The message hops from phone to phone over Bluetooth until it reaches someone with signal.';

  @override
  String sos_nearby_phones(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count phones with the app nearby.',
      one: '1 phone with the app nearby.',
    );
    return '$_temp0';
  }

  @override
  String get sos_signal_title => 'Where you get signal';

  @override
  String sos_signal_climb(int meters, String direction) {
    return 'Climb $meters m toward $direction';
  }

  @override
  String sos_signal_walk(int meters, String direction) {
    return 'Walk $meters m toward $direction';
  }

  @override
  String sos_signal_detail(String distance, int minutes) {
    return '$distance · about $minutes min';
  }

  @override
  String get sos_signal_on_trail => 'on the trail';

  @override
  String sos_signal_towers(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count GSM towers visible from there',
      one: '1 GSM tower visible from there',
    );
    return '$_temp0';
  }

  @override
  String get sos_signal_here => 'You should have signal for 112 right here.';

  @override
  String get sos_signal_go => 'Take me there';

  @override
  String get compass_n => 'north';

  @override
  String get compass_ne => 'north-east';

  @override
  String get compass_e => 'east';

  @override
  String get compass_se => 'south-east';

  @override
  String get compass_s => 'south';

  @override
  String get compass_sw => 'south-west';

  @override
  String get compass_w => 'west';

  @override
  String get compass_nw => 'north-west';

  @override
  String get sos_footer =>
      '112 also works via any carrier network. If you can\'t speak: SMS 113 (only if your number is registered with 113).';

  @override
  String get sos_responder_coming => 'I\'m coming to help';

  @override
  String get sos_responder_cancel => 'Cancel';

  @override
  String get sos_sms_coords_btn => 'SMS Coordinates';

  @override
  String get sos_sms_113_btn => 'SMS 113';

  @override
  String get sos_salvamont_label => 'Salvamont';

  @override
  String nav_hikers_on_trail(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count more hikers on the trail now',
      one: '1 more hiker on the trail now',
    );
    return '$_temp0';
  }

  @override
  String get nav_report_semantics => 'Report something on the trail';

  @override
  String nav_group_semantics(int count) {
    return 'Your group, $count people';
  }

  @override
  String off_trail_body_side(int meters, String side) {
    String _temp0 = intl.Intl.selectLogic(side, {
      'left': 'The trail is $meters m to your left',
      'right': 'The trail is $meters m to your right',
      'other': 'The trail is $meters m away',
    });
    return '$_temp0';
  }

  @override
  String get off_trail_how_back => 'How do you want to get back?';

  @override
  String get off_trail_opt_back => 'The way you came';

  @override
  String get off_trail_opt_short => 'Shortest';

  @override
  String get off_trail_opt_flat => 'Least climbing';

  @override
  String get off_trail_safest => 'safest';

  @override
  String off_trail_back_desc(String distance, int minutes) {
    return '$distance · $minutes min · on your track, already walked';
  }

  @override
  String off_trail_terrain_desc(
    String distance,
    int minutes,
    int ascent,
    int slope,
  ) {
    return '$distance · $minutes min · +$ascent m · slope up to $slope°';
  }

  @override
  String get off_trail_show_route => 'Show me the way';

  @override
  String get off_trail_snooze_sub => 'no alerts for 15 min';

  @override
  String get off_trail_snooze_cta => 'I know, I\'m going this way';

  @override
  String get off_trail_checkin_title => 'Is everything okay?';

  @override
  String get off_trail_checkin_ok => 'Yes, I\'m fine';

  @override
  String get off_trail_checkin_help => 'I need help';

  @override
  String get group_intro =>
      'You see each other on the map and get an alert if someone falls behind.';

  @override
  String get group_your_code => 'Your group code';

  @override
  String get group_send_code => 'Send code';

  @override
  String get group_show_qr => 'Show QR code';

  @override
  String group_members_title(int count) {
    return 'In group ($count)';
  }

  @override
  String group_member_with_you(String distance) {
    return 'with you · $distance';
  }

  @override
  String group_member_ahead(String distance) {
    return 'ahead · $distance';
  }

  @override
  String group_member_behind(String distance) {
    return 'behind · $distance';
  }

  @override
  String get group_member_off_trail => 'went off trail';

  @override
  String get group_join_label => 'Got a code?';

  @override
  String get group_join_hint => 'e.g. K7P4 2X9M';

  @override
  String get group_join => 'Join';

  @override
  String get group_ble_note =>
      'Also works without signal, over Bluetooth, as long as you stay within a few hundred metres.';

  @override
  String get group_create => 'Create group';

  @override
  String get group_leave => 'Leave group';

  @override
  String get group_display_name => 'Your name in the group';

  @override
  String get group_family_link => 'Link for family';

  @override
  String get group_family_link_body =>
      'People at home can see where you are, no account or app needed.';

  @override
  String get group_family_link_active => 'Link is active';

  @override
  String get group_family_link_stop => 'Stop link';

  @override
  String group_family_link_share(String url) {
    return 'See where I am on the mountain: $url';
  }

  @override
  String get group_family_link_offline =>
      'The family link works only with signal.';

  @override
  String get group_family_watching => 'Family is watching the group';

  @override
  String group_alert_behind(String name, String distance) {
    return '$name fell behind · $distance';
  }

  @override
  String group_alert_off_trail(String name) {
    return '$name went off trail';
  }

  @override
  String get group_plan_trail_label => 'Trail / destination';

  @override
  String get group_plan_trail_hint => 'e.g. Piatra Mare';

  @override
  String get group_plan_tomorrow => 'Tomorrow 08:30';

  @override
  String get group_plan_saturday => 'Saturday 08:00';

  @override
  String get group_plan_sunday => 'Sunday 08:30';

  @override
  String get group_plan_meeting_label => 'Meeting point';

  @override
  String get group_plan_meeting_hint => 'e.g. Trailhead parking';

  @override
  String get group_plan_attached_code => 'Attached group code:';

  @override
  String get group_plan_copy => 'Copy';

  @override
  String get group_plan_copied => 'Copied';

  @override
  String get group_plan_send_invite => 'Send invite';

  @override
  String get group_plan_invite_title => 'Hike invite';

  @override
  String group_plan_when(String when) {
    return 'When: $when';
  }

  @override
  String group_plan_meeting_prefix(String place) {
    return 'Meeting point: $place';
  }

  @override
  String get group_code_invalid => 'Enter a valid 6- or 8-character code.';

  @override
  String get group_copy_code_tooltip => 'Copy code';

  @override
  String get group_share_code_tooltip => 'Share with friends';

  @override
  String get group_qr_hint =>
      'Friends can scan this QR code to join right away (also works offline via Bluetooth).';

  @override
  String get group_you_label => 'You';

  @override
  String get group_hiker_default => 'Hiker';

  @override
  String get approx_location_title => 'Approximate location';

  @override
  String get approx_location_body =>
      'Location is approximate. You need precise location for navigation.';

  @override
  String get approx_location_enable => 'Enable precise location';

  @override
  String get approx_location_continue => 'Continue anyway';

  @override
  String group_away(String distance) {
    return '$distance away';
  }

  @override
  String get group_mode_ble => 'Bluetooth Group · offline';

  @override
  String get group_mode_online => 'Active Group · Server + Bluetooth';

  @override
  String get report_title => 'What did you see?';

  @override
  String get report_subtitle =>
      'Others see it on the map and get alerted when nearby.';

  @override
  String get report_kind_bear => 'Bear';

  @override
  String get report_kind_deer => 'Animals';

  @override
  String get report_kind_dogs => 'Shepherd dogs';

  @override
  String get report_kind_ice_mud => 'Ice / mud';

  @override
  String get report_kind_fallen_tree => 'Fallen tree';

  @override
  String get report_kind_snow => 'Snow';

  @override
  String get report_kind_spring => 'Spring';

  @override
  String get report_kind_viewpoint => 'Viewpoint';

  @override
  String get report_kind_shelter => 'Shelter';

  @override
  String get report_note_label => 'A few words (optional)';

  @override
  String get report_note_hint => 'e.g. fresh tracks near the spring';

  @override
  String get report_pick_first => 'Choose what you saw';

  @override
  String report_send(String kind) {
    return 'Send: $kind';
  }

  @override
  String get report_gallery => 'Choose from gallery';

  @override
  String get report_hold_hint =>
      'Photo location is removed automatically. Press and hold an icon to send right away.';

  @override
  String report_ahead_title(String kind) {
    return '$kind ahead';
  }

  @override
  String report_ahead_meta(String distance, String ago, num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'confirmed by $count hikers',
      one: 'confirmed by 1 hiker',
    );
    return '$distance away · $ago · $_temp0';
  }

  @override
  String get report_still_there => 'Still there';

  @override
  String get report_gone => 'Gone';

  @override
  String get report_spring_flowing => 'Water flowing';

  @override
  String get report_spring_dry => 'Dry';

  @override
  String get conditions_title => 'Trail conditions today';

  @override
  String conditions_from(int count) {
    return 'from $count hikers';
  }

  @override
  String get conditions_mud => 'Mud';

  @override
  String get conditions_tree => 'Fallen tree';

  @override
  String get conditions_snow => 'Snow';

  @override
  String get conditions_water => 'Water';

  @override
  String lock_nav_title(String instruction, String distance) {
    return '$instruction · $distance';
  }

  @override
  String lock_nav_text(String remaining, String eta, String sunset) {
    return '$remaining left · arrive $eta · sunset $sunset';
  }

  @override
  String lock_hazard_title(String kind, String distance) {
    return '$kind $distance ahead';
  }

  @override
  String get lock_finished_title => 'Well done, you finished the hike!';

  @override
  String lock_finished_body(String distance, String duration) {
    return '$distance · $duration · tap to add photos and a note.';
  }

  @override
  String get sos_banner_resolve => 'Resolved / Cancel SOS';

  @override
  String get sos_banner_pending_retry => 'SOS pending · retrying automatically';

  @override
  String get sos_banner_offline_ble => '📡 Offline SOS · sent via Bluetooth';

  @override
  String get sos_banner_active_zero =>
      'Active SOS · Broadcast to hikers within 5 km (waiting for responders)';

  @override
  String sos_banner_active_responders(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count hikers are coming to you',
      one: '1 hiker is coming to you',
    );
    return 'SOS Active · $_temp0';
  }

  @override
  String sos_banner_nearest_suffix(String base, String dist, int min) {
    return '$base · nearest $dist (~$min min)';
  }

  @override
  String sos_banner_ble_acks(num count, String etaSuffix) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count hikers',
      one: '1 hiker',
    );
    return '✓ Picked up via Bluetooth by $_temp0$etaSuffix';
  }

  @override
  String get sos_banner_relayed_online =>
      '✓ Alert reached server via nearby hiker';

  @override
  String get sos_banner_offline_info =>
      'Alert is automatically broadcast via Bluetooth and will sync online once signal returns.';

  @override
  String get sos_banner_battery_tip =>
      '🔋 Offline battery saver: turn on Airplane Mode, keep Bluetooth and GPS active, and lock your screen.';

  @override
  String get sos_responder_ble_header => '🆘 Nearby SOS Alert · via Bluetooth';

  @override
  String get sos_responder_online_header => '🆘 Nearby hiker needs help!';

  @override
  String sos_responder_hops(num hops) {
    String _temp0 = intl.Intl.pluralLogic(
      hops,
      locale: localeName,
      other: '$hops-hop relay',
      one: '1-hop relay',
    );
    return '$_temp0';
  }

  @override
  String get sos_responder_ble_ack_sent =>
      'Offline rescue route active · confirmation sent via Bluetooth';

  @override
  String sos_responder_dem_route(int count) {
    return 'DEM A* rescue route active ($count responders)';
  }

  @override
  String sos_salvamont_ridge(String counties) {
    return 'Ridge $counties';
  }

  @override
  String sos_terrain_route_to(String name) {
    return 'Terrain route to $name';
  }

  @override
  String get community_title => 'Community';

  @override
  String get community_tab_friends => 'Friends';

  @override
  String get community_tab_nearby => 'Near me';

  @override
  String get community_tab_country => 'Recent';

  @override
  String community_post_summit(String name, String peak) {
    return '$name climbed $peak';
  }

  @override
  String community_post_hiked(String name, String trail) {
    return '$name hiked $trail';
  }

  @override
  String community_post_added(String name, String trail) {
    return '$name added $trail';
  }

  @override
  String community_post_list(String name, String list) {
    return '$name made a list: $list';
  }

  @override
  String community_bravo(int count) {
    return 'Bravo! · $count';
  }

  @override
  String community_comments(int count) {
    return 'Comments · $count';
  }

  @override
  String get community_want_too => 'Me too';

  @override
  String get community_saved_toast => 'Saved. Find it in Saved.';

  @override
  String get community_friends_guest => 'Sign in to see your friends\' hikes.';

  @override
  String get community_friends_empty => 'You don\'t follow anyone yet.';

  @override
  String get community_friends_empty_action => 'See hikes near you';

  @override
  String get community_nearby_map_fallback => 'Showing what\'s around the map.';

  @override
  String get community_empty => 'Nothing here yet.';

  @override
  String get community_stat_distance => 'Distance';

  @override
  String get community_stat_ascent => 'Ascent';

  @override
  String get community_stat_time => 'Time';

  @override
  String get account_needed_community =>
      'Create an account to see what your friends are up to and who cheered you on.';

  @override
  String get notifications_title => 'Notifications';

  @override
  String get notifications_empty => 'Nothing new yet.';

  @override
  String notif_trail_like(String user, String trail) {
    return '$user cheered $trail';
  }

  @override
  String notif_trail_comment(String user, String trail) {
    return '$user wrote on $trail';
  }

  @override
  String notif_new_follower(String user) {
    return '$user follows you now';
  }

  @override
  String notif_trail_share(String user) {
    return '$user sent you a trail';
  }

  @override
  String notif_list_share(String user) {
    return '$user sent you a list';
  }

  @override
  String notif_summit_log_create(String user, String trail) {
    return '$user hiked $trail';
  }

  @override
  String notif_mention(String user, String trail) {
    return '$user mentioned you on $trail';
  }

  @override
  String get me_guest_name => 'No account';

  @override
  String me_friends(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count friends',
      one: '1 friend',
    );
    return '$_temp0';
  }

  @override
  String me_public_hikes(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count public hikes',
      one: '1 public hike',
    );
    return '$_temp0';
  }

  @override
  String me_year_title(int year) {
    return '$year in the mountains';
  }

  @override
  String get me_year_hikes => 'hikes';

  @override
  String get me_year_walked => 'walked';

  @override
  String get me_year_climbed => 'climbed';

  @override
  String get me_year_none => 'No hikes this year yet.';

  @override
  String me_everest_pct(int pct) {
    return 'You climbed $pct% of an Everest.';
  }

  @override
  String me_everest(num whole, String frac) {
    String _temp0 = intl.Intl.pluralLogic(
      whole,
      locale: localeName,
      other: '$whole Everests',
      one: '1 Everest',
    );
    String _temp1 = intl.Intl.selectLogic(frac, {
      'none': '',
      'third': ' and a third',
      'half': ' and a half',
      'twothirds': ' and two thirds',
      'other': '',
    });
    return 'You climbed $_temp0$_temp1.';
  }

  @override
  String get me_massifs_title => 'My massifs';

  @override
  String me_massifs_count(int done, int total) {
    return '$done of $total';
  }

  @override
  String get me_month_title => 'One hike a month';

  @override
  String me_month_streak(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count months in a row',
      one: '1 month in a row',
      zero: 'Start this month',
    );
    return '$_temp0';
  }

  @override
  String get me_journal_row => 'My journal';

  @override
  String get me_journal_sub => 'Peaks, kilometres, map of your hikes';

  @override
  String get me_packing_row => 'What to pack';

  @override
  String get me_packing_sub => 'Short list by season and length';

  @override
  String get me_emergency_row => 'Emergency contact';

  @override
  String get me_emergency_none => 'Not set';

  @override
  String get journal_map => 'Map of my hikes';

  @override
  String get journal_km_year => 'Kilometres per year';

  @override
  String get journal_peaks => 'Peaks climbed';

  @override
  String get journal_massifs => 'Massifs';

  @override
  String get journal_empty => 'No hikes yet. Start one from Explore.';

  @override
  String get journal_partial => 'Showing hikes on this phone only.';

  @override
  String get packing_title => 'What to pack';

  @override
  String get packing_season => 'Season';

  @override
  String get packing_summer => 'Summer';

  @override
  String get packing_shoulder => 'Spring or autumn';

  @override
  String get packing_winter => 'Winter';

  @override
  String get packing_duration => 'How long';

  @override
  String get packing_hours => 'A few hours';

  @override
  String get packing_day => 'A full day';

  @override
  String get packing_days => 'Several days';

  @override
  String get packing_altitude => 'How high';

  @override
  String get packing_low => 'Below 1 500 m';

  @override
  String get packing_mid => '1 500 – 2 000 m';

  @override
  String get packing_high => 'Above 2 000 m';

  @override
  String get pack_water => 'Water (at least 1.5 l)';

  @override
  String get pack_food => 'Food and something sweet';

  @override
  String get pack_phone => 'Charged phone + power bank';

  @override
  String get pack_map => 'Map downloaded offline';

  @override
  String get pack_firstaid => 'First-aid kit';

  @override
  String get pack_whistle => 'Whistle';

  @override
  String get pack_headlamp => 'Head torch';

  @override
  String get pack_rain => 'Rain jacket';

  @override
  String get pack_warm => 'Warm layer (fleece)';

  @override
  String get pack_hat_gloves => 'Hat and gloves';

  @override
  String get pack_sun => 'Sunglasses and sunscreen';

  @override
  String get pack_boots => 'Boots with good grip';

  @override
  String get pack_poles => 'Trekking poles';

  @override
  String get pack_crampons => 'Crampons or microspikes';

  @override
  String get pack_gaiters => 'Gaiters';

  @override
  String get pack_sleeping => 'Sleeping bag';

  @override
  String get pack_shelter => 'Tent or a cabin booking';

  @override
  String get pack_purify => 'Water purification tablets';

  @override
  String get pack_id_cash => 'ID + cash';

  @override
  String get pack_trash => 'Bag for rubbish';

  @override
  String get packing_footer => 'Salvamont 0725 826 668';

  @override
  String get settings_section_account => 'Account';

  @override
  String get settings_section_app => 'Map and app';

  @override
  String get settings_section_about => 'About';

  @override
  String get salvamont_kind_refuge => 'Rescue refuge (unmanned)';

  @override
  String get salvamont_kind_seasonal => 'Seasonal rescue post';

  @override
  String get salvamont_kind_base => 'Rescue base, 24/7';

  @override
  String get salvamont_from_trail => 'from the trail';

  @override
  String get salvamont_from_you => 'from you';

  @override
  String get salvamont_route_to_base => 'Route to the Salvamont base';

  @override
  String get waze_photo_verified => 'Photo verified on site';

  @override
  String get waze_photo_exif_stripped => 'Photo with location removed';

  @override
  String get waze_ago_now => 'just now';

  @override
  String waze_ago_minutes(int minutes) {
    return '$minutes min ago';
  }

  @override
  String waze_ago_hours(int hours) {
    return '$hours h ago';
  }

  @override
  String waze_ago_days(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days days ago',
      one: '1 day ago',
    );
    return '$_temp0';
  }

  @override
  String get filter_train_accessible =>
      'By train (reachable from a railway station)';

  @override
  String get sort_by => 'Sort by';

  @override
  String duration_hours_minutes(int hours, int minutes) {
    return '$hours h $minutes min';
  }

  @override
  String duration_hours_only(int hours) {
    return '$hours h';
  }

  @override
  String duration_minutes_only(int minutes) {
    return '$minutes min';
  }

  @override
  String get map_zoom_in_a11y => 'Zoom in';

  @override
  String get map_zoom_out_a11y => 'Zoom out';

  @override
  String get chip_loop => 'Loop';

  @override
  String get nav_finish_tour => 'Finish hike';

  @override
  String get trail_connections_title => 'You can keep going';

  @override
  String trail_connection_plain(String name) {
    return 'Continue with $name';
  }

  @override
  String trail_connection_station(String name, String station) {
    return 'Link it with $name to reach $station station';
  }

  @override
  String trail_connection_gap(String distance) {
    return 'starts $distance from the end';
  }

  @override
  String photo_credit(String author, String license) {
    return 'Photo: $author · $license';
  }

  @override
  String get layers_zoom_hint =>
      'Satellite layers are sharp only from far away';

  @override
  String get layers_zoom_hint_action => 'Zoom out';

  @override
  String get sos_active_here => 'You are here';

  @override
  String sos_active_salvamont_national(String phone) {
    return 'Salvamont $phone';
  }

  @override
  String sos_active_nearest_base(String name, String phone) {
    return 'Nearest base: $name · $phone';
  }

  @override
  String trail_weather_ridge_now(String time, int wind, int gust) {
    return 'Ridge wind at $time: $wind km/h, gusts $gust';
  }

  @override
  String trail_weather_ridge_later(String time, int wind) {
    return 'Stronger at $time: $wind km/h';
  }

  @override
  String get steps_permission_reason =>
      'So we know when you\'re standing still and your dot stops jumping';

  @override
  String get steps_permission_allow => 'Allow';

  @override
  String group_rejoin_last(String code) {
    return 'Rejoin group $code';
  }

  @override
  String get group_expired => 'This group has ended. Make a new one.';

  @override
  String get group_offline_fallback =>
      'No internet. The group works over Bluetooth only, with phones close by.';

  @override
  String group_member_last_seen(int minutes) {
    return 'seen $minutes min ago';
  }

  @override
  String get group_waiting_network =>
      'Waiting for signal to reconnect the group';

  @override
  String route_switch_title(String destination) {
    return 'Another path to $destination';
  }

  @override
  String route_switch_body(String extraKm, int extraMin) {
    return '$extraKm km and $extraMin min more than the planned trail';
  }

  @override
  String route_switch_body_shorter(String savedKm) {
    return '$savedKm km shorter than the planned trail';
  }

  @override
  String get route_switch_accept => 'Yes, switch';

  @override
  String get route_switch_keep => 'Stay on mine';

  @override
  String route_switch_offline(String destination) {
    return 'Looks like another path to $destination. Stop the alerts?';
  }

  @override
  String get route_switch_offline_yes => 'Yes';

  @override
  String get route_switch_offline_no => 'No';

  @override
  String get route_switch_destination_fallback => 'your destination';

  @override
  String incoming_sos_title(String name) {
    return '$name needs help';
  }

  @override
  String get incoming_sos_someone => 'Someone';

  @override
  String incoming_sos_distance(String distance) {
    return '$distance from you';
  }

  @override
  String get incoming_sos_navigate => 'Go to them';

  @override
  String get incoming_sos_coming => 'I\'m coming';

  @override
  String get incoming_sos_seen => 'Seen';

  @override
  String incoming_sos_resolved(String name) {
    return '$name doesn\'t need help anymore';
  }

  @override
  String get incoming_sos_coming_sent => 'We told them you\'re coming';

  @override
  String get incoming_sos_coming_failed =>
      'Couldn\'t send it. Try again when you have signal.';

  @override
  String get incoming_sos_channel_name => 'SOS from other hikers';

  @override
  String get incoming_sos_channel_description =>
      'Rings when someone near you asks for help';

  @override
  String get incoming_sos_fullscreen_reason =>
      'So SOS alerts can cover the whole screen, even when the phone is locked';

  @override
  String get incoming_sos_fullscreen_allow => 'Allow';

  @override
  String get crash_log_share => 'Send error log';

  @override
  String get compass_calibrate_hint =>
      'Calibrate the compass: move the phone in a figure 8';

  @override
  String get nav_continue_session_title => 'Continue your hike?';

  @override
  String get nav_continue_session_body => 'The app closed unexpectedly twice.';

  @override
  String get nav_continue_session_yes => 'Yes, continue';

  @override
  String get nav_continue_session_no => 'No, end the hike';

  @override
  String get nav_safe_start_banner =>
      'The app closed twice. Map follow is off; tap the arrow to turn it on.';

  @override
  String get nav_minimize_map => 'Map';

  @override
  String nav_mini_bar(String trail, String km) {
    return 'On a hike · $trail · $km km left';
  }

  @override
  String nav_mini_bar_recording(String km) {
    return 'Recording · $km km';
  }

  @override
  String get nav_mini_bar_return => 'Back to the hike';

  @override
  String get trail_switch_to_this => 'Switch to this trail';

  @override
  String get trail_switch_confirm_title => 'Switch trail?';

  @override
  String get trail_switch_confirm_body =>
      'What you walked so far stays saved. We\'ll take you the shortest way to the new trail.';

  @override
  String get trail_switch_confirm_yes => 'Switch';

  @override
  String get trail_switch_confirm_no => 'Keep mine';

  @override
  String trail_switch_too_far(String km) {
    return 'This trail is $km km away. Start it when you\'re closer.';
  }

  @override
  String get trail_switch_no_position =>
      'Waiting for your GPS position. Try again in a moment.';

  @override
  String get trail_switch_straight_line =>
      'No route found: we show the straight line to the trail. Watch your step.';

  @override
  String get trail_switch_failed => 'Couldn\'t switch the trail.';

  @override
  String get trail_switch_approach => 'Walk to the trail';

  @override
  String get peak_finder_title => 'Which peak is in front of me?';

  @override
  String peak_finder_on_peak(String name, int ele) {
    return 'You\'re on $name ($ele m)';
  }

  @override
  String get peak_finder_show_on_map => 'On the map';

  @override
  String get peak_unverified => 'unverified';

  @override
  String gpsWarmupBanner(int count, int total) {
    return 'Stabilizing GPS lock ($count/$total)…';
  }

  @override
  String get gpsHealthBatteryWarningTitle =>
      'Battery saver active — GPS may pause';

  @override
  String get gpsHealthBatteryWarningBody =>
      'Allow unrestricted battery use so your track doesn\'t pause in your pocket.';

  @override
  String get gpsHealthFixBatteryButton => 'Allow unrestricted';

  @override
  String gpsHealthOldLocationBanner(int seconds) {
    return 'GPS signal stalled for ${seconds}s — restarting…';
  }

  @override
  String gpsHealthExcursionBanner(int accuracy) {
    return 'Weak GPS accuracy ($accuracy m) — keep phone near top of pack';
  }

  @override
  String get gpsHealthRestartedToast =>
      'Restarted GPS receiver to recover signal.';

  @override
  String get gpsHealthManualRecoveryHint =>
      'Auto-recovery exhausted. Check phone GPS and battery settings.';

  @override
  String get cropTrackTitle => 'Crop track ends';

  @override
  String cropTrackVehicleBanner(int minutes) {
    return 'Looks like you drove the last $minutes min. Trim that part?';
  }

  @override
  String get cropTrackTrimAction => 'Trim driving tail';

  @override
  String get cropTrackStartLabel => 'Start';

  @override
  String get cropTrackEndLabel => 'End';

  @override
  String get cropTrackApplyButton => 'Apply crop';

  @override
  String get sunModeToggleLabel => 'Sun Mode (high contrast)';

  @override
  String get trailStickyStartNav => 'Start navigation';

  @override
  String get trailStickyDownload => 'Download offline';

  @override
  String get trailStickyDownloaded => 'Saved offline';

  @override
  String get trailTodayConditionsTitle => 'Today on the trail';

  @override
  String get trailTodayNoReports =>
      'No recent reports. Be the first to report trail conditions.';

  @override
  String get hudHoldToFinishHint => 'Hold 1.5s to finish';

  @override
  String get hudHoldToFinishAccessibilityHint => 'Open finish dialog';

  @override
  String get gpsDiagnosticsTitle => 'GPS & Barometer status';

  @override
  String get gpsDiagnosticsAccuracy => 'Horizontal / vertical accuracy';

  @override
  String get gpsDiagnosticsBatteryOpt => 'Battery optimization';

  @override
  String get gpsDiagnosticsRecoveryCount => 'Auto-recoveries';

  @override
  String mapLayersMaxOverlaysToast(int max) {
    return 'You can enable up to $max overlays at once.';
  }

  @override
  String get mapLayersLegendTitle => 'Quick legend';

  @override
  String get surfaceBreakdownTitle => 'Estimated surface';

  @override
  String get surfaceTrail => 'Trail';

  @override
  String get surfaceForestRoad => 'Forest road';

  @override
  String get surfaceAsphalt => 'Asphalt';

  @override
  String get surfaceRock => 'Rock / scree';

  @override
  String get exploreClearAllFilters => 'Clear all';

  @override
  String exploreShowResultsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Show $count trails',
      one: 'Show 1 trail',
    );
    return '$_temp0';
  }

  @override
  String get voiceCoachToggleLabel => 'Offline voice coach';

  @override
  String get voiceCoachTestButton => 'Test voice';

  @override
  String get voiceCoachMarkingsToggle => 'Announce trail markings';

  @override
  String get verifiedCompletionBadge => 'GPS-verified completion';

  @override
  String verifiedReviewBadge(num pct) {
    return 'Verified hiker ($pct%)';
  }

  @override
  String matchedTrailBanner(String trailName, num pct) {
    return 'Auto-matched trail: $trailName ($pct%)';
  }

  @override
  String get airplaneTipBannerTitle => 'Mountain tip: save ~40% battery';

  @override
  String get airplaneTipBannerBody =>
      'With no signal, Airplane Mode stops battery drain. GPS and offline maps keep working.';

  @override
  String get liveCheckInExtend30m => '+30 min ETA';

  @override
  String get liveCheckInExtendedToast =>
      'Notified watchers of a ~30 min extension.';

  @override
  String massifPackDownloadButton(num sizeMb) {
    return 'Download massif ($sizeMb MB)';
  }

  @override
  String get massifPackReadyBadge => 'Massif ready offline';

  @override
  String get wifiAutoDownloadSavedToggle => 'Auto-download Saved on Wi-Fi';

  @override
  String peakFinderCalibrationSaved(String deg) {
    return 'Compass calibration saved ($deg°)';
  }

  @override
  String get peakFinderExportPanorama => 'Save labeled panorama';

  @override
  String get tripAssistantEntryTitle => 'Trip Assistant';

  @override
  String get tripAssistantTitle => 'Trip Assistant';

  @override
  String get tripAssistantRunButton => 'Find my trail';

  @override
  String tripAssistantSafetyBadge(String status) {
    return 'Daylight margin: $status';
  }

  @override
  String routeIntelligenceGradeWarning(num pct, Object segmentKm) {
    return 'Steep grade ($pct%) over $segmentKm km';
  }

  @override
  String get routeIntelligenceExposureNote => 'Exposed alpine ridge';

  @override
  String get flyoverStartButton => '3D Flyover (15s)';

  @override
  String get flyoverStopButton => 'Stop flyover';

  @override
  String get activityHeatmapTitle => 'My Hike Heatmap';

  @override
  String carpathianPassportTitle(num done) {
    return 'Carpathian Passport ($done/32)';
  }

  @override
  String get hikeRecapShareButton => 'Share recap card';

  @override
  String get caloriesEstimatedLabel => 'Estimated burn';

  @override
  String get exportWatchGpxButton => 'Export GPX to watch';

  @override
  String get healthSyncConnectTitle => 'Health Connect / Apple Health';

  @override
  String get plannerTabAnchors => 'Waypoints';

  @override
  String get plannerTabElevation => 'Elevation';

  @override
  String get plannerTabSettings => 'Profile & pace';

  @override
  String get plannerFitnessLabel => 'Your pace';

  @override
  String get plannerFitnessRelaxed => 'Relaxed';

  @override
  String get plannerFitnessSteady => 'Steady';

  @override
  String get plannerFitnessModerate => 'Moderate';

  @override
  String get plannerFitnessFast => 'Fast';

  @override
  String get plannerFitnessVeryFast => 'Very fast';

  @override
  String get plannerMaxSacLabel => 'Max alpine grade (SAC)';

  @override
  String get plannerAvoidSteepLabel => 'Avoid steep slopes';

  @override
  String get plannerWaytypeBreakdownTitle => 'Way types';

  @override
  String plannerDifficultyDualBadge(String fitness, String tech) {
    return 'Fitness $fitness · Tech $tech';
  }

  @override
  String get plannerOffGridTitle => 'Point isn\'t on a mapped trail';

  @override
  String get plannerOffGridBody =>
      'How would you like to connect this segment?';

  @override
  String get plannerOffGridRouteNearest => 'Route to nearest trail';

  @override
  String get plannerOffGridContinueDirect => 'Continue off-grid';

  @override
  String get plannerOffGridMoveAnchor => 'Move waypoint';

  @override
  String get plannerOffGridRetry => 'Retry segment';

  @override
  String get plannerOffGridRetryingToast => 'Retrying route…';

  @override
  String get navWrongDirectionTitle => 'Heading in the wrong direction';

  @override
  String navWrongDirectionBody(int meters) {
    return 'You\'ve moved $meters m back along the route. Reverse navigation?';
  }

  @override
  String get navWrongDirectionReverseAction => 'Reverse';

  @override
  String get navWrongDirectionKeepAction => 'Keep original';

  @override
  String get navWrongDirectionReversedToast => 'Navigation direction reversed.';

  @override
  String get plannerCloseLoopAction => 'Close loop';

  @override
  String get plannerOutAndBackAction => 'Out & back';

  @override
  String plannerAlertBannerTitle(int count) {
    return 'Route alerts ($count)';
  }

  @override
  String plannerAlertNoWater(String km) {
    return 'No known water source for $km km';
  }

  @override
  String get plannerPoiFilterAll => 'All';

  @override
  String get plannerPoiHutRefuge => 'Huts & shelters';

  @override
  String get plannerPoiWater => 'Water';

  @override
  String get plannerPoiTrainBus => 'Train & bus';

  @override
  String get plannerPoiParking => 'Parking';

  @override
  String get plannerPoiSalvamont => 'Mountain rescue';

  @override
  String get plannerPoiIncludeOnRoute => 'Include on route';

  @override
  String plannerPoiAddedToast(String name) {
    return 'Added \"$name\" to route.';
  }

  @override
  String get multiDayOpenPlannerButton => 'Multi-day split';

  @override
  String get multiDayTitle => 'Multi-day itinerary';

  @override
  String multiDayDaysLabel(int days) {
    return 'Number of days: $days';
  }

  @override
  String multiDayHoursPerDayLabel(String hours) {
    return 'Hours per day: $hours h';
  }

  @override
  String get multiDaySnapToHutsLabel => 'Snap stages to huts & shelters';

  @override
  String multiDayDayTab(int day) {
    return 'Day $day';
  }

  @override
  String get multiDaySummaryTab => 'Summary';

  @override
  String multiDayClimbWarning(int gainM) {
    return 'Heavy climb day: over $gainM m gain';
  }

  @override
  String multiDaySunsetWarning(String time) {
    return 'Risk of darkness after ridge sunset ($time)';
  }

  @override
  String get multiDayExportBundleButton => 'Export stages (GPX)';

  @override
  String get routeWeatherTitle => 'Weather along route';

  @override
  String get routeWeatherOfflineFallback =>
      'Offline: showing elevation and sunset safety times.';

  @override
  String get routeWeatherCheckpointStart => 'Start';

  @override
  String get routeWeatherCheckpointMid => 'Mid';

  @override
  String get routeWeatherCheckpointPeak => 'High point';

  @override
  String get routeWeatherCheckpointFinish => 'Finish';

  @override
  String get trailHighlightsTitle => 'Trail highlights';

  @override
  String get trailHighlightsEmpty =>
      'No highlights yet. Share a useful spot after your hike.';

  @override
  String get trailHighlightsAddTipButton => 'Add tip';

  @override
  String get trailHighlightTipHint =>
      'Tips on terrain, water, exposed sections…';

  @override
  String get trailHighlightTipTooShort =>
      'Please write at least 4 words so your tip is helpful.';

  @override
  String trailHighlightHelpfulCount(int count) {
    return 'Helpful ($count)';
  }

  @override
  String get trailHighlightGpsVerifiedLabel => 'GPS-verified on trail';

  @override
  String get trailHighlightPrivateLandWarning =>
      'Note: restricted access or private land.';

  @override
  String get trailViewTitle => 'Trail View photos';

  @override
  String get trailViewFilterSeasonAll => 'All seasons';

  @override
  String get trailViewFilterSpring => 'Spring';

  @override
  String get trailViewFilterSummer => 'Summer';

  @override
  String get trailViewFilterAutumn => 'Autumn';

  @override
  String get trailViewFilterWinter => 'Winter';

  @override
  String get trailViewReportTitle => 'Report photo';

  @override
  String get trailViewReportOutdated => 'Outdated conditions';

  @override
  String get trailViewReportWrongPosition => 'Wrong position on map';

  @override
  String get trailViewReportAccessBlocked => 'Access not permitted';

  @override
  String get postTourHighlightsTitle => 'Suggest highlights from your photos';

  @override
  String postTourHighlightsSubtitle(int count) {
    return 'Found $count photos taken right along the trail.';
  }

  @override
  String get postTourHighlightsPublishButton => 'Publish selected highlights';

  @override
  String get postTourPinHighlightButton => 'Pin highlight';

  @override
  String get seasonalityTitle => 'Best time to go';

  @override
  String seasonalityBestMonthsLabel(String months) {
    return 'Peak months: $months';
  }

  @override
  String get seasonalityWinterAdvisory =>
      'Above 1,800 m: winter requires crampons, ice axe, and avalanche check.';

  @override
  String get navScreenTimeoutTitle => 'Navigation screen timeout';

  @override
  String get navScreenTimeoutKeepOn => 'Keep screen on';

  @override
  String get navScreenTimeoutSystem => 'System default';

  @override
  String get navScreenTimeoutWakeForTurns => 'Wake for approaching turns';

  @override
  String get navScreenTimeoutWakeShort => 'Turn wake';

  @override
  String get navClimbsTitle => 'Upcoming climbs';

  @override
  String get navClimbsAutoSwitchLabel => 'Auto-open on climbs';

  @override
  String get navClimbsAutoSwitchOff => 'Off';

  @override
  String get navClimbsAutoSwitchClimbs => 'Climbs only';

  @override
  String get navClimbsAutoSwitchBoth => 'Climbs & descents';

  @override
  String navClimbsPositionLabel(int current, int total) {
    return 'Climb $current of $total';
  }

  @override
  String navClimbsRemainingAscent(int meters) {
    return 'Ascent left: +$meters m';
  }

  @override
  String get navClimbsUpcomingWaypoints => 'Upcoming waypoints';

  @override
  String get returnToStartReminderTitle => 'Back at your starting point';

  @override
  String get returnToStartReminderBody =>
      'You\'ve stopped near the start. Finish recording this activity?';

  @override
  String get returnToStartStopNowAction => 'Finish activity';

  @override
  String get returnToStartKeepGoingAction => 'Keep recording';

  @override
  String get offlineProfileTitle => 'Offline download layers';

  @override
  String get offlineProfileIncludeDem => 'Terrain DEM & slope (~18 MB/region)';

  @override
  String get offlineProfileIncludePhotos => 'Trail View & highlight photos';

  @override
  String get offlineProfileIncludeHighlights => 'Trail highlight tips & text';

  @override
  String offlineDeltaUpdateAllButton(int count, String sizeMb) {
    return 'Update $count regions ($sizeMb MB)';
  }

  @override
  String get offlineDeltaUpToDateBadge => 'Offline maps up to date';

  @override
  String get mapDropPinTrailsNearbyAction => 'Trails starting nearby';

  @override
  String mapDropPinNearbySheetTitle(String km) {
    return 'Trails within $km km';
  }

  @override
  String get mapDropPinTrainBadge => 'Train access nearby';

  @override
  String get mapDropPinEmpty =>
      'No trails found nearby. Expand to 15 km or plan a new route.';

  @override
  String get postTourHighlightTitleLabel => 'Title';

  @override
  String get winterSportModeLabel => 'Activity mode';

  @override
  String get winterSportHiking => 'Hiking';

  @override
  String get winterSportSkiTouring => 'Ski touring';

  @override
  String get winterSportAlpineSki => 'Alpine skiing';

  @override
  String get winterSportSnowboard => 'Snowboarding';

  @override
  String get winterSportSnowshoe => 'Snowshoeing';

  @override
  String winterStatsRunsCount(int count) {
    return '$count runs';
  }

  @override
  String winterStatsDescentM(int meters) {
    return '-$meters m vertical';
  }

  @override
  String winterStatsTopSpeed(String kmh) {
    return 'Top speed $kmh km/h';
  }

  @override
  String get winterLiftAutoDetectTip =>
      'No need to pause on lifts — detected automatically.';

  @override
  String get timelineEditorTitle => 'Timeline editor';

  @override
  String get timelineEditorSplitAction => 'Split segment';

  @override
  String get timelineEditorRemoveSegment => 'Remove segment';

  @override
  String get timelineEditorReclassifyAction => 'Reclassify';

  @override
  String timelineEditorVehicleBanner(int minutes) {
    return 'Detected $minutes min in a vehicle — remove from stats.';
  }

  @override
  String get timelineEditorSegHike => 'Hike / skinning';

  @override
  String get timelineEditorSegSkiRun => 'Ski run';

  @override
  String get timelineEditorSegLift => 'Chairlift / gondola';

  @override
  String get timelineEditorSegPause => 'Pause';

  @override
  String get timelineEditorSegVehicle => 'Vehicle drive';

  @override
  String get driveAwayReminderTitle => 'Still recording in a vehicle?';

  @override
  String get driveAwayReminderBody =>
      'Looks like you\'re driving. Stop recording to keep your stats clean.';

  @override
  String get rideVerdictTitle => 'How it rides';

  @override
  String get rideVerdictVoteAction => 'Report snow surface';

  @override
  String rideVerdictVotesCount(int count) {
    return '$count recent reports';
  }

  @override
  String get rideVerdictNotEnoughData =>
      'Not enough votes yet — showing weather estimate.';

  @override
  String get rideVerdictFirmnessPowder => 'Powder';

  @override
  String get rideVerdictFirmnessPacked => 'Packed';

  @override
  String get rideVerdictFirmnessGranular => 'Granular';

  @override
  String get rideVerdictFirmnessIcy => 'Icy';

  @override
  String get rideVerdictFirmnessWet => 'Wet / heavy';

  @override
  String get rideVerdictCramponsAdvisory =>
      'Recommended: crampons or microspikes on steep slopes.';

  @override
  String get rideVerdictOvernightFreezeAlert =>
      'Overnight freeze: expect icy crust early morning.';

  @override
  String get rideVerdictWindHoldRisk =>
      'Strong ridge winds — lift wind-hold risk.';

  @override
  String get dayPeriodTitle => 'Conditions by day period';

  @override
  String get dayPeriodOvernight => 'Overnight (4p–6a)';

  @override
  String get dayPeriodMorning => 'Morning (6–10a)';

  @override
  String get dayPeriodMidday => 'Midday (10a–1p)';

  @override
  String get dayPeriodAfternoon => 'Afternoon (1–4p)';

  @override
  String dayPeriodSnowPrecip(int prob, String precip) {
    return '$prob% · $precip snow';
  }

  @override
  String get avalancheExposureTitle => 'Slopes over 30°';

  @override
  String avalancheExposureSteepSummary(int meters, int deg) {
    return '$meters m over slopes >= 30° (max $deg°)';
  }

  @override
  String avalancheExposureAspectLabel(String aspect) {
    return 'Dominant aspect: $aspect';
  }

  @override
  String avalancheExposureSafeLowAngle(int deg) {
    return 'No sectors >= 30° along route (max $deg°)';
  }

  @override
  String get avalancheExposureOfflineHint =>
      'Download DEM terrain for slope exposure analysis here.';

  @override
  String get replayTitle => '3D track replay';

  @override
  String get replayPlayAction => 'Play replay';

  @override
  String get replayPauseAction => 'Pause replay';

  @override
  String get replaySkipLiftsAndPauses => 'Skip pauses & lifts';

  @override
  String replaySpeedMultiplier(String rate) {
    return '$rate× speed';
  }

  @override
  String get replayColorBySpeed => 'By speed';

  @override
  String get replayColorBySlope => 'By slope';

  @override
  String replayTopSpeedLabel(String kmh) {
    return 'Peak: $kmh km/h';
  }

  @override
  String get compareTitle => 'Compare activities';

  @override
  String get comparePickActivityA => 'Pick activity A';

  @override
  String get comparePickActivityB => 'Pick activity B';

  @override
  String get compareDistanceMetric => 'Distance';

  @override
  String get compareVerticalGainMetric => 'Elevation gain';

  @override
  String get compareVerticalLossMetric => 'Vertical drop';

  @override
  String get compareTopSpeedMetric => 'Top speed';

  @override
  String get compareActiveTimeMetric => 'Active time';

  @override
  String get compareRunsMetric => 'Runs';

  @override
  String compareDeltaFaster(String delta) {
    return 'Lead: $delta';
  }

  @override
  String get compareOpenButton => 'Compare hikes';

  @override
  String winterRecapRunsBadge(int runs) {
    return '$runs runs';
  }

  @override
  String winterRecapVerticalDropBadge(int meters) {
    return '-$meters m vertical';
  }

  @override
  String winterRecapSpeedBadge(String kmh) {
    return '$kmh km/h';
  }

  @override
  String get plannedTripTitle => 'Planned trips';

  @override
  String get plannedTripCreateButton => 'Create trip';

  @override
  String get plannedTripUpcomingSection => 'Upcoming';

  @override
  String get plannedTripPastSection => 'Past trips';

  @override
  String plannedTripDatesLabel(String dates) {
    return 'Dates: $dates';
  }

  @override
  String get plannedTripInviteShareAction => 'Share invite';

  @override
  String get plannedTripActivateLiveGroup => 'Start live group';

  @override
  String plannedTripGroupActiveToast(String code) {
    return 'Live group active ($code)';
  }

  @override
  String plannedTripCompanionsLabel(int count) {
    return '$count companions';
  }

  @override
  String get plannedTripEmptyState =>
      'No planned trips yet. Invite friends to an upcoming mountain day.';

  @override
  String get seasonCompareTitle => 'Season comparison';

  @override
  String seasonCompareYtdLabel(String date) {
    return 'Through $date';
  }

  @override
  String get seasonCompareFullSeasonLabel => 'Full season';

  @override
  String seasonCompareStreakDays(int days) {
    return 'Longest streak: $days days';
  }

  @override
  String seasonCompareWinterDays(int days) {
    return 'Winter days: $days';
  }

  @override
  String get seasonCompareRodeWithTitle => 'Went with';

  @override
  String get offlineAutoUpdateTitle => 'Automatic offline updates';

  @override
  String get offlineAutoUpdateWifiOnly => 'Wi-Fi only';

  @override
  String get offlineAutoUpdateWifiAndCellular => 'Wi-Fi + Cellular';

  @override
  String get offlineAutoUpdateManual => 'Manual only';

  @override
  String get offlineAutoUpdateFooter =>
      'Automatically syncs outdated massif packs and vector regions.';

  @override
  String offlineAutoUpdateLastChecked(String when) {
    return 'Last checked: $when';
  }

  @override
  String get offlineAutoUpdateNever => 'Never';

  @override
  String get nav_waiting_for_position => 'Waiting for position…';

  @override
  String get nav_env_hazard_wildfire => 'Wildfire nearby';

  @override
  String get nav_env_hazard_forest_disturbance => 'Forest disturbance nearby';

  @override
  String get nav_env_hazard_generic => 'Environmental hazard on trail';

  @override
  String get slope_avalanche_disclaimer => 'Not an avalanche forecast.';

  @override
  String get anm_nivology_bulletin_link => 'ANM avalanche bulletin';

  @override
  String get moderation_more_actions => 'More actions';

  @override
  String get moderation_report => 'Report';

  @override
  String get moderation_report_title => 'Report content';

  @override
  String get moderation_report_subtitle =>
      'Tell us why this shouldn\'t appear here.';

  @override
  String get moderation_reason_inappropriate =>
      'Inappropriate or offensive content';

  @override
  String get moderation_reason_dangerous_info => 'Dangerous trail information';

  @override
  String get moderation_reason_privacy =>
      'Privacy violation (faces, homes, license plates)';

  @override
  String get moderation_reason_spam => 'Spam or advertising';

  @override
  String get moderation_reason_harassment => 'Harassment or abuse';

  @override
  String get moderation_report_note_hint => 'Optional details';

  @override
  String get moderation_report_submit => 'Submit report';

  @override
  String get moderation_report_sent =>
      'Thank you! We hid this content for you and will review it.';

  @override
  String get moderation_report_rate_limited =>
      'You\'ve reached the daily report limit. Try again tomorrow.';

  @override
  String get moderation_report_error =>
      'Could not submit the report. Please try again.';

  @override
  String moderation_block_user(String name) {
    return 'Block $name';
  }

  @override
  String get moderation_block_generic => 'Block user';

  @override
  String moderation_block_confirm_title(String name) {
    return 'Block $name?';
  }

  @override
  String moderation_block_confirm_body(String name) {
    return 'You will no longer see posts or comments from $name.';
  }

  @override
  String get moderation_block_confirm_action => 'Block';

  @override
  String moderation_blocked_toast(String name) {
    return 'Blocked $name.';
  }

  @override
  String get moderation_block_error =>
      'Could not block user. Please try again.';

  @override
  String get moderation_unblock => 'Unblock';

  @override
  String moderation_unblocked_toast(String name) {
    return 'Unblocked $name.';
  }

  @override
  String sos_location_stale_minutes(int minutes) {
    return 'Stale position, $minutes min ago';
  }

  @override
  String get sos_location_stale_unknown => 'Stale position (unknown time)';

  @override
  String get incoming_sos_coming_ble_sent => 'Confirmation sent via Bluetooth';

  @override
  String get liveCheckInExtendFailed =>
      'Couldn\'t notify watchers. Check signal and try again.';

  @override
  String get offlineMapBannerUsingPhone => 'Offline · using downloaded maps';

  @override
  String get offlineMapBannerNoSignal => 'Offline · position still available';

  @override
  String offlineMapDownloadedTrailsHeader(int count) {
    return 'Downloaded trails ($count)';
  }

  @override
  String massifDownloadBannerDownloading(String massif, int percent) {
    return 'Downloading $massif · $percent%';
  }

  @override
  String get massifDownloadBannerBackgroundHint =>
      'Continues in the background if you leave this screen.';

  @override
  String massifDownloadBannerFailed(String massif) {
    return 'Download failed for $massif';
  }

  @override
  String get searchOfflineBanner =>
      'You\'re offline · showing downloaded trails only';

  @override
  String searchOfflineEmptyBody(String query) {
    return 'You\'re offline. No downloaded trails match \"$query\".';
  }

  @override
  String get searchOfflineCategoryUnavailable =>
      'You\'re offline. Searching this category requires an internet connection.';

  @override
  String get reviews_load_more => 'Load more';

  @override
  String get trail_download_partial_coverage =>
      'Part of this trail isn\'t covered by any offered region.';

  @override
  String trail_download_starting(String name) {
    return 'Downloading $name…';
  }

  @override
  String get trail_download_aggregate_title => 'Downloading offline content';

  @override
  String trail_download_aggregate_body(int percent, int count) {
    return 'Downloading… $percent% · $count items';
  }

  @override
  String get trail_download_saved => 'Trail saved for offline use';

  @override
  String get trail_download_error => 'Error saving trail';

  @override
  String get review_publish => 'Publish review';

  @override
  String get emergency_local_info =>
      'Saved on this device (and in your account when signed in) so you can view and show them to rescuers.';

  @override
  String get tab_map => 'Map';

  @override
  String get me_saved_row => 'Saved';

  @override
  String get me_saved_sub => 'Favorite trails and lists';

  @override
  String get me_create_row => 'Create';

  @override
  String get me_create_sub => 'Draw route, import GPX or group';

  @override
  String get map_action_record => 'Record';

  @override
  String get layers_tab_map => 'Map';

  @override
  String get layers_tab_details => 'Details';

  @override
  String get layers_tab_extra => 'Extra';

  @override
  String selected_trail_pager(int current, int total) {
    return '$current of $total';
  }

  @override
  String get map_trails_in_area => 'Trails in area';

  @override
  String get map_search_hint => 'Search trails, massifs...';

  @override
  String get map_tooltip_layers => 'Map layers';

  @override
  String get map_tooltip_3d => '3D map';

  @override
  String get map_tooltip_my_location => 'My location';

  @override
  String get map_tooltip_record => 'Record hike';

  @override
  String get map_tooltip_profile => 'My profile';

  @override
  String get selected_trail_prev => 'Previous trail';

  @override
  String get selected_trail_next => 'Next trail';

  @override
  String get trail_weather_light_title => 'Weather & light';

  @override
  String get trail_sticky_offline_maps => 'Offline maps';

  @override
  String get trail_tag_train => 'By train';

  @override
  String get trail_tag_loop => 'Loop';

  @override
  String get trail_tag_water => 'Water on route';

  @override
  String get trail_tag_views => 'Views';

  @override
  String get trail_tag_cabin => 'Cabin';

  @override
  String get trail_tag_dogs_ok => 'Dogs OK';

  @override
  String get trail_tag_family => 'Family';

  @override
  String get reviews_hikers_say_title => 'What hikers say';

  @override
  String review_view_author_hike(String name) {
    return 'View $name\'s hike';
  }

  @override
  String get review_verified_hike_title => 'GPS-verified hike';

  @override
  String review_verified_hike_coverage(int percent) {
    return 'Trail coverage: $percent%';
  }

  @override
  String get before_you_go_title => 'Before you go';

  @override
  String get before_you_go_offline_ready => 'Offline map saved';

  @override
  String get before_you_go_offline_missing => 'Offline map not downloaded';

  @override
  String get before_you_go_download_now => 'Download';

  @override
  String before_you_go_battery_ok(int percent) {
    return 'Battery $percent% — ready';
  }

  @override
  String before_you_go_battery_low(int percent) {
    return 'Battery $percent% — bring a power bank';
  }

  @override
  String before_you_go_emergency_set(String name) {
    return 'Emergency contact: $name';
  }

  @override
  String get before_you_go_emergency_missing => 'No emergency contact set';

  @override
  String get before_you_go_set_contact => 'Set up';

  @override
  String before_you_go_sunset_ok(String finish, String sunset) {
    return 'Estimated finish $finish, before sunset ($sunset)';
  }

  @override
  String before_you_go_sunset_tight(String sunset) {
    return 'Finish close to sunset ($sunset) — pack a headlamp';
  }

  @override
  String before_you_go_sunset_late(String sunset) {
    return 'After sunset ($sunset) — start earlier or pack a headlamp';
  }

  @override
  String get before_you_go_water_reported =>
      'Water reported on route — still carry at least 1.5 L';

  @override
  String get before_you_go_water_unknown =>
      'No confirmed water source — carry enough water';

  @override
  String get before_you_go_share_plan_label =>
      'Send someone your trail and when you expect to finish';

  @override
  String get before_you_go_share_btn => 'Share';

  @override
  String get before_you_go_start_anyway => 'Start anyway';

  @override
  String before_you_go_share_message(
    String trail,
    String distance,
    String elevation,
    String finish,
  ) {
    return 'Heading out on $trail ($distance, ↑ $elevation). Expecting to finish around $finish.';
  }

  @override
  String before_you_go_share_message_no_eta(
    String trail,
    String distance,
    String elevation,
  ) {
    return 'Heading out on $trail ($distance, ↑ $elevation).';
  }

  @override
  String get path_change_title => 'Switch trail?';

  @override
  String path_change_body(
    String trail,
    String destination,
    String duration,
    String delta,
  ) {
    return 'You\'re on $trail. Reach $destination in $duration ($delta).';
  }

  @override
  String path_change_delta_plus(int minutes) {
    return '+$minutes min';
  }

  @override
  String path_change_delta_minus(int minutes) {
    return '-$minutes min';
  }

  @override
  String get path_change_delta_same => 'same time';

  @override
  String get nav_alt_preview_switch => 'Switch';

  @override
  String get nav_alt_preview_close => 'Close';

  @override
  String get nav_ready_title => 'Ready to go';

  @override
  String get nav_ready_start => 'Start';

  @override
  String get nav_ready_gps_waiting => 'Waiting for GPS fix…';

  @override
  String nav_ready_gps_ok(int meters) {
    return 'GPS ready (±$meters m)';
  }

  @override
  String nav_ready_battery(int percent) {
    return 'Battery $percent%';
  }

  @override
  String get nav_menu_title => 'Hike menu';

  @override
  String get nav_menu_activity => 'Activity';

  @override
  String get nav_menu_conditions => 'Conditions';

  @override
  String get nav_menu_live_location => 'Live location';

  @override
  String get nav_menu_alerts => 'Alerts';

  @override
  String get nav_menu_switch_trail => 'Switch trail';

  @override
  String get nav_menu_add_point => 'Add point';

  @override
  String get nav_menu_gps_details => 'GPS details';

  @override
  String nav_pause_title(String duration) {
    return 'Paused · $duration';
  }

  @override
  String get nav_pause_subtitle => 'Moving time is paused';

  @override
  String get nav_pause_resume => 'Resume';

  @override
  String get nav_pause_finish => 'Finish';

  @override
  String get nav_sunset_alert_30_title => 'Darkness approaching';

  @override
  String nav_sunset_alert_30_body(String sunset) {
    return 'Sunset is at $sunset. Ready your headlamp or pick up the pace.';
  }

  @override
  String get nav_sunset_alert_after_title => 'Finish after sunset';

  @override
  String nav_sunset_alert_after_body(String sunset) {
    return 'Sunset is at $sunset. Turn on your headlamp and watch the trail markers.';
  }

  @override
  String nav_sunset_pill_ridge(String sunset) {
    return 'Ridge sunset $sunset · pack headlamp';
  }

  @override
  String get nav_sunset_snooze => 'Snooze 30 min';

  @override
  String get nav_sunset_dismiss => 'Got it';

  @override
  String get nav_summit_title => 'You reached the summit!';

  @override
  String nav_summit_subtitle(String name, String altitude) {
    return '$name · $altitude';
  }

  @override
  String get nav_summit_take_photo => 'Take a photo';

  @override
  String nav_offtrail_hero(int meters, String direction) {
    return 'You\'re $meters m off · Trail is to your $direction';
  }

  @override
  String get nav_offtrail_take_back => 'Take me back';

  @override
  String get nav_offtrail_know_way => 'I know, keep going';

  @override
  String get nav_recording_speed => 'Speed';

  @override
  String nav_recording_title(String duration) {
    return 'Recording · $duration';
  }

  @override
  String get tour_done_max_altitude => 'Max altitude';

  @override
  String get sos_countdown_title => 'Sending SOS alert';

  @override
  String sos_countdown_seconds(int seconds) {
    return 'Sending in $seconds s';
  }

  @override
  String get sos_countdown_cancel => 'Cancel';

  @override
  String get sos_countdown_send_now => 'Send now';

  @override
  String get sos_steps_header => 'What\'s happening now';

  @override
  String get sos_step_server_sent =>
      'Alert sent to your group and active hikers nearby';

  @override
  String get sos_step_server_waiting =>
      'No signal — will send automatically when back online';

  @override
  String sos_step_ble_active(int count) {
    return 'Nearby hikers alerted over Bluetooth ($count detected)';
  }

  @override
  String get sos_step_ble_active_zero =>
      'Broadcasting over Bluetooth to nearby hiiko phones';

  @override
  String get sos_step_ble_salvamont_note =>
      'Reaches Salvamont only if a nearby phone has signal.';

  @override
  String sos_step_sms_cta(String name) {
    return 'Send SMS to $name';
  }

  @override
  String get sos_step_sms_cta_generic => 'Send SMS to emergency contact';

  @override
  String sos_step_sms_body_coords(String coords, String trail) {
    return 'Mountain SOS! My location: $coords ($trail). I need help.';
  }

  @override
  String get sos_step_sms_body_no_coords =>
      'Mountain SOS! No location available. I need help.';

  @override
  String get sos_no_location => 'No location';

  @override
  String sos_location_age_seconds(int seconds) {
    return '$seconds s ago';
  }

  @override
  String sos_location_age_minutes(int minutes) {
    return '$minutes min ago';
  }

  @override
  String sos_location_age_hours(int hours) {
    return '$hours h ago';
  }

  @override
  String get sos_medical_notes_prefix => 'Medical notes';

  @override
  String get sos_help_coming_title => 'Help is on the way';

  @override
  String sos_responder_eta_approx(int minutes) {
    return '~$minutes min';
  }

  @override
  String get sos_incoming_popup_title => 'Nearby SOS alert';

  @override
  String get sos_incoming_popup_view_map => 'View on map';

  @override
  String get sos_incoming_popup_can_help => 'I can help';

  @override
  String get sos_incoming_popup_cannot_help => 'Can\'t help right now';

  @override
  String group_member_eta_to_me(int minutes) {
    return 'reaches you in ~$minutes min';
  }

  @override
  String get group_live_share_title => 'Live location';

  @override
  String get group_live_share_item_where =>
      'Where you are on the map in real time';

  @override
  String get group_live_share_item_eta => 'Estimated time when you finish';

  @override
  String get group_live_share_item_stop =>
      'The link stops when you end the hike or revoke it';

  @override
  String get low_battery_title => 'Low battery';

  @override
  String get low_battery_subtitle => 'Suggestions to make your battery last:';

  @override
  String get low_battery_tip_brightness_title => 'Lower screen brightness';

  @override
  String get low_battery_tip_brightness_body =>
      'The display uses the most power on the trail. Lower brightness in phone settings.';

  @override
  String get low_battery_tip_map_title => 'Check offline maps';

  @override
  String get low_battery_tip_map_body =>
      'With saved maps you can turn off mobile data or use airplane mode.';

  @override
  String get low_battery_tip_share_title => 'Share your location now';

  @override
  String get low_battery_tip_share_body =>
      'Let someone know where you are while you still have signal and battery.';

  @override
  String get low_battery_action_offline_maps => 'Offline maps';

  @override
  String get low_battery_action_share_now => 'Share location';

  @override
  String get report_advice_bear =>
      'Don\'t run. Back away slowly facing it and speak calmly.';

  @override
  String get report_advice_dogs =>
      'Give the sheepfold a wide berth, don\'t run.';

  @override
  String get report_advice_ice_mud => 'Wear traction spikes, move slowly.';

  @override
  String get report_advice_fallen_tree =>
      'Watch your footing and check the terrain ahead.';

  @override
  String get report_advice_snow => 'Snow on trail, check your winter gear.';

  @override
  String get report_bear_guide_link => 'What to do if you see a bear';

  @override
  String get report_bear_guide_title => 'If you encounter a bear';

  @override
  String get report_bear_guide_source => 'Salvamont / Romsilva guidance';

  @override
  String get report_bear_guide_b1 =>
      'Don\'t run and don\'t turn your back — back away slowly while facing it.';

  @override
  String get report_bear_guide_b2 =>
      'Speak calmly, avoid sudden movements and direct eye contact.';

  @override
  String get report_bear_guide_b3 =>
      'Don\'t throw stones, never approach, and don\'t stop to take photos.';

  @override
  String get report_bear_guide_b4 =>
      'If you carry food, leave it behind and move away slowly.';

  @override
  String get report_bear_guide_b5 =>
      'If you carry bear spray, keep it ready; call 112 once safe.';

  @override
  String get report_vote_thanks =>
      'Thanks, your update helps the trail community.';

  @override
  String get report_ttl_permanent => 'Stays';

  @override
  String get report_offline_queue_hint =>
      'Sends even without signal, once you\'re back online.';

  @override
  String get now_on_trail_title => 'On trail now';

  @override
  String get now_on_trail_anonymous_note =>
      'Anonymous count — we never show who is on trail.';

  @override
  String get now_on_trail_busy_hours_title => 'Usually busy';

  @override
  String get now_on_trail_busy_hours_caption =>
      '14-day average · low-traffic hours are hidden.';

  @override
  String get now_on_trail_active_reports => 'Active alerts';

  @override
  String get now_on_trail_permanent_points => 'Trail landmarks';

  @override
  String get now_on_trail_no_reports => 'No active alerts right now.';

  @override
  String now_on_trail_expires_in(String time) {
    return 'expires in $time';
  }

  @override
  String now_on_trail_votes_summary(int confirm, int dismiss) {
    return '$confirm confirmed · $dismiss gone';
  }

  @override
  String selected_trail_alerts_count(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count alerts',
      one: '1 alert',
    );
    return '$_temp0';
  }

  @override
  String get nav_ridge_wind_title => 'Strong ridge wind';

  @override
  String nav_ridge_wind_body(int kmh, int minutes) {
    return 'Gusts of $kmh km/h on the ridge in ~$minutes min.';
  }

  @override
  String get nav_ridge_wind_bypass => 'Bypass ridge';

  @override
  String get nav_ridge_wind_ack => 'Got it';

  @override
  String get nav_freezing_chip => 'Freezing on trail · bring spikes';

  @override
  String get community_reel_see_trail => 'See trail';

  @override
  String get community_reel_start_trail => 'Start this trail';

  @override
  String get community_reel_open_trail_page => 'Open trail page';

  @override
  String get community_reel_comments => 'Comments';

  @override
  String get community_reel_share => 'Share';

  @override
  String get community_reel_more => 'More options';

  @override
  String get community_reel_like_tooltip => 'Like';

  @override
  String get community_reel_no_route =>
      'No recorded route for this post — you can view the trail page.';

  @override
  String get community_reel_view_list_tooltip => 'List view';

  @override
  String get community_reel_view_reels_tooltip => 'Reels view';

  @override
  String get community_reel_empty => 'No hike photos here yet.';

  @override
  String get tour_publish_show_start_label => 'Show start & finish';

  @override
  String get tour_publish_show_start_hint =>
      'When off, the first and last 200 m are hidden from the public route.';

  @override
  String get profile_tab_hikes => 'Hikes';

  @override
  String get profile_tab_photos => 'Photos';

  @override
  String get profile_tab_reviews => 'Reviews';

  @override
  String get profile_photos_empty => 'No public photos yet.';

  @override
  String get profile_reviews_empty => 'No reviews yet.';

  @override
  String get notifications_group_today => 'Today';

  @override
  String get notifications_group_week => 'This week';

  @override
  String get notifications_group_earlier => 'Earlier';

  @override
  String get bluetooth_power_title => 'Turn on Bluetooth?';

  @override
  String get bluetooth_power_reason =>
      'With Bluetooth on, you can send and receive SOS even with no signal, and your group sees you on the map.';

  @override
  String get bluetooth_power_turn_on => 'Turn on';

  @override
  String get bluetooth_power_ios_hint =>
      'On iPhone you turn it on in Settings or Control Center.';

  @override
  String get bluetooth_power_never => 'Don\'t ask again';

  @override
  String onboarding_step_progress(int current, int total) {
    return 'Step $current of $total';
  }

  @override
  String get onboarding_skip => 'Later';

  @override
  String get onboarding_continue => 'Continue';

  @override
  String get onboarding_start_exploring => 'Open the map';

  @override
  String get onboarding_email_code_title => 'Confirm your email';

  @override
  String get onboarding_email_code_body =>
      'Enter your email or continue with standard sign-in.';

  @override
  String get onboarding_pace_title => 'How fast do you usually climb?';

  @override
  String get onboarding_pace_subtitle =>
      'We use your pace to estimate remaining trail time accurately.';

  @override
  String get onboarding_pace_relaxed => 'Relaxed';

  @override
  String get onboarding_pace_relaxed_desc => 'Frequent breaks, easy pace';

  @override
  String get onboarding_pace_moderate => 'Moderate';

  @override
  String get onboarding_pace_moderate_desc => 'Standard hiking pace';

  @override
  String get onboarding_pace_fast => 'Fast';

  @override
  String get onboarding_pace_fast_desc => 'Steady climbs, short stops';

  @override
  String get onboarding_permissions_title => 'Permissions for trail & SOS';

  @override
  String get onboarding_permissions_location_reason =>
      'Location shows where you are on the map and warns if you leave the trail.';

  @override
  String get onboarding_permissions_notif_reason =>
      'Notifications alert you about sunset, hazards ahead, and SOS alerts.';

  @override
  String get onboarding_permissions_bt_reason =>
      'Bluetooth sends and receives SOS with no signal and shows your group on the map.';

  @override
  String get onboarding_permissions_allow => 'Grant permissions';

  @override
  String get onboarding_emergency_subtitle =>
      'Stored locally on your phone. Call or send an SMS fast from the SOS screen.';

  @override
  String get onboarding_emergency_setup => 'Set up contact';

  @override
  String get onboarding_offline_subtitle =>
      'Signal often drops in the mountains. Here is the nearest massif:';

  @override
  String get onboarding_offline_open_manager => 'Open offline maps';

  @override
  String get me_offline_maps_row => 'Offline maps';

  @override
  String get me_offline_maps_sub => 'Downloaded massifs and storage';

  @override
  String get me_my_tours_row => 'My tours';

  @override
  String get me_my_tours_sub => 'Recorded tracks and saved tours';

  @override
  String get me_settings_row => 'Settings';

  @override
  String get me_settings_sub => 'Account, notifications, appearance & data';

  @override
  String offline_storage_summary(String used) {
    return 'Storage used: $used';
  }

  @override
  String get offline_storage_empty => 'No offline maps downloaded yet';

  @override
  String offline_last_updated(String date) {
    return 'Updated: $date';
  }

  @override
  String get sun_scrubber_title => 'Sun on the map';

  @override
  String get sun_scrubber_tilted_note =>
      'Tilted relief (60°) with hillshade following sun direction.';

  @override
  String sun_scrubber_sunrise(String time) {
    return 'Sunrise $time';
  }

  @override
  String sun_scrubber_sunset(String time) {
    return 'Sunset $time';
  }

  @override
  String sun_scrubber_azimuth(int deg) {
    return 'Azimuth $deg°';
  }

  @override
  String sun_scrubber_altitude(int deg) {
    return 'Altitude $deg°';
  }

  @override
  String get sun_scrubber_now => 'Now';

  @override
  String get compass_sheet_title => 'Compass';

  @override
  String compass_heading_label(int deg, String cardinal) {
    return '$deg° $cardinal';
  }

  @override
  String compass_bearing_to_peak(String name, int deg, String cardinal) {
    return 'Bearing to $name: $deg° $cardinal';
  }

  @override
  String compass_turn_left(int deg) {
    return 'Turn $deg° left';
  }

  @override
  String compass_turn_right(int deg) {
    return 'Turn $deg° right';
  }

  @override
  String get compass_aligned => 'Aligned with peak';

  @override
  String get compass_no_sensor => 'Compass sensor unavailable on this device.';

  @override
  String massif_trails_count(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count trails',
      one: '1 trail',
    );
    return '$_temp0';
  }

  @override
  String get massif_offline_ready => 'Massif map downloaded';

  @override
  String get massif_offline_download => 'Download offline map';

  @override
  String get massif_no_signal_downloaded =>
      'No signal · downloaded map works normally';

  @override
  String get massif_no_signal_missing =>
      'No signal · download this massif when back online';

  @override
  String cabin_sheet_elevation(int ele) {
    return 'Elevation $ele m';
  }

  @override
  String cabin_sheet_distance(String dist) {
    return '$dist away';
  }

  @override
  String get cabin_sheet_phone => 'Call cabin';

  @override
  String get cabin_sheet_navigate => 'Navigate here';

  @override
  String get cabin_sheet_copy_coords => 'Copy coordinates';

  @override
  String get journal_today_title => 'Today\'s stats';

  @override
  String get journal_today_empty => 'No hike recorded today.';

  @override
  String get crowd_conditions_title => 'What hikers report';

  @override
  String crowd_conditions_subtitle(int count) {
    return 'Last 7 days · $count reports';
  }

  @override
  String get condition_label_dry => 'Dry';

  @override
  String get condition_label_wind => 'Wind';

  @override
  String get condition_label_fog => 'Fog';

  @override
  String get segment_sheet_title => 'Trail segment';

  @override
  String segment_sheet_range(String startKm, String endKm) {
    return 'km $startKm – $endKm';
  }

  @override
  String segment_sheet_grade(String pct) {
    return 'Avg grade $pct%';
  }

  @override
  String get activity_picker_title => 'What are you doing today?';

  @override
  String get activity_picker_subtitle =>
      'Pick your activity so stats and track summary match your day.';

  @override
  String get activity_type_hike => 'Hike';

  @override
  String get activity_type_ski_touring => 'Ski touring';

  @override
  String get activity_type_resort_ski => 'Resort ski';

  @override
  String get activity_type_snowshoe => 'Snowshoe';

  @override
  String get activity_type_hike_desc => 'On foot, classic hiking stats';

  @override
  String get activity_type_ski_touring_desc =>
      'Skinning + descents, slopes over 30° highlighted';

  @override
  String get activity_type_resort_ski_desc =>
      'Alpine skiing or snowboarding on piste';

  @override
  String get activity_type_snowshoe_desc => 'Winter hiking on snowshoes';

  @override
  String get googlePlacePhotosTitle => 'Community photos';

  @override
  String get googlePlacePhotosViewOnMaps => 'View on Google Maps';

  @override
  String get googlePlacePhotosOpenInMaps => 'Open in Google Maps';

  @override
  String get googlePlacePhotosCloseTooltip => 'Close photo';

  @override
  String get googlePlacePhotosSemantics => 'Google Maps photo';

  @override
  String photo_credit_illustrative(String massif) {
    return 'Illustrative photo · $massif Mountains';
  }

  @override
  String get photo_credit_illustrative_generic => 'Illustrative photo';

  @override
  String photo_credit_on_unsplash(String author) {
    return 'Photo: $author on Unsplash';
  }

  @override
  String photo_credit_on_pexels(String author) {
    return 'Photo: $author on Pexels';
  }

  @override
  String get photo_credit_details_title => 'Photo details';

  @override
  String get photo_credit_author_label => 'Author';

  @override
  String get photo_credit_license_label => 'License';

  @override
  String get photo_credit_source_label => 'Source';

  @override
  String get photo_credit_open_source => 'Open source';

  @override
  String get start_photo_section_title => 'Trailhead';

  @override
  String start_photo_hiker_credit(String author, String date) {
    return 'Photo by $author · $date';
  }

  @override
  String start_photo_hiker_credit_anon(String date) {
    return 'Photo by a hiker · $date';
  }

  @override
  String start_photo_mapillary_credit(String creator, String date) {
    return 'Mapillary photo · $creator · $date';
  }

  @override
  String start_photo_mapillary_credit_short(String date) {
    return 'Mapillary photo · $date';
  }

  @override
  String get start_photo_open_mapillary => 'Open on Mapillary';

  @override
  String get start_photo_report_action => 'Report photo';

  @override
  String get start_photo_report_confirm =>
      'Does this photo not show the trailhead?';

  @override
  String get start_photo_report_sent => 'Thank you. Report submitted.';

  @override
  String get start_photo_report_already => 'You already reported this photo.';

  @override
  String get unmarked_trail_notice =>
      'Unmarked footpath. Make sure you download the map before leaving.';

  @override
  String get start_photo_prompt_title => 'Take a photo at the trailhead?';

  @override
  String get start_photo_prompt_body =>
      'Help hikers after you spot the trailhead easily. GPS metadata is stripped automatically.';

  @override
  String get start_photo_prompt_take => 'Take photo';

  @override
  String get start_photo_prompt_skip => 'Not now';

  @override
  String get start_photo_prompt_retake => 'Retake';

  @override
  String get start_photo_prompt_send_start => 'Send and start';

  @override
  String get start_photo_queued_offline =>
      'Thank you. The photo will upload once you have signal.';

  @override
  String get start_photo_uploaded_thanks =>
      'Thanks for adding the trailhead photo.';

  @override
  String get start_photo_exif_note =>
      'EXIF and GPS metadata are stripped automatically before upload.';

  @override
  String get layers_field_photos => 'Field photos';

  @override
  String get layers_field_photos_subtitle =>
      'Hiker photos and Mapillary coverage (close zoom)';

  @override
  String get layers_legend_stripe => 'Stripe (ridge)';

  @override
  String get layers_legend_triangle => 'Triangle (peak)';

  @override
  String get layers_legend_cross => 'Cross (connector)';

  @override
  String get layers_legend_dot => 'Dot (loop)';

  @override
  String get layers_legend_contours => 'Contour lines';

  @override
  String get layers_legend_water => 'Water source';

  @override
  String get map_choose_trail => 'Choose trail';

  @override
  String get error_generic_friendly =>
      'Couldn\'t load data right now. Try again.';

  @override
  String get error_network_friendly =>
      'Can\'t reach the server. Check your connection and try again.';

  @override
  String get error_offline_maps_load_failed =>
      'Couldn\'t load offline maps. Try again.';

  @override
  String get error_offline_maps_auth_required =>
      'Sign in to browse and download offline maps.';

  @override
  String get error_retry => 'Try again';

  @override
  String get map_sheet_list_action => 'List';

  @override
  String map_trails_in_area_count(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count trails in area',
      one: '1 trail in area',
    );
    return '$_temp0';
  }

  @override
  String get search_recent_heading => 'Recent';

  @override
  String get search_clear_short => 'Clear';

  @override
  String get filters_title => 'Filters';

  @override
  String get filters_any => 'Any';

  @override
  String filters_under_hours(int hours) {
    return 'Under $hours h';
  }

  @override
  String filters_up_to_distance(String distance) {
    return 'Up to $distance';
  }

  @override
  String filters_up_to_climb(String elevation) {
    return 'Up to $elevation climb';
  }

  @override
  String get filters_type_title => 'Route type';

  @override
  String get filters_type_all => 'All';

  @override
  String get filters_starts_near_station => 'Starts near a train station';

  @override
  String get list_sort_recommended => 'Recommended';

  @override
  String get layers_base_terrain => 'Terrain';

  @override
  String get layers_section_on_map => 'On the map';

  @override
  String get layers_other_maps => 'Other maps';

  @override
  String get layers_waymarks_short => 'Waymarks';

  @override
  String get layers_waymarks_subtitle => 'Signs on rocks and trees';

  @override
  String get layers_salvamont_subtitle => 'Mountain rescue bases and refuges';

  @override
  String get search_cabins_heading => 'Mountain huts';

  @override
  String get search_stations_heading => 'Train stations';

  @override
  String get search_massif_type => 'Massif';

  @override
  String trail_hero_photo_counter(int current, int total) {
    String _temp0 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: '$current / $total photos',
      one: '$current / $total photo',
    );
    return '$_temp0';
  }

  @override
  String get trail_elevation_profile_title => 'Elevation profile';

  @override
  String get trail_about_title => 'About the trail';

  @override
  String get trail_technical_details_title => 'Technical details';

  @override
  String trail_fact_train(String station, String distance) {
    return '$station station is $distance from start';
  }

  @override
  String trail_fact_train_near(String station) {
    return '$station station is near the start';
  }

  @override
  String trail_fact_marking(String marking) {
    return 'Marking: $marking';
  }

  @override
  String get trail_fact_water_reported => 'Water reported on trail';

  @override
  String trail_fact_water_named(String name) {
    return 'Water on trail: $name';
  }

  @override
  String get trail_reviews_be_first => 'Be the first to write a review';

  @override
  String trail_reviews_summary_from(int count) {
    return 'Summary from $count reviews';
  }

  @override
  String get trail_weather_short_title => 'Weather';

  @override
  String get trail_weather_hourly_link => 'Hourly';

  @override
  String get trail_weather_today => 'Today';

  @override
  String get trail_crowd_now_quiet => 'Now: quiet';

  @override
  String get trail_crowd_now_busy => 'Now: busy';

  @override
  String get trail_menu_group => 'Hike with a group';

  @override
  String get trail_stat_distance_label => 'Distance';

  @override
  String get trail_stat_climb_label => 'Climb';

  @override
  String get trail_stat_time_label => 'Time';

  @override
  String get nav_ready_gps_good => 'Good GPS';

  @override
  String get nav_ready_gps_weak => 'Weak GPS';

  @override
  String get nav_ready_stat_time => 'time';

  @override
  String get nav_ready_stat_distance => 'distance';

  @override
  String nav_ready_battery_hours(int percent, int hours) {
    return 'Battery $percent% · ~$hours h left';
  }

  @override
  String get nav_ready_permissions_hint =>
      'Notifications and «Always» location keep guidance active while your screen is locked.';

  @override
  String get nav_ready_permissions_allow => 'Enable';

  @override
  String get nav_remaining_short => 'left';

  @override
  String get nav_to_summit => 'to top';

  @override
  String get nav_altitude => 'altitude';

  @override
  String nav_sunset_note_ok(String sunset, String arrival) {
    return 'Sunset at $sunset. Reach top at $arrival, enough daylight to descend.';
  }

  @override
  String nav_sunset_note_tight(String sunset, String arrival) {
    return 'Sunset at $sunset. Reach top at $arrival, hurry up.';
  }

  @override
  String get nav_sunset_note_after_now =>
      'The sun has set. You need a headlamp.';

  @override
  String nav_sunset_note_after_eta(String sunset, String arrival) {
    return 'Sunset at $sunset. You arrive after sunset ($arrival), consider turning back.';
  }

  @override
  String get nav_status_gps_lost => 'GPS lost';

  @override
  String nav_status_calibrating(int count, int total) {
    return 'Calibrating GPS ($count/$total)';
  }

  @override
  String nav_status_sunset(String sunset) {
    return 'Sunset $sunset';
  }

  @override
  String get nav_status_sos => 'SOS active';

  @override
  String get nav_btn_pause => 'Pause';

  @override
  String get nav_btn_finish => 'Finish';

  @override
  String get nav_pause_live_location_note =>
      'Moving time is paused. Live location stays active.';

  @override
  String nav_sunset_in(String duration) {
    return 'Sunset in $duration.';
  }

  @override
  String get nav_sunset_passed => 'The sun has set.';

  @override
  String get nav_sunset_still_dark => 'It\'s still dark.';

  @override
  String nav_sunset_descent_need(String duration) {
    return 'You need $duration to get down.';
  }

  @override
  String get nav_sunset_advice_generic =>
      'Turn back now or take the shortest descent.';

  @override
  String nav_sunset_advice_via(String route) {
    return 'Turn back now or take the shortest descent, via $route.';
  }

  @override
  String get nav_sunset_show_descent => 'Show descent';

  @override
  String get nav_sunset_have_headlamp => 'I have a headlamp, continue';

  @override
  String get nav_recording_speed_now => 'speed now';

  @override
  String nav_menu_to_dest(String dest, String eta) {
    return 'To $dest · $eta';
  }

  @override
  String nav_menu_now_alt(String alt) {
    return 'now $alt';
  }

  @override
  String get nav_menu_group => 'Group';

  @override
  String nav_menu_group_count(int count) {
    return '$count on map';
  }

  @override
  String get nav_menu_live_on => 'On';

  @override
  String get nav_menu_live_off => 'Off';

  @override
  String get nav_menu_alerts_summary => 'Off-trail · Sunset';

  @override
  String get nav_menu_layers_3d => 'Layers & 3D';

  @override
  String get nav_menu_layers_3d_on => '3D on';

  @override
  String get nav_menu_add_point_label => 'Add a point';

  @override
  String get nav_exit_confirm_primary => 'Yes, I\'m done';

  @override
  String get nav_exit_give_up => 'Discard hike';

  @override
  String get nav_exit_give_up_title => 'Discard hike?';

  @override
  String get nav_exit_give_up_body =>
      'Recorded track data so far will be deleted and cannot be recovered.';

  @override
  String get nav_exit_give_up_confirm => 'Yes, discard';

  @override
  String get nav_exit_back => 'Back';

  @override
  String get nav_exit_activity_type => 'Activity type';

  @override
  String get nav_exit_continue_short => 'Continue';

  @override
  String get me_guest_title => 'Guest';

  @override
  String me_stats_summary(int hikes, String distance, int peaks) {
    String _temp0 = intl.Intl.pluralLogic(
      hikes,
      locale: localeName,
      other: '$hikes hikes',
      one: '1 hike',
      zero: '0 hikes',
    );
    String _temp1 = intl.Intl.pluralLogic(
      peaks,
      locale: localeName,
      other: '$peaks peaks',
      one: '1 peak',
      zero: '0 peaks',
    );
    return '$_temp0 · $distance · $_temp1';
  }

  @override
  String get me_offline_pack_ready => 'Ready';

  @override
  String me_offline_pack_downloading(int percent) {
    return 'Downloading · $percent%';
  }

  @override
  String get me_offline_add_massif => 'Add a massif';

  @override
  String me_saved_count(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count trails',
      one: '1 trail',
      zero: '0 trails',
    );
    return '$_temp0';
  }

  @override
  String me_my_tours_latest(String name) {
    return 'Latest: $name';
  }

  @override
  String get me_my_tours_empty => 'No hikes yet';

  @override
  String get me_group_row => 'My group';

  @override
  String get me_group_empty => 'Start or join a group';

  @override
  String me_group_active(String names, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count on map',
      one: '1 on map',
    );
    return '$names · $_temp0';
  }

  @override
  String me_group_solo(String code) {
    return 'Active group · $code';
  }

  @override
  String get me_emergency_add => 'Add a contact';

  @override
  String get community_reel_empty_nearby_title => 'No one nearby yet';

  @override
  String get community_reel_see_whole_country => 'See whole country';

  @override
  String get community_reel_send_label => 'Send';

  @override
  String community_post_comments_count(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count comments',
      one: '1 comment',
      zero: '0 comments',
    );
    return '$_temp0';
  }

  @override
  String get community_comment_reply => 'Reply';

  @override
  String community_comment_reply_hint(String name) {
    return 'Reply to $name…';
  }

  @override
  String get community_comment_input_hint => 'Write a comment…';

  @override
  String get community_comment_send_tooltip => 'Send comment';

  @override
  String get community_comment_like_tooltip => 'Like comment';

  @override
  String get splash_tagline => 'Trails and safety in the Carpathians';

  @override
  String get login_title => 'Sign in';

  @override
  String get login_subtitle => 'Your hikes and lists are waiting.';

  @override
  String get login_cta => 'Sign in';

  @override
  String get login_no_account => 'Don\'t have an account?';

  @override
  String get login_create_one => 'Create one';

  @override
  String get onboarding_consent_title => 'Before you begin';

  @override
  String get onboarding_consent_terms => 'Terms and conditions';

  @override
  String get onboarding_consent_privacy => 'Privacy policy';

  @override
  String get onboarding_consent_read_all => 'Read all';

  @override
  String get onboarding_consent_accept => 'Accept and continue';

  @override
  String get onboarding_consent_decline => 'Decline';

  @override
  String get onboarding_consent_guest_note =>
      'You can use the map and SOS without an account.';

  @override
  String get onboarding_welcome_title => 'The mountains, closer and safer.';

  @override
  String get onboarding_welcome_bullet_1 => 'Maps that work offline';

  @override
  String get onboarding_welcome_bullet_2 => 'SOS that works without network';

  @override
  String get onboarding_welcome_bullet_3 => 'Trails you can reach by train';

  @override
  String get onboarding_welcome_start => 'Get started';

  @override
  String get onboarding_welcome_have_account => 'I already have an account';

  @override
  String get onboarding_account_title => 'Save your hikes and group';

  @override
  String get onboarding_account_subtitle =>
      'Access them on any phone and see who is with you on the mountain.';

  @override
  String get onboarding_account_email => 'Continue with email';

  @override
  String get onboarding_account_later => 'Later';

  @override
  String get onboarding_pace_train_toggle => 'I mostly travel by train';

  @override
  String get onboarding_location_title =>
      'So we can find you on the map and in case of SOS';

  @override
  String get onboarding_location_allow => 'Allow location';

  @override
  String get onboarding_location_later => 'Not now';

  @override
  String get onboarding_notifications_title => 'Notifications';

  @override
  String get onboarding_notifications_subtitle =>
      'We send weather alerts, trail warnings, and group messages.';

  @override
  String get onboarding_notifications_allow => 'Allow';

  @override
  String get onboarding_notifications_later => 'Later';

  @override
  String get onboarding_emergency_title =>
      'Who should we notify if you need help?';

  @override
  String get onboarding_emergency_pick => 'Choose from contacts';

  @override
  String get onboarding_offline_title =>
      'Download the map of the mountain you\'re visiting';

  @override
  String get onboarding_offline_wifi_note =>
      'On Wi-Fi, it takes about a minute.';

  @override
  String get onboarding_done_title => 'You\'re all set';

  @override
  String get onboarding_done_subtitle =>
      'You can change everything anytime in Me.';

  @override
  String get onboarding_done_cta => 'Go to map';

  @override
  String get settings_replay_onboarding => 'Replay introduction';

  @override
  String get reviews_all_title => 'All reviews';

  @override
  String get reviews_sort_newest => 'Newest';

  @override
  String get reviews_sort_helpful => 'Most helpful';

  @override
  String get review_composer_title => 'Review';

  @override
  String get review_composer_rating_q => 'How was the hike?';

  @override
  String get review_composer_rating_hint => 'Tap a star';

  @override
  String get review_composer_conditions_q => 'How was the trail?';

  @override
  String get review_composer_tip_hint =>
      'What would you tell friends? E.g. how long it took, where you rested, if there was water.';

  @override
  String get review_composer_publish => 'Publish';

  @override
  String get gallery_filter_recent => 'Recent';

  @override
  String get gallery_filter_views => 'Views';

  @override
  String get gallery_filter_winter => 'Winter';

  @override
  String get gallery_filter_trail => 'Trail';

  @override
  String gallery_photos_count(int count) {
    return 'Photos · $count';
  }

  @override
  String get getting_there_title => 'Getting there';

  @override
  String get getting_there_by_train => 'By train';

  @override
  String get getting_there_by_car => 'By car';

  @override
  String get getting_there_cfr_note =>
      'Times follow CFR schedule. Check before leaving.';

  @override
  String get getting_there_open_maps => 'Open in Maps';

  @override
  String get getting_there_see_all => 'See how to get there';

  @override
  String get offline_sheet_title => 'Download trail';

  @override
  String get offline_sheet_subtitle =>
      'The map works high up too, with no signal.';

  @override
  String offline_sheet_radius(int mb) {
    return 'Trail + 2 km around · $mb MB';
  }

  @override
  String offline_sheet_downloading(int pct) {
    return 'Downloading... $pct%';
  }

  @override
  String offline_sheet_mb_progress(int done, int total) {
    return '$done of $total MB';
  }

  @override
  String get offline_sheet_mobile_data => 'Works on mobile data too';

  @override
  String get offline_sheet_wifi_only => 'Wi-Fi only';

  @override
  String get offline_sheet_wifi_wait => 'Wait until on Wi-Fi';

  @override
  String get offline_sheet_stop => 'Stop';

  @override
  String get offline_sheet_continue_bg => 'Continue in background';

  @override
  String before_go_progress(int done, int total) {
    return '$done of $total';
  }

  @override
  String get before_go_auto_pill => 'auto';

  @override
  String get before_go_water => 'Water 2 litres';

  @override
  String get before_go_flashlight => 'Flashlight';

  @override
  String get before_go_battery => 'Battery over 70%';

  @override
  String get before_go_map_downloaded => 'Map downloaded';

  @override
  String get before_go_wind_jacket => 'Wind jacket';

  @override
  String get before_go_share_route => 'Share route with someone';

  @override
  String get before_go_note => 'You can start even without all checks.';

  @override
  String get before_go_start_cta => 'Start trail';

  @override
  String get group_sheet_title => 'Hike with group';

  @override
  String get group_sheet_subtitle => 'See each other on the map';

  @override
  String get group_sheet_code_label => 'Group code';

  @override
  String get group_sheet_scan_hint => 'Friends scan or enter the code in hiiko';

  @override
  String get group_sheet_whatsapp => 'Send on WhatsApp';

  @override
  String get group_sheet_copy_link => 'Copy link';

  @override
  String group_sheet_members_count(int count) {
    return 'In group · $count';
  }

  @override
  String get group_sheet_start_cta => 'Let\'s go';

  @override
  String get my_tours_title => 'My tours';

  @override
  String get my_tours_period_week => 'Week';

  @override
  String get my_tours_period_month => 'Month';

  @override
  String get my_tours_period_year => 'Year';

  @override
  String get my_tours_stat_distance => 'distance';

  @override
  String get my_tours_stat_ascent => 'ascent';

  @override
  String get my_tours_stat_time => 'on trail';

  @override
  String get my_tours_km_per_month => 'Kilometers per month';

  @override
  String my_tours_count_in_year(int count, int year) {
    return '$count tours in $year';
  }

  @override
  String get my_tours_peaks_title => 'My peaks';

  @override
  String get my_tours_see_list => 'See list';

  @override
  String get my_tours_peaks_empty => 'No peaks recorded yet.';

  @override
  String get my_tours_empty => 'Recorded or imported tours appear here.';

  @override
  String get settings_section_on_mountain => 'On the mountain';

  @override
  String get settings_section_safety => 'Safety';

  @override
  String get settings_section_help => 'Help';

  @override
  String get offline_catalog_error_retry =>
      'Can\'t load the map list right now. Try again when you have signal.';

  @override
  String get emergency_contact_sms_intro =>
      'When you press SOS, we prepare an SMS with your location for them. You send it with one tap.';

  @override
  String get emergency_contact_primary_badge => 'primary';

  @override
  String get emergency_contact_add => 'Add a contact';

  @override
  String get emergency_contact_what_they_receive => 'What they receive';

  @override
  String get emergency_contact_sms_prepared =>
      'Prepared SMS · sent from your number';

  @override
  String get emergency_contact_return_time_toggle =>
      'Also send my planned return time';

  @override
  String get emergency_contact_return_time_sub =>
      'Taken from the tour you started.';

  @override
  String get alert_still_there => 'Still there';

  @override
  String get alert_gone => 'Gone';

  @override
  String alert_thanks_helped(int count) {
    return 'Thanks! You helped $count hikers behind you.';
  }

  @override
  String get alert_report_question => 'What did you see?';

  @override
  String get alert_report_subtitle => 'You help those coming behind you.';

  @override
  String get alert_report_detail_hint => 'Add a detail (optional)';

  @override
  String get alert_report_submit => 'Send';

  @override
  String get alert_report_offline_note =>
      'Sends even without signal, once you\'re back online.';

  @override
  String get alert_ttl_stays => 'Stays';

  @override
  String alert_on_trail_count(int count) {
    return '$count alerts on trail';
  }

  @override
  String alert_hikers_now(int count) {
    return '$count hikers on trail now';
  }

  @override
  String get alert_last_30_min => 'last 30 min';

  @override
  String get alert_now_on_trail_title => 'Now on trail';

  @override
  String get alert_hikers_half_hour => 'hikers\nin the last half hour';

  @override
  String get alert_now_pill => 'now';

  @override
  String get alert_when_busy => 'When it\'s busy';

  @override
  String get alert_today => 'today';

  @override
  String get alert_active_title => 'Active alerts';

  @override
  String get alert_useful_points => 'Useful points';

  @override
  String get alert_report_something => 'Report something';

  @override
  String alert_ridge_wind_body(int kmh, int hour, int minutes) {
    return 'Gusts of $kmh km/h after $hour:00. You are $minutes min from the ridge.';
  }

  @override
  String get alert_ridge_avoid => 'Avoid the ridge';

  @override
  String get alert_ridge_understood => 'Got it';

  @override
  String get alert_freezing_chip => 'Ice on trail · bring crampons';

  @override
  String get alert_preview_title => 'H01–H05 Alerts Preview';

  @override
  String get emergency_contact_title => 'Emergency contact';

  @override
  String get vf45_journal_title => 'Journal';

  @override
  String get vf45_journal_upcoming => 'Upcoming';

  @override
  String vf45_journal_season(int year) {
    return '$year Season';
  }

  @override
  String get vf45_journal_days => 'days';

  @override
  String get vf45_journal_on_mountain => 'on mountain';

  @override
  String get vf45_journal_walked => 'walked';

  @override
  String get vf45_journal_ascent => 'ascent';

  @override
  String get vf45_journal_peaks => 'peaks';

  @override
  String vf45_journal_in_days(int days) {
    return 'in $days days';
  }

  @override
  String vf45_journal_summary_line(String gain, int days) {
    return '↑ $gain climbed · $days days on mountain';
  }

  @override
  String get vf45_nearby_friends_title => 'Nearby friends';

  @override
  String vf45_nearby_friends_count(int count) {
    return '$count friends on the mountain, near you';
  }

  @override
  String get vf45_nearby_show_me => 'Show me to nearby friends';

  @override
  String get vf45_nearby_show_me_sub =>
      'Only friends who are also on the mountain can see you.';

  @override
  String get vf45_nearby_watch_record => 'Start recording from watch';

  @override
  String get vf45_official_map_title => 'Official map';

  @override
  String get vf45_official_map_pinch_hint => 'Pinch with two fingers to zoom';

  @override
  String get vf45_official_map_caption => 'Salvamont Bucegi Map, 2025 edition';

  @override
  String get vf45_official_map_offline_note =>
      'Works offline · you are on Valea Cerbului';

  @override
  String get vf45_official_map_red_stripe => 'Red stripe';

  @override
  String get vf45_official_map_blue_cross => 'Blue cross';

  @override
  String get vf45_official_map_yellow_triangle => 'Yellow triangle';

  @override
  String get vf45_companions_title => 'Who you climbed with';

  @override
  String get vf45_companions_tag => 'Tag';

  @override
  String get vf45_companions_invite => 'Invite';

  @override
  String get vf45_companions_how_did => 'How you did';

  @override
  String get vf45_companions_this_month => 'this month';

  @override
  String get vf45_companions_tab_ascent => 'Ascent';

  @override
  String get vf45_companions_tab_time => 'Time';

  @override
  String get vf45_companions_tab_peaks => 'Peaks';

  @override
  String get vf45_companions_compare => 'Compare hikes';

  @override
  String get vf45_companions_done => 'Done';

  @override
  String get vf45_snow_day_title => 'Day on snow';

  @override
  String get vf45_snow_day_descents => 'runs';

  @override
  String get vf45_snow_day_max_speed => 'max speed';

  @override
  String get vf45_snow_day_time => 'time';

  @override
  String get vf45_snow_day_segments => 'Day segments';

  @override
  String get vf45_snow_day_tap_hint => 'tap ⋯ to fix';

  @override
  String get vf45_snow_day_split_here => 'Split here';

  @override
  String get vf45_snow_day_is_ascent => 'It\'s ascent';

  @override
  String get vf45_snow_day_is_descent => 'It\'s descent';

  @override
  String get vf45_snow_day_delete_segment => 'Delete segment';

  @override
  String get vf45_snow_day_save => 'Save day';

  @override
  String get vf45_slopes_subtitle => 'Postăvarul ski slopes';

  @override
  String get vf45_slopes_green => 'green';

  @override
  String get vf45_slopes_blue => 'blue';

  @override
  String get vf45_slopes_red => 'red';

  @override
  String get vf45_slopes_black => 'black';

  @override
  String get vf45_slopes_lifts => 'gondola, ski lift';

  @override
  String get vf45_slopes_no_live => 'map data, no live status';

  @override
  String get vf45_slopes_length => 'length';

  @override
  String get vf45_slopes_drop => 'vertical drop';

  @override
  String get vf45_slopes_start => 'start';

  @override
  String get vf45_slopes_open_note =>
      'We don\'t know if it\'s open today. Ask at the resort.';

  @override
  String get vf45_slopes_navigate => 'Navigate to start';

  @override
  String get getting_there_parking_prefix => 'Parking';

  @override
  String get settings_language_and_units => 'Language and units';

  @override
  String get emergency_primary_sos_label => 'First contact · notified on SOS';
}
