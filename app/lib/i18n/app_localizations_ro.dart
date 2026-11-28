// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Romanian Moldavian Moldovan (`ro`).
class AppLocalizationsRo extends AppLocalizations {
  AppLocalizationsRo([String locale = 'ro']) : super(locale);

  @override
  String get about => 'Despre';

  @override
  String get about_discord_subtitle => 'Discută cu comunitatea';

  @override
  String get about_github_subtitle => 'Cod sursă, probleme și contribuții';

  @override
  String get about_license => 'Licență';

  @override
  String get about_licenses => 'Licențe open source';

  @override
  String get about_privacy_policy => 'Politica de confidențialitate';

  @override
  String get about_report_bug => 'Raportează o eroare';

  @override
  String about_version(String version) {
    return 'Versiunea $version';
  }

  @override
  String get appearance => 'Aspect';

  @override
  String get account => 'Cont';

  @override
  String get account_delete_confirm =>
      'Contul, turele și pozele tale se șterg definitiv. Scrie parola ca să confirmi.';

  @override
  String get account_privacy => 'Confidențialitatea contului';

  @override
  String get add_bio => 'Adaugă descriere';

  @override
  String get add_waypoint => 'Adaugă punct de reper';

  @override
  String get after => 'După';

  @override
  String get all => 'Toate';

  @override
  String get altitude => 'Altitudine';

  @override
  String get author => 'Autor';

  @override
  String get background_location_body =>
      'hiiko colectează date despre locație în fundal astfel încât traseul tău să continue să fie înregistrat când ecranul este oprit sau aplicația este închisă. Traseul înregistrat rămâne pe dispozitivul tău până alegi să îl salvezi.\n\nAndroid oferă această opțiune doar în setările de sistem: deschide Permisiuni → Locație și alege „Permite întotdeauna”.';

  @override
  String get background_location_confirm => 'Deschide setările';

  @override
  String get background_location_title => 'Continuă înregistrarea în fundal';

  @override
  String get basic_info => 'Informații de bază';

  @override
  String get before => 'Înainte de';

  @override
  String get by => 'de';

  @override
  String get cancel => 'Anulează';

  @override
  String get discard => 'Renunță';

  @override
  String get discard_trail_confirm =>
      'Renunți la acest traseu și la modificările lui?';

  @override
  String card(num n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'Carduri',
      few: 'Carduri',
      one: 'Card',
    );
    return '$_temp0';
  }

  @override
  String get categories => 'Categorii';

  @override
  String get category => 'Categorie';

  @override
  String get change_email => 'Schimbă adresa de e-mail';

  @override
  String get change_password => 'Schimbă parola';

  @override
  String get clear_all => 'Șterge tot';

  @override
  String get close => 'Închide';

  @override
  String comment(num n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'Comentarii',
      few: 'Comentarii',
      one: 'Comentariu',
    );
    return '$_temp0';
  }

  @override
  String get completed => 'Finalizat';

  @override
  String get completion_status => 'Stare finalizare';

  @override
  String get couldnt_start_navigation =>
      'Nu s-a putut porni navigarea. Verifică conexiunea și încearcă din nou.';

  @override
  String get location_services_disabled =>
      'Serviciile de localizare sunt dezactivate. Activează GPS-ul pentru a folosi navigarea.';

  @override
  String get location_permission_denied =>
      'Permisiunea pentru locație este necesară pentru navigare.';

  @override
  String get location_permission_permanently_denied =>
      'Permisiunea pentru locație este refuzată permanent. Activeaz-o din Setări.';

  @override
  String get location_unavailable =>
      'Nu s-a putut determina locația ta. Încearcă din nou.';

  @override
  String get copy_link => 'Copiază linkul';

  @override
  String get create_waypoint => 'Creează punct de reper';

  @override
  String get creation_date => 'Data creării';

  @override
  String get current_password => 'Parola curentă';

  @override
  String get danger_zone => 'Zonă de risc';

  @override
  String get date => 'Dată';

  @override
  String get delete => 'Șterge';

  @override
  String get not_now => 'Nu acum';

  @override
  String get open => 'Deschide';

  @override
  String get delete_trail_confirm =>
      'Sigur dorești să ștergi acest traseu? Această acțiune nu poate fi anulată.';

  @override
  String get delete_blocked_while_uploading =>
      'Acest traseu se încarcă chiar acum. Așteaptă finalizarea încărcării și încearcă din nou.';

  @override
  String get delete_unsynced_trail_confirm =>
      'Ștergi acest traseu? Încă nu a fost încărcat pe server, deci acțiunea nu poate fi anulată.';

  @override
  String get delete_needs_connection =>
      'Acest traseu este deja pe server. Conectează-te la internet pentru a-l șterge.';

  @override
  String get description => 'Descriere';

  @override
  String get difficult => 'Greu';

  @override
  String get difficulty => 'Dificultate';

  @override
  String get directions => 'Indicații';

  @override
  String get distance => 'Distanță';

  @override
  String get download => 'Descarcă';

  @override
  String get duration => 'Durată';

  @override
  String get easy => 'Ușor';

  @override
  String get edit => 'Editează';

  @override
  String get edit_needs_connection =>
      'Editarea funcționează pe copia de pe server a acestui traseu. Conectează-te la internet pentru a-l edita.';

  @override
  String get edit_waypoint => 'Editează punctul de reper';

  @override
  String get edited => 'editat';

  @override
  String get elevation_gain => 'Urcare';

  @override
  String get elevation_loss => 'Coborâre (-)';

  @override
  String get elevation_profile => 'Profil de altitudine';

  @override
  String get email => 'E-mail';

  @override
  String get email_not_unique => 'Această adresă de e-mail este deja folosită.';

  @override
  String get email_updated => 'E-mail actualizat';

  @override
  String get error_deleting_trail => 'Eroare la ștergerea traseului';

  @override
  String get error_reading_file => 'Eroare la citirea fișierului';

  @override
  String get error_saving_settings => 'Eroare la salvarea setărilor';

  @override
  String get error_saving_trail => 'Eroare la salvarea traseului';

  @override
  String get error_updating_password => 'Eroare la actualizarea parolei';

  @override
  String get explore => 'Explorează';

  @override
  String get exit_navigation => 'Ieșire';

  @override
  String get stop_recording => 'Oprește înregistrarea';

  @override
  String get filter_category_deselect_hint =>
      'Apasă lung pentru a deselecta o categorie';

  @override
  String get filter_tags => 'Filtrează etichete';

  @override
  String get filter_trails => 'Filtrează traseele';

  @override
  String get finish => 'Final';

  @override
  String get finish_disabled_hint =>
      'Adaugă cel puțin 2 puncte de ancorare pentru a finaliza ruta.';

  @override
  String get follow => 'Urmărește';

  @override
  String get followers => 'Urmăritori';

  @override
  String get following => 'Urmăriri';

  @override
  String get from_photos => 'Din fotografii';

  @override
  String get help => 'Ajutor';

  @override
  String get hiking => 'Drumeție';

  @override
  String get home => 'Acasă';

  @override
  String get icon => 'Pictogramă';

  @override
  String get imperial => 'Imperial';

  @override
  String get joined => 'Membru din';

  @override
  String get language => 'Limbă';

  @override
  String get latitude => 'Latitudine';

  @override
  String get like_status => 'Stare apreciere';

  @override
  String get liked => 'Apreciate';

  @override
  String get likes => 'Aprecieri';

  @override
  String list(num n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'Liste',
      few: 'Liste',
      one: 'Listă',
    );
    return '$_temp0';
  }

  @override
  String get location => 'Locație';

  @override
  String get locations => 'Locații';

  @override
  String get center_on_my_location => 'Centrează pe locația mea';

  @override
  String get location_tracking_notification_title => 'hiiko';

  @override
  String get location_tracking_notification_text => 'Se înregistrează traseul';

  @override
  String location_tracking_notification_text_navigating(String trail) {
    return 'Navigare: $trail';
  }

  @override
  String get login => 'Autentificare';

  @override
  String get logout => 'Deconectare';

  @override
  String get longitude => 'Longitudine';

  @override
  String get map => 'Hartă';

  @override
  String get metric => 'Metric';

  @override
  String get moderate => 'Mediu';

  @override
  String get my_account => 'Contul meu';

  @override
  String in_distance(String distance) {
    return 'peste $distance';
  }

  @override
  String get name => 'Nume';

  @override
  String get navigate => 'Navighează';

  @override
  String get new_password => 'Parolă nouă';

  @override
  String get new_password_success => 'Noua parolă a fost setată';

  @override
  String get new_trail => 'Traseu nou';

  @override
  String get trail_source_planner => 'Desenează un traseu';

  @override
  String get trail_source_import_error => 'Fișierul nu a putut fi importat';

  @override
  String get trail_source_offline_import_error =>
      'Offline pot fi importate doar fișiere GPX';

  @override
  String get no_comments_so_far => 'Niciun comentariu până acum';

  @override
  String get no_data => 'Fără date';

  @override
  String get no_description_for_now => 'Nicio descriere momentan';

  @override
  String get no_gps_data_in_image =>
      'Nu s-au găsit date GPS în această fotografie.';

  @override
  String get no_preference => 'Fără preferință';

  @override
  String get no_trails_found => 'Niciun traseu găsit';

  @override
  String get not_completed => 'Nefinalizat';

  @override
  String get notifications => 'Notificări';

  @override
  String get only_me => 'Doar eu';

  @override
  String get or => 'sau';

  @override
  String get own_trails_empty_body =>
      'Traseele pe care le înregistrezi sau le salvezi offline apar aici și se încarcă automat când revii online.';

  @override
  String get own_trails_empty_title => 'Nimic salvat încă';

  @override
  String get own_trails_offline_banner =>
      'Offline — se afișează doar traseele de pe acest dispozitiv.';

  @override
  String get trails_on_device => 'Trasee (pe dispozitiv)';

  @override
  String get pause => 'Pauză';

  @override
  String get password => 'Parolă';

  @override
  String get password_confirm => 'Confirmă parola';

  @override
  String get passwords_must_match => 'Parolele trebuie să coincidă';

  @override
  String photo_copy_failed_toast(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Traseu salvat, dar $count de fotografii nu au putut fi salvate.',
      few: 'Traseu salvat, dar $count fotografii nu au putut fi salvate.',
      one: 'Traseu salvat, dar o fotografie nu a putut fi salvată.',
    );
    return '$_temp0';
  }

  @override
  String get photos => 'Fotografii și videoclipuri';

  @override
  String photos_skipped_no_gps(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count de fotografii omise — lipsesc datele GPS',
      few: '$count fotografii omise — lipsesc datele GPS',
      one: '1 fotografie omisă — lipsesc datele GPS',
    );
    return '$_temp0';
  }

  @override
  String get privacy => 'Confidențialitate';

  @override
  String get private => 'Privat';

  @override
  String get profile => 'Profil';

  @override
  String get public => 'Public';

  @override
  String get reached_end_of_trail => 'Ai ajuns la capătul traseului.';

  @override
  String get register => 'Înregistrare';

  @override
  String get reorder_photos_hint =>
      'Apasă lung și trage pentru a reordona fotografiile.';

  @override
  String get reset => 'Resetează';

  @override
  String get resume => 'Reia';

  @override
  String resume_navigation_prompt(String trail) {
    return 'Reiei navigarea pe $trail?';
  }

  @override
  String get resume_recording_prompt => 'Reiei înregistrarea?';

  @override
  String route(num n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'Rute',
      few: 'Rute',
      one: 'Rută',
    );
    return '$_temp0';
  }

  @override
  String get follow_roads => 'Urmează drumurile';

  @override
  String get follow_roads_description =>
      'Aliniază traseul înregistrat la cele mai apropiate drumuri și poteci.';

  @override
  String get recalculate_heights => 'Recalculează altitudinile';

  @override
  String get recalculate_heights_description =>
      'Înlocuiește altitudinea GPS înregistrată cu valori mai precise de pe hartă.';

  @override
  String get track_transform_failed =>
      'Traseul nu a putut fi ajustat. Verifică conexiunea și încearcă din nou.';

  @override
  String get save => 'Salvează';

  @override
  String get search => 'Caută';

  @override
  String get search_for_trails_places => 'Caută trasee, liste, locuri';

  @override
  String get select_date => 'Selectează data';

  @override
  String get settings => 'Setări';

  @override
  String get settings_notification_comment_mention =>
      'Cineva te-a menționat într-un comentariu';

  @override
  String get settings_notification_list_share =>
      'Cineva a partajat o listă cu tine';

  @override
  String get settings_notification_new_follower => 'Ai un urmăritor nou';

  @override
  String get settings_notification_summit_log_create =>
      'Cineva a adăugat o însemnare de vârf la traseul tău';

  @override
  String get settings_notification_summit_log_mention =>
      'Cineva te-a menționat într-o însemnare de vârf';

  @override
  String get settings_notification_trail_comment =>
      'Cineva a lăsat un comentariu la traseul tău';

  @override
  String get settings_notification_trail_like =>
      'Cineva a apreciat traseul tău';

  @override
  String get settings_notification_trail_mention =>
      'Cineva te-a menționat într-un traseu';

  @override
  String get settings_notification_trail_share =>
      'Cineva a partajat un traseu cu tine';

  @override
  String get settings_privacy_account_private =>
      'Doar tu îți poți vedea profilul. Nu vei apărea în rezultatele căutării. Alți utilizatori nu te pot urmări și nu îți pot partaja trasee. Poți publica în continuare trasee sau liste.';

  @override
  String get settings_privacy_account_public =>
      'Oricine îți poate vedea profilul. Apari în rezultatele căutării. Alți utilizatori te pot urmări și îți pot partaja trasee.';

  @override
  String get settings_privacy_lists_private =>
      'Listele tale sunt private în mod implicit. Nimeni în afară de tine nu le va putea vedea. Poți schimba această setare oricând pentru fiecare listă în parte.';

  @override
  String get settings_privacy_lists_public =>
      'Listele tale sunt publice în mod implicit. Oricine le va putea vedea. Poți schimba această setare oricând pentru fiecare listă în parte.';

  @override
  String get settings_privacy_trails_private =>
      'Traseele tale sunt private în mod implicit. Nimeni în afară de tine nu le va putea vedea. Poți schimba această setare oricând pentru fiecare traseu în parte.';

  @override
  String get settings_privacy_trails_public =>
      'Traseele tale sunt publice în mod implicit. Oricine le va putea vedea. Poți schimba această setare oricând pentru fiecare traseu în parte.';

  @override
  String get share => 'Partajează';

  @override
  String get share_profile => 'Partajează profilul';

  @override
  String get shared => 'Partajate';

  @override
  String get shortcut_new_trail => 'Traseu nou';

  @override
  String get show_on_map => 'Afișează pe hartă';

  @override
  String signout_unsynced_warning(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Ai $count de trasee neîncărcate încă. Deconectarea nu le va șterge — vor rămâne aici când te reconectezi — dar nu vor fi încărcate până atunci.',
      few:
          'Ai $count trasee neîncărcate încă. Deconectarea nu le va șterge — vor rămâne aici când te reconectezi — dar nu vor fi încărcate până atunci.',
      one: 'Ai 1 traseu neîncărcat încă. Deconectarea nu îl va șterge — va rămâne aici când te reconectezi — dar nu va fi încărcat până atunci.',
    );
    return '$_temp0';
  }

  @override
  String get slogan => 'Traseele tale. Datele tale. Serverul tău.';

  @override
  String get sort => 'Sortează';

  @override
  String get speed => 'Viteză';

  @override
  String get start => 'Start';

  @override
  String get subcategories => 'Subcategorii';

  @override
  String get summit_book => 'Jurnal';

  @override
  String get sync_discard_draft_confirm =>
      'Ștergi această înregistrare? Nu a fost încărcată nicăieri.';

  @override
  String get sync_draft => 'Ciornă';

  @override
  String get sync_failed => 'Încărcare eșuată · Atinge pentru a reîncerca';

  @override
  String get sync_pending => 'În așteptarea încărcării';

  @override
  String get sync_section_failed_body =>
      'Încărcarea nu a reușit. Încearcă din nou.';

  @override
  String get sync_section_pending_online_body =>
      'Se încarcă automat în câteva clipe.';

  @override
  String get sync_section_uploading_body =>
      'Se trimite acest traseu către serverul tău.';

  @override
  String get sync_section_draft_body =>
      'Această înregistrare există doar pe acest dispozitiv.';

  @override
  String get sync_section_draft_title => 'Încă neîncărcat';

  @override
  String get sync_section_failed_title => 'Încărcare eșuată';

  @override
  String get sync_section_pending_offline_body =>
      'Se va încărca când revii online';

  @override
  String get sync_section_retry => 'Reîncearcă';

  @override
  String get sync_section_upload => 'Încarcă';

  @override
  String get sync_section_upload_now => 'Încarcă acum';

  @override
  String get sync_uploading => 'Se încarcă…';

  @override
  String get tags => 'Etichete';

  @override
  String get theme_dark => 'Întunecat';

  @override
  String get theme_light => 'Luminos';

  @override
  String get theme_system => 'Urmează sistemul';

  @override
  String get time_in_motion => 'Timp';

  @override
  String trail(num n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'Trasee',
      few: 'Trasee',
      one: 'Traseu',
    );
    return '$_temp0';
  }

  @override
  String get trail_saved_successfully => 'Traseul a fost salvat';

  @override
  String get trail_not_on_this_device =>
      'Acest traseu nu se mai află pe acest dispozitiv.';

  @override
  String get trail_uploaded_reopen_to_edit =>
      'Acest traseu s-a încărcat. Redeschide-l din traseele tale pentru a continua editarea.';

  @override
  String get some_waypoints_failed_to_save =>
      'Traseu salvat, dar unele puncte de reper nu au putut fi salvate';

  @override
  String get units => 'Unități de măsură';

  @override
  String get users => 'Utilizatori';

  @override
  String get username => 'Nume de utilizator';

  @override
  String get username_not_unique =>
      'Acest nume de utilizator este deja folosit. Încearcă altul.';

  @override
  String get visibilty_status => 'Stare vizibilitate';

  @override
  String get web => 'Web';

  @override
  String waypoints(num n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'Puncte de reper',
      few: 'Puncte de reper',
      one: 'Punct de reper',
    );
    return '$_temp0';
  }

  @override
  String get wrong_username_or_password =>
      'Nume de utilizator sau parolă incorectă';

  @override
  String get oauth_provider_unavailable =>
      'Acest server nu mai oferă această opțiune de autentificare.';

  @override
  String get oauth_login_rate_limited =>
      'Prea multe încercări de autentificare din rețeaua ta. Încearcă din nou într-un minut.';

  @override
  String oauth_login_rate_limited_seconds(int seconds) {
    String _temp0 = intl.Intl.pluralLogic(
      seconds,
      locale: localeName,
      other: '$seconds de secunde',
      few: '$seconds secunde',
      one: 'o secundă',
    );
    return 'Prea multe încercări de autentificare din rețeaua ta. Încearcă din nou în $_temp0.';
  }

  @override
  String get oauth_login_server_unavailable =>
      'Serverul este temporar indisponibil. Încearcă să te autentifici mai târziu.';

  @override
  String get oauth_login_rejected =>
      'Serverul nu a putut iniția această autentificare. Încearcă din nou și actualizează aplicația dacă eroarea persistă.';

  @override
  String get server_incompatible_title => 'Server incompatibil';

  @override
  String get server_incompatible =>
      'Acest server rulează o versiune de hiiko pe care aplicația nu o suportă. Autentificarea va fi posibilă după actualizarea serverului.';

  @override
  String server_incompatible_version(String version) {
    return 'Versiune server: $version';
  }

  @override
  String get you_have_arrived => 'Ai ajuns la destinație';

  @override
  String get settings_categories_confirm_disable_title =>
      'Ascunzi această categorie?';

  @override
  String get settings_categories_confirm_disable_subcategory_title =>
      'Ascunzi această subcategorie?';

  @override
  String settings_categories_confirm_disable_body(int count) {
    return '$count dintre traseele tale folosesc această categorie. Vor rămâne publicate, dar acest filtru va fi ascuns.';
  }

  @override
  String get settings_categories_confirm_view_trails => 'Vezi traseele';

  @override
  String get settings_categories_confirm_disable_confirm =>
      'Dezactivează oricum';

  @override
  String get settings_categories_empty_title => 'Fără subcategorii';

  @override
  String get settings_categories_empty_body =>
      'Această categorie nu are subcategorii de configurat.';

  @override
  String get settings_categories_reorder_hint =>
      'Categoriile controlează ce tipuri de trasee vezi și în ce ordine. Dezactivează una pentru a o ascunde ca filtru — traseele tale rămân publicate, doar că nu vor mai apărea sub acea categorie. Atinge o categorie pentru a-i gestiona individual subcategoriile.\n\nPentru a schimba ordinea, apasă lung un rând și trage-l în noua poziție. Ordinea setată aici se aplică peste tot unde sunt afișate categoriile.';

  @override
  String get something_went_wrong => 'Ceva nu a mers bine';

  @override
  String get technical_details => 'Detalii tehnice';

  @override
  String get link => 'Link';

  @override
  String get url => 'URL';

  @override
  String get open_in_new_tab => 'Deschide într-o filă nouă';

  @override
  String get remove => 'Elimină';

  @override
  String get remove_download_confirm_body =>
      'Această acțiune elimină copia descărcată de pe acest dispozitiv. Traseul în sine nu este șters — va trebui să îl descarci din nou pentru a-l folosi offline.';

  @override
  String get apply => 'Aplică';

  @override
  String get add_at_least_2_anchors_hint =>
      'Adaugă cel puțin 2 puncte de ancorare pentru a vedea profilul de altitudine.';

  @override
  String get reverse_direction => 'Inversează direcția';

  @override
  String get delete_all => 'Șterge tot';

  @override
  String get auto_routing => 'Rutare automată';

  @override
  String get auto_routing_hint =>
      'Urmează automat drumurile și potecile între punctele de ancorare.';

  @override
  String get travel_profile => 'Profil de deplasare';

  @override
  String get no_elevation_data => 'Fără date de altitudine';

  @override
  String get available_offline => 'Disponibil offline';

  @override
  String get search_for_a_location => 'Caută o locație';

  @override
  String no_results_for_query(String query) {
    return 'Niciun rezultat pentru „$query”';
  }

  @override
  String get filter => 'Filtrează';

  @override
  String get no_bio_yet => 'Nicio descriere încă.';

  @override
  String get show_more => 'Afișează mai mult';

  @override
  String get show_less => 'Afișează mai puțin';

  @override
  String get feed => 'Flux';

  @override
  String get profile_feed_empty_own => 'Nu ai încă nicio activitate.';

  @override
  String profile_feed_empty_other(String username) {
    return '$username nu are încă nicio activitate.';
  }

  @override
  String get find_people => 'Găsește persoane';

  @override
  String get profile_trails_empty_other_title =>
      'Încă nu există trasee publice';

  @override
  String profile_trails_empty_other_body(String username) {
    return 'Traseele pe care $username le face publice vor apărea aici.';
  }

  @override
  String get profile_lists_empty_own_title => 'Nicio listă încă';

  @override
  String get profile_lists_empty_own_body =>
      'Listele grupează traseele în colecții, cum ar fi o tură de mai multe zile sau favoritele tale locale. Le poți crea în aplicația web.';

  @override
  String get profile_lists_empty_other_title => 'Încă nu există liste publice';

  @override
  String profile_lists_empty_other_body(String username) {
    return 'Listele pe care $username le face publice vor apărea aici.';
  }

  @override
  String get profile_following_empty_title => 'Nu urmărești pe nimeni încă';

  @override
  String get profile_following_empty_own_body =>
      'Urmărește persoane pentru a fi la curent cu cele mai noi trasee publice ale lor, inclusiv de pe alte instanțe.';

  @override
  String profile_following_empty_other_body(String username) {
    return 'Conturile pe care le urmărește $username vor apărea aici.';
  }

  @override
  String get profile_followers_empty_title => 'Niciun urmăritor încă';

  @override
  String get profile_followers_empty_own_body =>
      'Persoanele care te urmăresc vor apărea aici și vor fi la curent cu cele mai noi trasee publice ale tale.';

  @override
  String profile_followers_empty_other_body(String username) {
    return 'Persoanele care îl urmăresc pe $username vor apărea aici.';
  }

  @override
  String get library_empty_title => 'Niciun traseu descărcat';

  @override
  String get library_empty_body =>
      'Traseele pe care le descarci sunt păstrate aici pentru a le putea deschide offline.';

  @override
  String get library_empty_search_body =>
      'Încearcă un alt termen de căutare sau șterge filtrele.';

  @override
  String get search_location => 'Caută locația';

  @override
  String get search_library => 'Caută în bibliotecă…';

  @override
  String language_and_units(String language, String units) {
    return '$language și $units';
  }

  @override
  String get edit_route => 'Editează ruta';

  @override
  String get undo => 'Anulează';

  @override
  String get redo => 'Refă';

  @override
  String get bold => 'Îngroșat';

  @override
  String get italic => 'Cursiv';

  @override
  String get underline => 'Subliniat';

  @override
  String get bullet_list => 'Listă cu marcatori';

  @override
  String get ordered_list => 'Listă numerotată';

  @override
  String get blockquote => 'Citat';

  @override
  String get library => 'Salvate';

  @override
  String get settings_offline_regions_title => 'Hărți fără net';

  @override
  String get regions_search_hint => 'Caută regiuni';

  @override
  String get regions_update_available => 'Actualizare disponibilă';

  @override
  String get regions_update_action => 'Actualizează';

  @override
  String get regions_retry => 'Reîncearcă';

  @override
  String get regions_not_yet_available => 'Indisponibil momentan';

  @override
  String get regions_build_failed => 'Generarea a eșuat';

  @override
  String regions_delete_confirm_title(String name) {
    return 'Ștergi $name?';
  }

  @override
  String get regions_delete_confirm_body =>
      'Această acțiune elimină harta și datele de altitudine descărcate pentru această regiune. Va trebui să le descarci din nou pentru a le folosi offline.';

  @override
  String get regions_delete_confirm_action => 'Șterge';

  @override
  String regions_disk_usage_summary(String size, num count) {
    return '$size utilizați pentru $count regiuni descărcate';
  }

  @override
  String get regions_empty_search_title => 'Nicio regiune potrivită';

  @override
  String get regions_empty_search_body => 'Încearcă un alt termen de căutare.';

  @override
  String get regions_empty_catalog_title => 'Nicio regiune offline disponibilă';

  @override
  String get regions_empty_catalog_body =>
      'Solicită administratorului instanței hiiko să configureze regiuni descărcabile.';

  @override
  String get regions_vector_tile_title => 'Vector';

  @override
  String get regions_dem_tile_title => 'Date de altitudine';

  @override
  String get regions_download_failed => 'Descărcare eșuată';

  @override
  String get regions_dem_locked_subtitle => 'Descarcă mai întâi datele hărții';

  @override
  String get regions_offline_unavailable_title => 'Nu se pot încărca regiunile';

  @override
  String get regions_offline_unavailable_body =>
      'Conectează-te la internet pentru a răsfoi și gestiona regiunile descărcabile.';

  @override
  String get regions_map_geometry_failed =>
      'Nu s-a putut încărca conturul regiunii';

  @override
  String get regions_map_back_label => 'Înapoi la regiuni';

  @override
  String regions_group_expand_label(String name) {
    return 'Extinde $name';
  }

  @override
  String regions_group_collapse_label(String name) {
    return 'Restrânge $name';
  }

  @override
  String get offline_title => 'Ești offline';

  @override
  String get offline_try_again => 'Încearcă din nou';

  @override
  String get offline_map_body =>
      'Conectează-te la internet pentru a încărca harta. Traseele descărcate sunt încă disponibile.';

  @override
  String get offline_list_body =>
      'Conectează-te la internet pentru a încărca listele.';

  @override
  String get offline_profile_body =>
      'Conectează-te la internet pentru a-ți încărca profilul complet.';

  @override
  String get offline_settings_banner =>
      'Ești offline. Setările sunt doar pentru citire până la reconectare.';

  @override
  String get offline_action_unavailable =>
      'Ești offline — încearcă din nou după ce revii online.';

  @override
  String get offline_categories_body =>
      'Conectează-te la internet pentru a gestiona categoriile.';

  @override
  String get offline_trail_search_body =>
      'Conectează-te la internet pentru a căuta trasee. Traseele descărcate sunt încă disponibile.';

  @override
  String get selected_location => 'Locație selectată';

  @override
  String distance_from_your_location(String distance) {
    return 'La $distance de locația ta';
  }

  @override
  String get plan_route_from_here => 'Planifică o rută de aici';

  @override
  String get recent_searches => 'Căutări recente';

  @override
  String get clear_search_history => 'Șterge istoricul căutărilor';

  @override
  String get clear_search_history_confirm => 'Elimini toate căutările recente?';

  @override
  String get nav_remaining => 'Rămas';

  @override
  String get nav_arrival => 'Sosire';

  @override
  String get nav_climb_left => 'Urcare rămasă';

  @override
  String get group_tab_plan => 'Programează o tură';

  @override
  String group_code_share(String code) {
    return 'Codul grupului: $code';
  }

  @override
  String get trail_source_group_title => 'Mergi cu prietenii';

  @override
  String get report_take_photo => 'Fă o poză';

  @override
  String get nav_battery_saver => 'Economisire baterie';

  @override
  String get nav_group_short => 'Grup';

  @override
  String get trail_weather_title => 'Vremea pe traseu';

  @override
  String get trail_access_title => 'Cum ajungi la start';

  @override
  String salvamont_more_numbers(int count) {
    return 'Alte numere Salvamont ($count)';
  }

  @override
  String get nav_exit_title => 'Ai terminat tura?';

  @override
  String get nav_exit_discard => 'Ieși fără să salvezi';

  @override
  String get nav_exit_leave => 'Ieși din navigare';

  @override
  String get nav_exit_continue => 'Continuă tura';

  @override
  String get off_trail_title => 'Ai ieșit de pe traseu';

  @override
  String off_trail_body(int meters) {
    return 'Traseul e la $meters m de tine';
  }

  @override
  String get off_trail_back => 'Ești din nou pe traseu';

  @override
  String get off_trail_snooze => 'Știu, merg pe aici';

  @override
  String get nav_map_layers => 'Straturi hartă';

  @override
  String get nav_peak_finder => 'Ce vârf e acela?';

  @override
  String get sos_locating => 'Se caută locația…';

  @override
  String get sos_location_approximate =>
      'Ultima locație cunoscută (aproximativ)';

  @override
  String get welcome_continue_guest => 'Continuă fără cont';

  @override
  String get welcome_sign_in => 'Intră în cont';

  @override
  String get welcome_create_account => 'Creează cont';

  @override
  String get welcome_tagline =>
      'Trasee, navigare și SOS pentru munții din România';

  @override
  String get account_needed_title => 'Ai nevoie de un cont';

  @override
  String get account_needed_publish => 'Creează un cont ca să-ți publici tura.';

  @override
  String get account_needed_like =>
      'Creează un cont ca să-ți păstrezi favoritele peste tot.';

  @override
  String get account_needed_follow =>
      'Creează un cont ca să urmărești alți drumeți.';

  @override
  String get account_needed_group => 'Creează un cont ca să pornești un grup.';

  @override
  String get account_needed_profile =>
      'Creează un cont ca să-ți vezi turele și statisticile.';

  @override
  String get account_not_now => 'Nu acum';

  @override
  String get register_title => 'Creează cont';

  @override
  String get register_display_name => 'Nume';

  @override
  String get register_email => 'Email';

  @override
  String get register_password => 'Parolă';

  @override
  String get register_password_hint => 'Minimum 8 caractere';

  @override
  String get register_accept_terms => 'Sunt de acord cu Termenii';

  @override
  String get register_accept_privacy =>
      'Am citit Politica de confidențialitate';

  @override
  String get register_submit => 'Creează cont';

  @override
  String get register_check_email => 'Verifică emailul ca să confirmi contul.';

  @override
  String get consent_updated_title => 'Politicile noastre s-au schimbat';

  @override
  String get consent_accept => 'Sunt de acord';

  @override
  String get legal_privacy => 'Politica de confidențialitate';

  @override
  String get legal_terms => 'Termeni';

  @override
  String get legal_draft_notice => 'Textul politicii este în lucru.';

  @override
  String get profile_title => 'Profilul tău';

  @override
  String get profile_phone => 'Telefon';

  @override
  String get profile_city => 'Oraș';

  @override
  String get profile_language => 'Limbă';

  @override
  String get profile_experience => 'Experiență pe munte';

  @override
  String get experience_beginner => 'Începător';

  @override
  String get experience_intermediate => 'Mediu';

  @override
  String get experience_advanced => 'Avansat';

  @override
  String get emergency_title => 'Contact de urgență';

  @override
  String get emergency_name => 'Numele persoanei';

  @override
  String get emergency_phone => 'Telefonul persoanei';

  @override
  String get emergency_relation => 'Relație';

  @override
  String get emergency_medical => 'Informații medicale (opțional)';

  @override
  String get emergency_medical_consent =>
      'Sunt de acord ca aceste informații să fie păstrate — le vezi tu și le poți arăta salvatorilor.';

  @override
  String get account_export => 'Descarcă datele mele';

  @override
  String get account_delete => 'Șterge contul';

  @override
  String get guest_upload_title => 'Salvezi turele în cont?';

  @override
  String guest_upload_body(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Ai înregistrat $count de ture fără cont.',
      few: 'Ai înregistrat $count ture fără cont.',
      one: 'Ai înregistrat o tură fără cont.',
    );
    return '$_temp0';
  }

  @override
  String get guest_upload_yes => 'Salvează-le';

  @override
  String get guest_upload_later => 'Mai târziu';

  @override
  String get guest_trails_section_title => 'Ture fără cont';

  @override
  String get session_expired_message =>
      'Sesiunea a expirat, intră din nou în cont.';

  @override
  String get delete_account_reauth =>
      'Pentru siguranță, intră din nou în cont și apoi șterge contul.';

  @override
  String nav_sunset_safe(String time) {
    return 'apus $time · ai timp';
  }

  @override
  String nav_sunset_hurry(String time) {
    return 'apus $time · grăbește-te';
  }

  @override
  String get active_hikers_none => 'Nimeni acum';

  @override
  String active_hikers_count(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count de drumeți pe traseu acum',
      few: '$count drumeți pe traseu acum',
      one: '1 drumeț pe traseu acum',
    );
    return '$_temp0';
  }

  @override
  String get trail_conditions_today => 'Starea traseului azi';

  @override
  String get sos_sending => 'Se trimite SOS…';

  @override
  String get sos_expired_title => 'SOS expirat pe server';

  @override
  String get sos_resend => 'Retrimite SOS';

  @override
  String get sos_resend_pending => 'Se retrimite SOS... se așteaptă conexiunea';

  @override
  String sos_last_seen_minutes(int n) {
    return 'Ultimul semn acum $n min';
  }

  @override
  String sos_no_sign_hours(int n) {
    return 'Fără semn de $n h';
  }

  @override
  String get sos_send_failed_title => 'SOS nu a plecat';

  @override
  String get sos_send_failed_body => 'Nu am putut trimite alerta. Sună direct:';

  @override
  String get sos_call_112 => 'Sună 112';

  @override
  String get sos_alert_nearby => 'Anunță pe cei din apropiere';

  @override
  String get sos_details_hint => 'Detalii scurte (opțional)...';

  @override
  String get offline_edit_saved =>
      'Salvat pe telefon. Se trimite când ai semnal.';

  @override
  String get offline_edit_needs_network =>
      'Punctele și traseul se pot modifica doar cu internet. Restul modificărilor le poți salva acum.';

  @override
  String get edit_conflict_title => 'Traseul s-a schimbat pe server';

  @override
  String get edit_conflict_body =>
      'A fost modificat de pe alt dispozitiv cât timp erai fără semnal.';

  @override
  String get edit_conflict_body_online =>
      'A fost modificat între timp, de pe alt dispozitiv.';

  @override
  String get edit_conflict_keep_mine => 'Păstrează varianta mea';

  @override
  String get edit_conflict_take_server => 'Ia varianta de pe server';

  @override
  String get live_report_queued => 'Raport salvat. Se trimite când ai semnal.';

  @override
  String get connected_devices_title => 'Dispozitive conectate';

  @override
  String get connected_devices_this => 'Acest dispozitiv';

  @override
  String connected_devices_last_used(String when) {
    return 'Folosit ultima dată $when';
  }

  @override
  String get connected_devices_revoke => 'Deconectează';

  @override
  String get connected_devices_revoke_others =>
      'Deconectează celelalte dispozitive';

  @override
  String get connected_devices_revoke_others_confirm =>
      'Deconectezi contul de pe toate celelalte dispozitive?';

  @override
  String get connected_devices_empty => 'Niciun dispozitiv conectat.';

  @override
  String get session_revoked_message =>
      'Ai fost deconectat de pe acest dispozitiv.';

  @override
  String get update_required_title => 'Actualizează aplicația';

  @override
  String get update_required_body =>
      'Există o versiune nouă. Unele funcții merg doar după actualizare.';

  @override
  String get update_required_action => 'Actualizează';

  @override
  String get update_required_later => 'Mai târziu';

  @override
  String get tab_community => 'Comunitate';

  @override
  String get tab_saved => 'Salvate';

  @override
  String get tab_me => 'Eu';

  @override
  String get plus_open_a11y =>
      'Adaugă: înregistrează, desenează sau importă o tură';

  @override
  String get plus_title => 'Ce vrei să faci?';

  @override
  String get plus_record_title => 'Înregistrează o tură';

  @override
  String get plus_record_body => 'Pornește acum, fără traseu ales';

  @override
  String get plus_draw_title => 'Desenează un traseu';

  @override
  String get plus_draw_body => 'Alegi punctele pe hartă';

  @override
  String get plus_group_body => 'Creezi un grup sau intri cu un cod';

  @override
  String get plus_import_title => 'Adaugă un fișier';

  @override
  String get plus_import_body => 'GPX, KML sau FIT de pe telefon';

  @override
  String get explore_search_hint => 'Unde mergi azi?';

  @override
  String get explore_search_a11y => 'Caută trasee sau locuri';

  @override
  String get explore_filters_a11y => 'Filtre';

  @override
  String get map_layers_a11y => 'Straturi hartă';

  @override
  String get map_3d_a11y => 'Mod 3D';

  @override
  String get map_3d => '3D';

  @override
  String get my_location_a11y => 'Locația mea';

  @override
  String get map_3d_hint => 'Două degete în sus înclină harta.';

  @override
  String get explore_sheet_title => 'Trasee în jur';

  @override
  String explore_count_nearest(int count) {
    return '$count · cele mai apropiate';
  }

  @override
  String explore_count(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count de trasee',
      few: '$count trasee',
      one: '1 traseu',
    );
    return '$_temp0';
  }

  @override
  String get chip_near_me => 'Lângă mine';

  @override
  String get chip_by_train => 'Cu trenul';

  @override
  String get chip_under_4h => 'Sub 4 ore';

  @override
  String trail_where_from_you(String place, String distance) {
    return '$place · $distance de tine';
  }

  @override
  String group_active_pill(String code) {
    return 'Grupul tău · $code';
  }

  @override
  String get save_a11y => 'Salvează';

  @override
  String train_chip(String distance) {
    return 'Cu trenul · $distance';
  }

  @override
  String get train_sheet_title => 'Cu trenul până la start';

  @override
  String train_sheet_body(String station, String distance) {
    return 'Gara $station · $distance pe jos · linia albastră';
  }

  @override
  String get train_go_station => 'Du-mă la gară';

  @override
  String get train_see_trains => 'Vezi trenurile';

  @override
  String rail_station_label(String name) {
    return 'Gara $name';
  }

  @override
  String get saved_downloaded => 'Descărcate';

  @override
  String get saved_favorites => 'Favorite';

  @override
  String get saved_collections => 'Colecții';

  @override
  String get saved_mine => 'Ale mele';

  @override
  String get saved_empty_downloaded =>
      'Traseele descărcate apar aici și merg fără semnal.';

  @override
  String get saved_empty_favorites =>
      'Apasă inima de pe un traseu ca să-l păstrezi aici.';

  @override
  String get saved_empty_collections =>
      'Grupează trasee, de exemplu „Weekend în Bucegi”.';

  @override
  String get saved_empty_mine =>
      'Turele înregistrate, desenate sau importate apar aici.';

  @override
  String get collection_new => 'Colecție nouă';

  @override
  String get collection_name_hint => 'Nume';

  @override
  String get collection_rename => 'Redenumește';

  @override
  String get collection_delete => 'Șterge colecția';

  @override
  String collection_delete_confirm(String name) {
    return 'Ștergi „$name”? Traseele rămân.';
  }

  @override
  String get collection_public => 'Oricine o poate vedea';

  @override
  String get collection_remove_trail => 'Scoate din colecție';

  @override
  String get save_sheet_title => 'Salvează în…';

  @override
  String get save_sheet_download => 'Descarcă pentru offline';

  @override
  String get account_needed_collections =>
      'Intră în cont ca să-ți păstrezi favoritele și colecțiile pe orice telefon.';

  @override
  String auto_trail_name_route(String from, String to) {
    return '$from → $to';
  }

  @override
  String auto_trail_name_date(String date) {
    return 'Tura din $date';
  }

  @override
  String get duration_explainer => 'Timp de mers, fără pauze';

  @override
  String get salvamont_dispatch_label => 'Salvamont 0725 826 668';

  @override
  String get sos_tooltip => 'SOS';

  @override
  String get layers_title => 'Straturi';

  @override
  String get layers_base_vector => 'Hartă';

  @override
  String get layers_base_satellite => 'Satelit';

  @override
  String get layers_base_sentinel => 'Satelit fără nori';

  @override
  String get layers_base_topo => 'Topografică';

  @override
  String get layers_section_safety => 'Siguranță';

  @override
  String get layers_salvamont => 'Baze Salvamont';

  @override
  String get layers_slope => 'Pante peste 30°';

  @override
  String get layers_sun_shadow => 'Soare și umbră';

  @override
  String get layers_section_live => 'Din satelit';

  @override
  String get layers_snow => 'Zăpadă';

  @override
  String get layers_daily_sat => 'Poză din satelit';

  @override
  String get layers_sat_date => 'Ieri';

  @override
  String get layers_sat_date_label => 'Data pasajului satelitar';

  @override
  String get layers_radar => 'Radar ploaie';

  @override
  String get layers_forest_loss => 'Tăieri recente de pădure';

  @override
  String get layers_waymarks => 'Marcaje turistice';

  @override
  String get slope_legend_title => 'Pante peste 30°';

  @override
  String get slope_legend_note =>
      'DEM ~30 m (Mapterhorn/Copernicus). Micro-relieful abrupt (<30 m) poate fi mai înclinat în teren.';

  @override
  String solar_shadows_time(String time) {
    return 'Umbre solare · $time';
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
      other: '$n de poze de la drumeți',
      few: '$n poze de la drumeți',
      one: '1 poză de la drumeți',
    );
    return '$_temp0';
  }

  @override
  String get trail_train_chip => 'Cu trenul';

  @override
  String trail_reviews_count(num n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n de recenzii',
      few: '$n recenzii',
      one: '1 recenzie',
    );
    return '$_temp0';
  }

  @override
  String get trail_stat_length => 'lungime';

  @override
  String get trail_stat_climb => 'urcare';

  @override
  String get trail_stat_estimated => 'estimat';

  @override
  String get trail_stat_type => 'tip';

  @override
  String get trail_type_linear => 'Liniar';

  @override
  String get trail_type_loop => 'Circuit';

  @override
  String get trail_read_more => 'Mai mult';

  @override
  String get trail_time_title => 'Mai am timp?';

  @override
  String trail_time_arrive_top(String time) {
    return 'Dacă pleci acum, ajungi sus la $time.';
  }

  @override
  String trail_time_late(String time) {
    return 'Nu ajungi înapoi pe lumină. Pleacă până la $time.';
  }

  @override
  String trail_train_row(String name, String distance) {
    return 'Gara $name · $distance pe jos';
  }

  @override
  String get trail_train_timetable => 'Vezi mersul trenurilor';

  @override
  String get trail_parking_title => 'Parcare la start';

  @override
  String get trail_parking_free => 'Gratuită';

  @override
  String get trail_parking_paid => 'Cu plată';

  @override
  String trail_parking_spaces(int n) {
    return '$n locuri';
  }

  @override
  String trail_parking_distance(String distance) {
    return 'la $distance de start';
  }

  @override
  String get trail_cabins_title => 'Cabane pe drum';

  @override
  String trail_cabin_eta(String duration) {
    return 'la $duration de la start';
  }

  @override
  String get trail_cabin_open => 'Deschisă';

  @override
  String get trail_cabin_closed => 'Închisă';

  @override
  String get trail_cabin_call => 'Sună cabana';

  @override
  String trail_weather_at_top(String time, int temp, int rain) {
    return 'Sus la $time: $temp° · ploaie $rain%';
  }

  @override
  String trail_weather_ridge_wind(int n) {
    return 'Vânt pe creastă $n km/h';
  }

  @override
  String trail_weather_sunset(String time) {
    return 'Apus $time';
  }

  @override
  String trail_weather_mud(int mm) {
    return 'Noroi probabil: $mm mm ploaie în 3 zile';
  }

  @override
  String trail_weather_snow_3d(int mm) {
    return 'Zăpadă recentă: $mm mm precipitații în 3 zile';
  }

  @override
  String trail_weather_feels_like(int t) {
    return 'Se simte ca $t°';
  }

  @override
  String get trail_weather_storm => 'Risc de furtună';

  @override
  String trail_weather_gorge(String ratio) {
    return 'Apă mare în chei ($ratio×)';
  }

  @override
  String trail_conditions_from(int n) {
    return 'de la $n drumeți';
  }

  @override
  String get trail_condition_marcaj_bun => 'Marcaj bun';

  @override
  String get trail_condition_marcaj_sters => 'Marcaj șters';

  @override
  String get trail_condition_noroi => 'Noroi';

  @override
  String get trail_condition_gheata => 'Gheață';

  @override
  String get trail_condition_zapada => 'Zăpadă';

  @override
  String get trail_condition_copac_cazut => 'Copac căzut';

  @override
  String get trail_condition_izvorul_curge => 'Izvorul curge';

  @override
  String get trail_condition_aglomerat => 'Aglomerat';

  @override
  String get trail_condition_liniste => 'Liniște';

  @override
  String trail_condition_at_km(String label, String km) {
    return '$label la km $km';
  }

  @override
  String get ascents_title => 'Jurnalul urcărilor';

  @override
  String ascents_count(num n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n de urcări',
      few: '$n urcări',
      one: '1 urcare',
    );
    return '$_temp0';
  }

  @override
  String ascents_my_best(String peak) {
    return 'Cel mai bun timp al tău până la $peak';
  }

  @override
  String ascents_faster(int min) {
    return 'cu $min min mai repede decât data trecută';
  }

  @override
  String ascents_rank(int rank, int total) {
    return '#$rank din $total';
  }

  @override
  String get ascents_month => 'Luna asta';

  @override
  String get ascents_all => 'Tot timpul';

  @override
  String get ascents_friends => 'Prieteni';

  @override
  String get ascents_you => 'Tu';

  @override
  String ascents_rules(String peak) {
    return 'Contează doar turele înregistrate cu GPS, de la start până pe $peak. Pauzele nu se scad.';
  }

  @override
  String get ascents_see_all => 'Vezi tot jurnalul';

  @override
  String get ascents_peak_fallback => 'vârf';

  @override
  String salvamont_base_title(String name) {
    return 'Salvamont $name';
  }

  @override
  String salvamont_distance_only(String distance) {
    return 'la $distance de traseu';
  }

  @override
  String get salvamont_signal_good => 'semnal bun pe tot traseul';

  @override
  String get salvamont_signal_unknown =>
      'Semnal: nu știm (lipsesc datele de teren)';

  @override
  String get salvamont_call_short => 'Sună · 0725 826 668';

  @override
  String get trail_photos_title => 'Poze de pe traseu';

  @override
  String trail_photos_all(int n) {
    return 'Toate $n';
  }

  @override
  String get reviews_title => 'Recenzii';

  @override
  String reviews_summary(String reviews, num tours) {
    String _temp0 = intl.Intl.pluralLogic(
      tours,
      locale: localeName,
      other: '$tours de ture făcute',
      few: '$tours ture făcute',
      one: '1 tură făcută',
    );
    return '$reviews · $_temp0';
  }

  @override
  String reviews_stars_semantics(String x) {
    return '$x din 5 stele';
  }

  @override
  String get reviews_write => 'Scrie o recenzie';

  @override
  String get reviews_see_all => 'Vezi toate';

  @override
  String get review_thanks => 'Mulțumim!';

  @override
  String get review_queued => 'Recenzie salvată. Se trimite când ai semnal.';

  @override
  String get review_rating_q => 'Ce notă îi dai traseului?';

  @override
  String get review_today_q => 'Cum a fost azi?';

  @override
  String get review_tip_hint => 'Un sfat pentru cei care vin după tine';

  @override
  String get trail_action_offline => 'Descarcă pentru offline';

  @override
  String get trail_action_start => 'Pornește';

  @override
  String get trail_action_group => 'Mergi cu prietenii';

  @override
  String get trail_action_share => 'Trimite';

  @override
  String get trail_action_save => 'Salvează';

  @override
  String get trail_action_back => 'Înapoi';

  @override
  String get share_private_confirm => 'Oricine are linkul poate vedea traseul.';

  @override
  String get offline_map_missing =>
      'Harta din jur nu e pe telefon. Descarc-o din Salvate.';

  @override
  String nav_exit_so_far(String distance, String time, String gain) {
    return 'Până acum ai mers $distance în $time și ai urcat $gain.';
  }

  @override
  String get stat_distance => 'distanță';

  @override
  String get stat_time => 'timp';

  @override
  String get stat_climb => 'urcare';

  @override
  String get stat_meters_climbed => 'metri urcați';

  @override
  String get tour_done_congrats => 'Felicitări!';

  @override
  String get tour_done_finished => 'Ai terminat tura';

  @override
  String tour_done_peak(String peak, int ele) {
    return 'Ai urcat pe $peak · $ele m';
  }

  @override
  String get tour_done_photos_title => 'Pozele tale de pe traseu';

  @override
  String tour_done_photos_found(int n) {
    return 'am găsit $n';
  }

  @override
  String get tour_done_add_photos => 'Adaugă poze';

  @override
  String get tour_done_photos_note =>
      'Le alegem după ora și locul turei. Locația exactă din poze nu se publică.';

  @override
  String get tour_done_publish => 'Publică în comunitate';

  @override
  String get tour_done_keep_private => 'Doar salvează pentru mine';

  @override
  String get tour_done_queued => 'Salvat. Se trimite când ai semnal.';

  @override
  String marking_label(String shape, String color) {
    String _temp0 = intl.Intl.selectLogic(color, {
      'red': 'Bandă roșie',
      'yellow': 'Bandă galbenă',
      'blue': 'Bandă albastră',
      'green': 'Bandă verde',
      'black': 'Bandă neagră',
      'orange': 'Bandă portocalie',
      'white': 'Bandă albă',
      'other': 'Bandă',
    });
    String _temp1 = intl.Intl.selectLogic(color, {
      'red': 'Cruce roșie',
      'yellow': 'Cruce galbenă',
      'blue': 'Cruce albastră',
      'green': 'Cruce verde',
      'black': 'Cruce neagră',
      'orange': 'Cruce portocalie',
      'white': 'Cruce albă',
      'other': 'Cruce',
    });
    String _temp2 = intl.Intl.selectLogic(color, {
      'red': 'Triunghi roșu',
      'yellow': 'Triunghi galben',
      'blue': 'Triunghi albastru',
      'green': 'Triunghi verde',
      'black': 'Triunghi negru',
      'orange': 'Triunghi portocaliu',
      'white': 'Triunghi alb',
      'other': 'Triunghi',
    });
    String _temp3 = intl.Intl.selectLogic(color, {
      'red': 'Punct roșu',
      'yellow': 'Punct galben',
      'blue': 'Punct albastru',
      'green': 'Punct verde',
      'black': 'Punct negru',
      'orange': 'Punct portocaliu',
      'white': 'Punct alb',
      'other': 'Punct',
    });
    String _temp4 = intl.Intl.selectLogic(shape, {
      'band': '$_temp0',
      'cross': '$_temp1',
      'triangle': '$_temp2',
      'dot': '$_temp3',
      'other': 'Marcaj',
    });
    return '$_temp4';
  }

  @override
  String marking_follow(String shape, String color) {
    String _temp0 = intl.Intl.selectLogic(color, {
      'red': 'Ține banda roșie',
      'yellow': 'Ține banda galbenă',
      'blue': 'Ține banda albastră',
      'green': 'Ține banda verde',
      'black': 'Ține banda neagră',
      'orange': 'Ține banda portocalie',
      'white': 'Ține banda albă',
      'other': 'Ține banda',
    });
    String _temp1 = intl.Intl.selectLogic(color, {
      'red': 'Ține crucea roșie',
      'yellow': 'Ține crucea galbenă',
      'blue': 'Ține crucea albastră',
      'green': 'Ține crucea verde',
      'black': 'Ține crucea neagră',
      'orange': 'Ține crucea portocalie',
      'white': 'Ține crucea albă',
      'other': 'Ține crucea',
    });
    String _temp2 = intl.Intl.selectLogic(color, {
      'red': 'Ține triunghiul roșu',
      'yellow': 'Ține triunghiul galben',
      'blue': 'Ține triunghiul albastru',
      'green': 'Ține triunghiul verde',
      'black': 'Ține triunghiul negru',
      'orange': 'Ține triunghiul portocaliu',
      'white': 'Ține triunghiul alb',
      'other': 'Ține triunghiul',
    });
    String _temp3 = intl.Intl.selectLogic(color, {
      'red': 'Ține punctul roșu',
      'yellow': 'Ține punctul galben',
      'blue': 'Ține punctul albastru',
      'green': 'Ține punctul verde',
      'black': 'Ține punctul negru',
      'orange': 'Ține punctul portocaliu',
      'white': 'Ține punctul alb',
      'other': 'Ține punctul',
    });
    String _temp4 = intl.Intl.selectLogic(shape, {
      'band': '$_temp0',
      'cross': '$_temp1',
      'triangle': '$_temp2',
      'dot': '$_temp3',
      'other': 'Ține marcajul',
    });
    return '$_temp4';
  }

  @override
  String get sos_screen_title => 'Ai nevoie de ajutor?';

  @override
  String get sos_no_signal => 'Fără semnal';

  @override
  String sos_no_signal_for(int minutes) {
    return 'Fără semnal de $minutes min';
  }

  @override
  String get sos_you_are_here => 'Ești aici';

  @override
  String sos_near_place_alt(String place, String ele) {
    return 'lângă $place · $ele m altitudine';
  }

  @override
  String get sos_copy_coords => 'Copiază coordonatele';

  @override
  String get sos_copied => 'Copiat';

  @override
  String get sos_more_formats => 'Alte formate';

  @override
  String get sos_reason_title => 'Ce s-a întâmplat?';

  @override
  String get sos_reason_lost => 'M-am rătăcit';

  @override
  String get sos_reason_injury => 'M-am accidentat';

  @override
  String get sos_reason_exhaustion => 'Nu mai pot sau n-am apă';

  @override
  String get sos_reason_other => 'Altceva';

  @override
  String get sos_add_details => 'Adaugă câteva cuvinte';

  @override
  String get sos_alert_nearby_body =>
      'Mesajul sare din telefon în telefon prin Bluetooth, până ajunge la cineva cu semnal.';

  @override
  String sos_nearby_phones(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count de telefoane cu aplicația în apropiere.',
      few: '$count telefoane cu aplicația în apropiere.',
      one: 'Un telefon cu aplicația în apropiere.',
    );
    return '$_temp0';
  }

  @override
  String get sos_signal_title => 'Unde prinzi semnal';

  @override
  String sos_signal_climb(int meters, String direction) {
    return 'Urcă $meters m spre $direction';
  }

  @override
  String sos_signal_walk(int meters, String direction) {
    return 'Mergi $meters m spre $direction';
  }

  @override
  String sos_signal_detail(String distance, int minutes) {
    return '$distance · cam $minutes min';
  }

  @override
  String get sos_signal_on_trail => 'pe traseu';

  @override
  String sos_signal_towers(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count de relee GSM vizibile de acolo',
      few: '$count relee GSM vizibile de acolo',
      one: '1 releu GSM vizibil de acolo',
    );
    return '$_temp0';
  }

  @override
  String get sos_signal_here => 'Aici ar trebui să ai semnal pentru 112.';

  @override
  String get sos_signal_go => 'Du-mă acolo';

  @override
  String get compass_n => 'nord';

  @override
  String get compass_ne => 'nord-est';

  @override
  String get compass_e => 'est';

  @override
  String get compass_se => 'sud-est';

  @override
  String get compass_s => 'sud';

  @override
  String get compass_sw => 'sud-vest';

  @override
  String get compass_w => 'vest';

  @override
  String get compass_nw => 'nord-vest';

  @override
  String get sos_footer =>
      '112 funcționează și prin rețeaua altui operator. Dacă nu poți vorbi: SMS la 113 (numai dacă numărul tău e înregistrat la 113).';

  @override
  String get sos_responder_coming => 'Vin să ajut';

  @override
  String get sos_responder_cancel => 'Anulează';

  @override
  String get sos_sms_coords_btn => 'SMS Coordonate';

  @override
  String get sos_sms_113_btn => 'SMS 113';

  @override
  String get sos_salvamont_label => 'Salvamont';

  @override
  String nav_hikers_on_trail(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Încă $count de drumeți pe traseu acum',
      few: 'Încă $count drumeți pe traseu acum',
      one: 'Încă un drumeț pe traseu acum',
    );
    return '$_temp0';
  }

  @override
  String get nav_report_semantics => 'Raportează ceva pe traseu';

  @override
  String nav_group_semantics(int count) {
    return 'Grupul tău, $count persoane';
  }

  @override
  String off_trail_body_side(int meters, String side) {
    String _temp0 = intl.Intl.selectLogic(side, {
      'left': 'stânga ta',
      'right': 'dreapta ta',
      'other': 'apropierea ta',
    });
    return 'Traseul e la $meters m, în $_temp0';
  }

  @override
  String get off_trail_how_back => 'Cum te întorci?';

  @override
  String get off_trail_opt_back => 'Pe unde ai venit';

  @override
  String get off_trail_opt_short => 'Cel mai scurt';

  @override
  String get off_trail_opt_flat => 'Fără urcare';

  @override
  String get off_trail_safest => 'cel mai sigur';

  @override
  String off_trail_back_desc(String distance, int minutes) {
    return '$distance · $minutes min · pe urma ta, teren deja călcat';
  }

  @override
  String off_trail_terrain_desc(
    String distance,
    int minutes,
    int ascent,
    int slope,
  ) {
    return '$distance · $minutes min · +$ascent m · pantă până la $slope°';
  }

  @override
  String get off_trail_show_route => 'Arată-mi drumul';

  @override
  String get off_trail_snooze_sub => 'fără alerte 15 min';

  @override
  String get off_trail_snooze_cta => 'Știu, merg pe aici';

  @override
  String get off_trail_checkin_title => 'E totul bine?';

  @override
  String get off_trail_checkin_ok => 'Da, sunt bine';

  @override
  String get off_trail_checkin_help => 'Am nevoie de ajutor';

  @override
  String get group_intro =>
      'Vă vedeți unii pe alții pe hartă și primiți alertă dacă cineva rămâne în urmă.';

  @override
  String get group_your_code => 'Codul grupului tău';

  @override
  String get group_send_code => 'Trimite codul';

  @override
  String get group_show_qr => 'Arată cod QR';

  @override
  String group_members_title(int count) {
    return 'În grup ($count)';
  }

  @override
  String group_member_with_you(String distance) {
    return 'cu tine · $distance';
  }

  @override
  String group_member_ahead(String distance) {
    return 'în față · $distance';
  }

  @override
  String group_member_behind(String distance) {
    return 'rămas în urmă · $distance';
  }

  @override
  String get group_member_off_trail => 'a ieșit de pe traseu';

  @override
  String get group_join_label => 'Ai primit un cod?';

  @override
  String get group_join_hint => 'ex. K7P4 2X9M';

  @override
  String get group_join => 'Intră';

  @override
  String get group_ble_note =>
      'Funcționează și fără semnal, prin Bluetooth, cât timp sunteți la câteva sute de metri unii de alții.';

  @override
  String get group_create => 'Creează grup';

  @override
  String get group_leave => 'Ieși din grup';

  @override
  String get group_display_name => 'Numele tău în grup';

  @override
  String get group_family_link => 'Link pentru familie';

  @override
  String get group_family_link_body =>
      'Cei de acasă văd unde ești, fără cont și fără aplicație.';

  @override
  String get group_family_link_active => 'Linkul e activ';

  @override
  String get group_family_link_stop => 'Oprește linkul';

  @override
  String group_family_link_share(String url) {
    return 'Vezi unde sunt pe munte: $url';
  }

  @override
  String get group_family_link_offline =>
      'Linkul pentru familie merge doar cu semnal.';

  @override
  String get group_family_watching => 'Familia vede grupul';

  @override
  String group_alert_behind(String name, String distance) {
    return '$name a rămas în urmă · $distance';
  }

  @override
  String group_alert_off_trail(String name) {
    return '$name a ieșit de pe traseu';
  }

  @override
  String get group_plan_trail_label => 'Traseu / destinație';

  @override
  String get group_plan_trail_hint => 'ex. Masivul Piatra Mare';

  @override
  String get group_plan_tomorrow => 'Mâine 08:30';

  @override
  String get group_plan_saturday => 'Sâmbătă 08:00';

  @override
  String get group_plan_sunday => 'Duminică 08:30';

  @override
  String get group_plan_meeting_label => 'Loc de întâlnire';

  @override
  String get group_plan_meeting_hint => 'ex. Gara Predeal · intrare traseu';

  @override
  String get group_plan_attached_code => 'Cod grup atașat:';

  @override
  String get group_plan_copy => 'Copiază';

  @override
  String get group_plan_copied => 'Copiat';

  @override
  String get group_plan_send_invite => 'Trimite invitația';

  @override
  String get group_plan_invite_title => 'Invitație drumeție';

  @override
  String group_plan_when(String when) {
    return 'Când: $when';
  }

  @override
  String group_plan_meeting_prefix(String place) {
    return 'Întâlnire: $place';
  }

  @override
  String get group_code_invalid => 'Introdu un cod valid de 6 sau 8 caractere.';

  @override
  String get group_copy_code_tooltip => 'Copiază codul';

  @override
  String get group_share_code_tooltip => 'Trimite colegilor';

  @override
  String get group_qr_hint =>
      'Scanează codul QR de pe telefonul colegilor pentru intrare instant în grup (funcționează și offline prin Bluetooth).';

  @override
  String get group_you_label => 'Tu';

  @override
  String get group_hiker_default => 'Drumeț';

  @override
  String get approx_location_title => 'Locație aproximativă';

  @override
  String get approx_location_body =>
      'Locația e aproximativă. Pentru navigare ai nevoie de locația exactă.';

  @override
  String get approx_location_enable => 'Pornește locația exactă';

  @override
  String get approx_location_continue => 'Continuă oricum';

  @override
  String group_away(String distance) {
    return 'la $distance';
  }

  @override
  String get group_mode_ble => 'Grup prin Bluetooth · fără semnal';

  @override
  String get group_mode_online => 'Grup activ · Server + Bluetooth';

  @override
  String get report_title => 'Ce ai observat?';

  @override
  String get report_subtitle =>
      'Ceilalți îl văd pe hartă și primesc o alertă când se apropie.';

  @override
  String get report_kind_bear => 'Urs';

  @override
  String get report_kind_deer => 'Animale';

  @override
  String get report_kind_dogs => 'Câini de stână';

  @override
  String get report_kind_ice_mud => 'Gheață / noroi';

  @override
  String get report_kind_fallen_tree => 'Copac căzut';

  @override
  String get report_kind_snow => 'Zăpadă';

  @override
  String get report_kind_spring => 'Izvor';

  @override
  String get report_kind_viewpoint => 'Priveliște';

  @override
  String get report_kind_shelter => 'Adăpost';

  @override
  String get report_note_label => 'Câteva cuvinte (opțional)';

  @override
  String get report_note_hint => 'ex. urma proaspătă lângă izvor';

  @override
  String get report_pick_first => 'Alege ce ai văzut';

  @override
  String report_send(String kind) {
    return 'Trimite: $kind';
  }

  @override
  String get report_gallery => 'Alege din galerie';

  @override
  String get report_hold_hint =>
      'Locația din poze se șterge automat. Ține apăsat o iconiță ca să trimiți imediat.';

  @override
  String report_ahead_title(String kind) {
    return '$kind în față';
  }

  @override
  String report_ahead_meta(String distance, String ago, num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'confirmat de $count de drumeți',
      few: 'confirmat de $count drumeți',
      one: 'confirmat de 1 drumeț',
    );
    return 'la $distance · $ago · $_temp0';
  }

  @override
  String get report_still_there => 'Încă e acolo';

  @override
  String get report_gone => 'Nu mai e';

  @override
  String get report_spring_flowing => 'Curge apă';

  @override
  String get report_spring_dry => 'Secat';

  @override
  String get conditions_title => 'Starea traseului azi';

  @override
  String conditions_from(int count) {
    return 'de la $count drumeți';
  }

  @override
  String get conditions_mud => 'Noroi';

  @override
  String get conditions_tree => 'Copac căzut';

  @override
  String get conditions_snow => 'Zăpadă';

  @override
  String get conditions_water => 'Apă';

  @override
  String lock_nav_title(String instruction, String distance) {
    return '$instruction · $distance';
  }

  @override
  String lock_nav_text(String remaining, String eta, String sunset) {
    return '$remaining rămași · ajungi $eta · apus $sunset';
  }

  @override
  String lock_hazard_title(String kind, String distance) {
    return '$kind la $distance în față';
  }

  @override
  String get lock_finished_title => 'Felicitări, ai terminat tura!';

  @override
  String lock_finished_body(String distance, String duration) {
    return '$distance · $duration · atinge ca să adaugi poze și o notă.';
  }

  @override
  String get sos_banner_resolve => 'Am rezolvat / Anulează SOS';

  @override
  String get sos_banner_pending_retry =>
      'SOS în așteptare · se reîncearcă automat';

  @override
  String get sos_banner_offline_ble =>
      '📡 SOS fără semnal · trimis prin Bluetooth';

  @override
  String get sos_banner_active_zero =>
      'SOS Activ · Alertă trimisă drumeților pe 5 km (0 persoane confirmate încă)';

  @override
  String sos_banner_active_responders(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count persoane vin spre tine',
      few: '$count persoane vin spre tine',
      one: '1 persoană vine spre tine',
    );
    return 'SOS Activ · $_temp0';
  }

  @override
  String sos_banner_nearest_suffix(String base, String dist, int min) {
    return '$base · cel mai aproape la $dist (~$min min)';
  }

  @override
  String sos_banner_ble_acks(num count, String etaSuffix) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count de drumeți',
      few: '$count drumeți',
      one: '1 drumeț',
    );
    return '✓ Preluat prin Bluetooth de $_temp0$etaSuffix';
  }

  @override
  String get sos_banner_relayed_online =>
      '✓ Alertă ajunsă la server prin drumeț din apropiere';

  @override
  String get sos_banner_offline_info =>
      'Alerta se transmite automat către drumeții din apropiere și va fi trimisă online imediat ce apare semnal.';

  @override
  String get sos_banner_battery_tip =>
      '🔋 Economisire baterie fără semnal: pornește Modul Avion, păstrează Bluetooth și GPS active și blochează ecranul.';

  @override
  String get sos_responder_ble_header =>
      '🆘 Alertă SOS în apropiere · prin Bluetooth';

  @override
  String get sos_responder_online_header => '🆘 Ajutor solicitat în apropiere!';

  @override
  String sos_responder_hops(num hops) {
    String _temp0 = intl.Intl.pluralLogic(
      hops,
      locale: localeName,
      other: 'releu $hops de salturi',
      few: 'releu $hops salturi',
      one: 'releu 1 salt',
    );
    return '$_temp0';
  }

  @override
  String get sos_responder_ble_ack_sent =>
      'Rută de salvare offline activă pe hartă · confirmare trimisă prin Bluetooth';

  @override
  String sos_responder_dem_route(int count) {
    return 'Rută DEM A* activă pe hartă ($count salvatori)';
  }

  @override
  String sos_salvamont_ridge(String counties) {
    return 'Creastă $counties';
  }

  @override
  String sos_terrain_route_to(String name) {
    return 'Rută pe teren spre $name';
  }

  @override
  String get community_title => 'Comunitate';

  @override
  String get community_tab_friends => 'Prieteni';

  @override
  String get community_tab_nearby => 'Lângă mine';

  @override
  String get community_tab_country => 'Recente';

  @override
  String community_post_summit(String name, String peak) {
    return '$name a urcat pe $peak';
  }

  @override
  String community_post_hiked(String name, String trail) {
    return '$name a făcut tura $trail';
  }

  @override
  String community_post_added(String name, String trail) {
    return '$name a adăugat traseul $trail';
  }

  @override
  String community_post_list(String name, String list) {
    return '$name a făcut lista $list';
  }

  @override
  String community_bravo(int count) {
    return 'Bravo! · $count';
  }

  @override
  String community_comments(int count) {
    return 'Comentarii · $count';
  }

  @override
  String get community_want_too => 'Vreau și eu';

  @override
  String get community_saved_toast => 'Salvat. Îl găsești în Salvate.';

  @override
  String get community_friends_guest =>
      'Intră în cont ca să vezi turele prietenilor.';

  @override
  String get community_friends_empty => 'Încă nu urmărești pe nimeni.';

  @override
  String get community_friends_empty_action => 'Vezi turele de lângă tine';

  @override
  String get community_nearby_map_fallback => 'Arătăm ce e în jurul hărții.';

  @override
  String get community_empty => 'Nimic aici deocamdată.';

  @override
  String get community_stat_distance => 'Distanță';

  @override
  String get community_stat_ascent => 'Urcare';

  @override
  String get community_stat_time => 'Timp';

  @override
  String get account_needed_community =>
      'Creează un cont ca să vezi ce fac prietenii tăi și cine ți-a dat Bravo.';

  @override
  String get notifications_title => 'Notificări';

  @override
  String get notifications_empty => 'Nimic nou deocamdată.';

  @override
  String notif_trail_like(String user, String trail) {
    return '$user ți-a dat Bravo la $trail';
  }

  @override
  String notif_trail_comment(String user, String trail) {
    return '$user a scris la $trail';
  }

  @override
  String notif_new_follower(String user) {
    return '$user te urmărește acum';
  }

  @override
  String notif_trail_share(String user) {
    return '$user ți-a trimis un traseu';
  }

  @override
  String notif_list_share(String user) {
    return '$user ți-a trimis o listă';
  }

  @override
  String notif_summit_log_create(String user, String trail) {
    return '$user a făcut tura $trail';
  }

  @override
  String notif_mention(String user, String trail) {
    return '$user te-a pomenit la $trail';
  }

  @override
  String get me_guest_name => 'Fără cont';

  @override
  String me_friends(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count de prieteni',
      few: '$count prieteni',
      one: '1 prieten',
    );
    return '$_temp0';
  }

  @override
  String me_public_hikes(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count de ture publice',
      few: '$count ture publice',
      one: '1 tură publică',
    );
    return '$_temp0';
  }

  @override
  String me_year_title(int year) {
    return '$year pe munte';
  }

  @override
  String get me_year_hikes => 'ture';

  @override
  String get me_year_walked => 'pe jos';

  @override
  String get me_year_climbed => 'urcați';

  @override
  String get me_year_none => 'Încă nicio tură anul ăsta.';

  @override
  String me_everest_pct(int pct) {
    return 'Ai urcat $pct% dintr-un Everest.';
  }

  @override
  String me_everest(num whole, String frac) {
    String _temp0 = intl.Intl.pluralLogic(
      whole,
      locale: localeName,
      other: '$whole de Everesturi',
      few: '$whole Everesturi',
      one: 'un Everest',
    );
    String _temp1 = intl.Intl.selectLogic(frac, {
      'none': '',
      'third': ' și o treime',
      'half': ' și jumătate',
      'twothirds': ' și două treimi',
      'other': '',
    });
    return 'Ai urcat cât $_temp0$_temp1.';
  }

  @override
  String get me_massifs_title => 'Masivele mele';

  @override
  String me_massifs_count(int done, int total) {
    return '$done din $total';
  }

  @override
  String get me_month_title => 'O tură pe lună';

  @override
  String me_month_streak(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count de luni la rând',
      few: '$count luni la rând',
      one: 'O lună la rând',
      zero: 'Începe luna asta',
    );
    return '$_temp0';
  }

  @override
  String get me_journal_row => 'Jurnalul meu';

  @override
  String get me_journal_sub => 'Vârfuri, kilometri, harta turelor';

  @override
  String get me_packing_row => 'Ce iau cu mine';

  @override
  String get me_packing_sub => 'Listă scurtă după anotimp și durată';

  @override
  String get me_emergency_row => 'Contact de urgență';

  @override
  String get me_emergency_none => 'Nesetat';

  @override
  String get journal_map => 'Harta turelor mele';

  @override
  String get journal_km_year => 'Kilometri pe an';

  @override
  String get journal_peaks => 'Vârfuri urcate';

  @override
  String get journal_massifs => 'Masive';

  @override
  String get journal_empty =>
      'Încă n-ai nicio tură. Pornește una din Explorează.';

  @override
  String get journal_partial => 'Arătăm doar turele de pe telefon.';

  @override
  String get packing_title => 'Ce iau cu mine';

  @override
  String get packing_season => 'Anotimp';

  @override
  String get packing_summer => 'Vară';

  @override
  String get packing_shoulder => 'Primăvară sau toamnă';

  @override
  String get packing_winter => 'Iarnă';

  @override
  String get packing_duration => 'Cât stai';

  @override
  String get packing_hours => 'Câteva ore';

  @override
  String get packing_day => 'O zi întreagă';

  @override
  String get packing_days => 'Mai multe zile';

  @override
  String get packing_altitude => 'Cât de sus';

  @override
  String get packing_low => 'Sub 1 500 m';

  @override
  String get packing_mid => '1 500 – 2 000 m';

  @override
  String get packing_high => 'Peste 2 000 m';

  @override
  String get pack_water => 'Apă (cel puțin 1,5 l)';

  @override
  String get pack_food => 'Mâncare și ceva dulce';

  @override
  String get pack_phone => 'Telefon încărcat + baterie externă';

  @override
  String get pack_map => 'Harta descărcată offline';

  @override
  String get pack_firstaid => 'Trusă de prim ajutor';

  @override
  String get pack_whistle => 'Fluier';

  @override
  String get pack_headlamp => 'Frontală';

  @override
  String get pack_rain => 'Geacă de ploaie';

  @override
  String get pack_warm => 'Strat cald (polar)';

  @override
  String get pack_hat_gloves => 'Căciulă și mănuși';

  @override
  String get pack_sun => 'Ochelari de soare și cremă';

  @override
  String get pack_boots => 'Bocanci cu talpă bună';

  @override
  String get pack_poles => 'Bețe de drumeție';

  @override
  String get pack_crampons => 'Colțari sau grămpeți';

  @override
  String get pack_gaiters => 'Parazăpezi';

  @override
  String get pack_sleeping => 'Sac de dormit';

  @override
  String get pack_shelter => 'Cort sau rezervare la cabană';

  @override
  String get pack_purify => 'Pastile de purificat apa';

  @override
  String get pack_id_cash => 'Buletin + bani cash';

  @override
  String get pack_trash => 'Pungă pentru gunoi';

  @override
  String get packing_footer => 'Salvamont 0725 826 668';

  @override
  String get settings_section_account => 'Cont';

  @override
  String get settings_section_app => 'Hartă și aplicație';

  @override
  String get settings_section_about => 'Despre';

  @override
  String get salvamont_kind_refuge => 'Refugiu Salvamont (fără personal)';

  @override
  String get salvamont_kind_seasonal => 'Post Salvamont sezonier';

  @override
  String get salvamont_kind_base => 'Bază Salvamont 24/7';

  @override
  String get salvamont_from_trail => 'de traseu';

  @override
  String get salvamont_from_you => 'de tine';

  @override
  String get salvamont_route_to_base => 'Rută spre baza Salvamont';

  @override
  String get waze_photo_verified => 'Poză verificată la fața locului';

  @override
  String get waze_photo_exif_stripped => 'Poză fără locația ascunsă';

  @override
  String get waze_ago_now => 'chiar acum';

  @override
  String waze_ago_minutes(int minutes) {
    return 'acum $minutes min';
  }

  @override
  String waze_ago_hours(int hours) {
    return 'acum $hours h';
  }

  @override
  String waze_ago_days(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'acum $days de zile',
      few: 'acum $days zile',
      one: 'acum o zi',
    );
    return '$_temp0';
  }

  @override
  String get filter_train_accessible => 'Cu trenul (accesibil din gară)';

  @override
  String get sort_by => 'Ordonează';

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
  String get map_zoom_in_a11y => 'Mărește harta';

  @override
  String get map_zoom_out_a11y => 'Micșorează harta';

  @override
  String get chip_loop => 'Circuit';

  @override
  String get nav_finish_tour => 'Termină tura';

  @override
  String get trail_connections_title => 'Poți continua';

  @override
  String trail_connection_plain(String name) {
    return 'Poți continua cu $name';
  }

  @override
  String trail_connection_station(String name, String station) {
    return 'Leagă-l cu $name ca să ajungi la gara $station';
  }

  @override
  String trail_connection_gap(String distance) {
    return 'începe la $distance de capăt';
  }

  @override
  String photo_credit(String author, String license) {
    return 'Foto: $author · $license';
  }

  @override
  String get layers_zoom_hint =>
      'Straturile din satelit se văd bine doar de departe';

  @override
  String get layers_zoom_hint_action => 'Micșorează';

  @override
  String get sos_active_here => 'Ești aici';

  @override
  String sos_active_salvamont_national(String phone) {
    return 'Salvamont $phone';
  }

  @override
  String sos_active_nearest_base(String name, String phone) {
    return 'Cea mai apropiată bază: $name · $phone';
  }

  @override
  String trail_weather_ridge_now(String time, int wind, int gust) {
    return 'Vânt pe creastă la $time: $wind km/h, rafale $gust';
  }

  @override
  String trail_weather_ridge_later(String time, int wind) {
    return 'Mai tare la $time: $wind km/h';
  }

  @override
  String get steps_permission_reason =>
      'Ca să știm când stai pe loc și să nu sară poziția';

  @override
  String get steps_permission_allow => 'Permite';

  @override
  String group_rejoin_last(String code) {
    return 'Intră iar în grupul $code';
  }

  @override
  String get group_expired => 'Grupul ăsta s-a terminat. Fă unul nou.';

  @override
  String get group_offline_fallback =>
      'Nu e internet. Grupul merge doar prin Bluetooth, cu telefoanele aproape.';

  @override
  String group_member_last_seen(int minutes) {
    return 'văzut acum $minutes min';
  }

  @override
  String get group_waiting_network => 'Aștept semnal ca să reconectez grupul';

  @override
  String route_switch_title(String destination) {
    return 'Altă potecă spre $destination';
  }

  @override
  String route_switch_body(String extraKm, int extraMin) {
    return 'Cu $extraKm km și $extraMin min mai mult decât traseul ales';
  }

  @override
  String route_switch_body_shorter(String savedKm) {
    return 'Cu $savedKm km mai scurt decât traseul ales';
  }

  @override
  String get route_switch_accept => 'Da, schimb';

  @override
  String get route_switch_keep => 'Rămân pe al meu';

  @override
  String route_switch_offline(String destination) {
    return 'Pari pe altă potecă spre $destination. Oprim alertele?';
  }

  @override
  String get route_switch_offline_yes => 'Da';

  @override
  String get route_switch_offline_no => 'Nu';

  @override
  String get route_switch_destination_fallback => 'destinație';

  @override
  String incoming_sos_title(String name) {
    return '$name are nevoie de ajutor';
  }

  @override
  String get incoming_sos_someone => 'Cineva';

  @override
  String incoming_sos_distance(String distance) {
    return 'La $distance de tine';
  }

  @override
  String get incoming_sos_navigate => 'Du-mă la el';

  @override
  String get incoming_sos_coming => 'Vin';

  @override
  String get incoming_sos_seen => 'Am văzut';

  @override
  String incoming_sos_resolved(String name) {
    return '$name nu mai are nevoie de ajutor';
  }

  @override
  String get incoming_sos_coming_sent => 'I-am spus că vii';

  @override
  String get incoming_sos_coming_failed =>
      'Nu am putut trimite. Încearcă iar când ai semnal.';

  @override
  String get incoming_sos_channel_name => 'SOS de la alți drumeți';

  @override
  String get incoming_sos_channel_description =>
      'Sună când cineva de lângă tine cere ajutor';

  @override
  String get incoming_sos_fullscreen_reason =>
      'Ca alertele SOS să apară peste tot ecranul, chiar și cu telefonul blocat';

  @override
  String get incoming_sos_fullscreen_allow => 'Permite';

  @override
  String get crash_log_share => 'Trimite jurnalul de erori';

  @override
  String get compass_calibrate_hint =>
      'Calibrează busola: mișcă telefonul în formă de 8';

  @override
  String get nav_continue_session_title => 'Continui tura?';

  @override
  String get nav_continue_session_body => 'Aplicația s-a închis de două ori.';

  @override
  String get nav_continue_session_yes => 'Da, continui';

  @override
  String get nav_continue_session_no => 'Nu, închei tura';

  @override
  String get nav_safe_start_banner =>
      'Aplicația s-a închis de două ori. Am pornit-o fără urmărirea hărții. Apasă săgeata ca s-o pornești.';

  @override
  String get nav_minimize_map => 'Hartă';

  @override
  String nav_mini_bar(String trail, String km) {
    return 'În tură · $trail · $km km';
  }

  @override
  String nav_mini_bar_recording(String km) {
    return 'Înregistrezi · $km km';
  }

  @override
  String get nav_mini_bar_return => 'Înapoi la tură';

  @override
  String get trail_switch_to_this => 'Schimbă pe traseul ăsta';

  @override
  String get trail_switch_confirm_title => 'Schimbi traseul?';

  @override
  String get trail_switch_confirm_body =>
      'Ce ai mers până acum rămâne salvat. Te ducem pe cel mai scurt drum până la noul traseu.';

  @override
  String get trail_switch_confirm_yes => 'Schimbă';

  @override
  String get trail_switch_confirm_no => 'Rămân pe al meu';

  @override
  String trail_switch_too_far(String km) {
    return 'Traseul ăsta e la $km km de tine. Pornește-l când ești mai aproape.';
  }

  @override
  String get trail_switch_no_position =>
      'Încă așteptăm poziția GPS. Încearcă din nou imediat.';

  @override
  String get trail_switch_straight_line =>
      'N-am găsit drum: îți arătăm linia dreaptă până la traseu. Ai grijă pe unde calci.';

  @override
  String get trail_switch_failed => 'N-am putut schimba traseul.';

  @override
  String get trail_switch_approach => 'Mergi până la traseu';

  @override
  String get peak_finder_title => 'Ce vârf văd în față?';

  @override
  String peak_finder_on_peak(String name, int ele) {
    return 'Ești pe $name ($ele m)';
  }

  @override
  String get peak_finder_show_on_map => 'Pe hartă';

  @override
  String get peak_unverified => 'neverificat';

  @override
  String gpsWarmupBanner(int count, int total) {
    return 'Calibrăm semnalul GPS ($count/$total)…';
  }

  @override
  String get gpsHealthBatteryWarningTitle =>
      'Mod economisire activ — GPS poate fi întrerupt';

  @override
  String get gpsHealthBatteryWarningBody =>
      'Exclude hiiko din optimizarea bateriei ca să nu pierzi track-ul în buzunar.';

  @override
  String get gpsHealthFixBatteryButton => 'Permite rulare fără limite';

  @override
  String gpsHealthOldLocationBanner(int seconds) {
    return 'Semnal GPS înghețat de ${seconds}s — încercăm repornirea…';
  }

  @override
  String gpsHealthExcursionBanner(int accuracy) {
    return 'Precizie GPS slabă ($accuracy m) — ține telefonul mai sus în rucsac';
  }

  @override
  String get gpsHealthRestartedToast =>
      'Am repornit receptoarele GPS pentru a recupera semnalul.';

  @override
  String get gpsHealthManualRecoveryHint =>
      'Semnalul nu răspunde automat. Verifică GPS-ul și bateria telefonului.';

  @override
  String get cropTrackTitle => 'Taie capetele traseului';

  @override
  String cropTrackVehicleBanner(int minutes) {
    return 'Pare că ai plecat cu mașina ultimele $minutes min. Tăiem porțiunea?';
  }

  @override
  String get cropTrackTrimAction => 'Taie automat';

  @override
  String get cropTrackStartLabel => 'Start';

  @override
  String get cropTrackEndLabel => 'Final';

  @override
  String get cropTrackApplyButton => 'Aplică tăierea';

  @override
  String get sunModeToggleLabel => 'Mod Soare (contrast maxim)';

  @override
  String get trailStickyStartNav => 'Pornește navigarea';

  @override
  String get trailStickyDownload => 'Descarcă offline';

  @override
  String get trailStickyDownloaded => 'Salvat offline';

  @override
  String get trailTodayConditionsTitle => 'Astăzi pe traseu';

  @override
  String get trailTodayNoReports =>
      'Nicio raportare recentă. Fii primul care anunță starea potecii.';

  @override
  String get hudHoldToFinishHint => 'Ține apăsat 1.5s pentru a opri';

  @override
  String get hudHoldToFinishAccessibilityHint => 'Activare confirmare clasică';

  @override
  String get gpsDiagnosticsTitle => 'Stare senzor GPS & Barometru';

  @override
  String get gpsDiagnosticsAccuracy => 'Acuratețe orizontală / verticală';

  @override
  String get gpsDiagnosticsBatteryOpt => 'Optimizare baterie';

  @override
  String get gpsDiagnosticsRecoveryCount => 'Reporniri automate';

  @override
  String mapLayersMaxOverlaysToast(int max) {
    return 'Poți activa maxim $max straturi suplimentare simultan.';
  }

  @override
  String get mapLayersLegendTitle => 'Legendă rapidă';

  @override
  String get surfaceBreakdownTitle => 'Suprafață estimată';

  @override
  String get surfaceTrail => 'Potecă';

  @override
  String get surfaceForestRoad => 'Drum forestier';

  @override
  String get surfaceAsphalt => 'Asfalt';

  @override
  String get surfaceRock => 'Stâncă / grohotiș';

  @override
  String get exploreClearAllFilters => 'Șterge filtrele';

  @override
  String exploreShowResultsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Arată $count de trasee',
      few: 'Arată $count trasee',
      one: 'Arată 1 traseu',
    );
    return '$_temp0';
  }

  @override
  String get voiceCoachToggleLabel => 'Ghidaj vocal offline';

  @override
  String get voiceCoachTestButton => 'Testează vocea';

  @override
  String get voiceCoachMarkingsToggle => 'Anunță marcajul turistic';

  @override
  String get verifiedCompletionBadge => 'Parcurs verificat GPS';

  @override
  String verifiedReviewBadge(num pct) {
    return 'Recenzie verificată ($pct%)';
  }

  @override
  String matchedTrailBanner(String trailName, num pct) {
    return 'Traseu potrivit automat: $trailName ($pct%)';
  }

  @override
  String get airplaneTipBannerTitle => 'Sfat montan: economisește 40% baterie';

  @override
  String get airplaneTipBannerBody =>
      'Fără semnal, Modul Avion oprește căutarea inutilă de rețea. GPS-ul și harta offline merg mai departe.';

  @override
  String get liveCheckInExtend30m => '+30 min ETA';

  @override
  String get liveCheckInExtendedToast =>
      'Am anunțat contactele că mai durează ~30 min.';

  @override
  String massifPackDownloadButton(num sizeMb) {
    return 'Descarcă masivul ($sizeMb MB)';
  }

  @override
  String get massifPackReadyBadge => 'Masiv complet offline';

  @override
  String get wifiAutoDownloadSavedToggle =>
      'Descarcă automat Favorite pe Wi-Fi';

  @override
  String peakFinderCalibrationSaved(String deg) {
    return 'Calibrare busolă salvată ($deg°)';
  }

  @override
  String get peakFinderExportPanorama => 'Salvează panoramă etichetată';

  @override
  String get tripAssistantEntryTitle => 'Găsește-mi traseul';

  @override
  String get tripAssistantTitle => 'Asistent de tură';

  @override
  String get tripAssistantRunButton => 'Recomandă trasee';

  @override
  String tripAssistantSafetyBadge(String status) {
    return 'Întoarcere pe lumină: $status';
  }

  @override
  String routeIntelligenceGradeWarning(num pct, Object segmentKm) {
    return 'Pantă medie abruptă ($pct%) pe $segmentKm km';
  }

  @override
  String get routeIntelligenceExposureNote =>
      'Expunere ridicată pe creastă fără copaci';

  @override
  String get flyoverStartButton => 'Tur 3D (15s)';

  @override
  String get flyoverStopButton => 'Oprește turul';

  @override
  String get activityHeatmapTitle => 'Harta mea de drumeții';

  @override
  String carpathianPassportTitle(num done) {
    return 'Pașaport Carpați ($done/32)';
  }

  @override
  String get hikeRecapShareButton => 'Exportă card recap';

  @override
  String get caloriesEstimatedLabel => 'Consum estimat';

  @override
  String get exportWatchGpxButton => 'Trimite GPX pe ceas';

  @override
  String get healthSyncConnectTitle => 'Health Connect / Apple Health';

  @override
  String get plannerTabAnchors => 'Puncte';

  @override
  String get plannerTabElevation => 'Altitudine';

  @override
  String get plannerTabSettings => 'Profil și ritm';

  @override
  String get plannerFitnessLabel => 'Ritmul tău';

  @override
  String get plannerFitnessRelaxed => 'Relaxat';

  @override
  String get plannerFitnessSteady => 'Constant';

  @override
  String get plannerFitnessModerate => 'Moderat';

  @override
  String get plannerFitnessFast => 'Alert';

  @override
  String get plannerFitnessVeryFast => 'Sportiv';

  @override
  String get plannerMaxSacLabel => 'Limită dificultate montană (SAC)';

  @override
  String get plannerAvoidSteepLabel => 'Evită pantele foarte abrupte';

  @override
  String get plannerWaytypeBreakdownTitle => 'Tipuri de drum';

  @override
  String plannerDifficultyDualBadge(String fitness, String tech) {
    return 'Efort $fitness · Tehnic $tech';
  }

  @override
  String get plannerOffGridTitle => 'Punctul nu este pe o potecă marcată';

  @override
  String get plannerOffGridBody => 'Cum vrei să legăm acest segment?';

  @override
  String get plannerOffGridRouteNearest => 'Pe poteca cea mai apropiată';

  @override
  String get plannerOffGridContinueDirect => 'Continuă direct (off-grid)';

  @override
  String get plannerOffGridMoveAnchor => 'Mută punctul';

  @override
  String get plannerOffGridRetry => 'Încearcă din nou';

  @override
  String get plannerOffGridRetryingToast => 'Recalculăm segmentul…';

  @override
  String get navWrongDirectionTitle => 'Mergi în sens invers față de traseu';

  @override
  String navWrongDirectionBody(int meters) {
    return 'Ai mers $meters m înapoi. Vrei să inversăm navigația?';
  }

  @override
  String get navWrongDirectionReverseAction => 'Inversează';

  @override
  String get navWrongDirectionKeepAction => 'Păstrează';

  @override
  String get navWrongDirectionReversedToast => 'Am inversat sensul traseului.';

  @override
  String get plannerCloseLoopAction => 'Închide bucla';

  @override
  String get plannerOutAndBackAction => 'Dus-întors';

  @override
  String plannerAlertBannerTitle(int count) {
    return 'Atenționări pe traseu ($count)';
  }

  @override
  String plannerAlertNoWater(String km) {
    return 'Fără sursă de apă cunoscută pe $km km';
  }

  @override
  String get plannerPoiFilterAll => 'Toate';

  @override
  String get plannerPoiHutRefuge => 'Cabane & refugii';

  @override
  String get plannerPoiWater => 'Izvoare';

  @override
  String get plannerPoiTrainBus => 'Tren & autobuz';

  @override
  String get plannerPoiParking => 'Parcări';

  @override
  String get plannerPoiSalvamont => 'Salvamont';

  @override
  String get plannerPoiIncludeOnRoute => 'Include în traseu';

  @override
  String plannerPoiAddedToast(String name) {
    return 'Am adăugat „$name” în traseu.';
  }

  @override
  String get multiDayOpenPlannerButton => 'Împarte pe zile';

  @override
  String get multiDayTitle => 'Itinerariu pe zile';

  @override
  String multiDayDaysLabel(int days) {
    return 'Număr de zile: $days';
  }

  @override
  String multiDayHoursPerDayLabel(String hours) {
    return 'Ore pe zi: $hours h';
  }

  @override
  String get multiDaySnapToHutsLabel => 'Oprește la cabane sau refugii';

  @override
  String multiDayDayTab(int day) {
    return 'Ziua $day';
  }

  @override
  String get multiDaySummaryTab => 'Sumar';

  @override
  String multiDayClimbWarning(int gainM) {
    return 'Zi solicitantă: peste $gainM m D+';
  }

  @override
  String multiDaySunsetWarning(String time) {
    return 'Risc de întuneric după apusul local ($time)';
  }

  @override
  String get multiDayExportBundleButton => 'Salvează etapele (GPX)';

  @override
  String get routeWeatherTitle => 'Vremea pe traseu';

  @override
  String get routeWeatherOfflineFallback =>
      'Fără semnal: afișăm altitudinea și orele estimate până la apus.';

  @override
  String get routeWeatherCheckpointStart => 'Start';

  @override
  String get routeWeatherCheckpointMid => 'Mijloc';

  @override
  String get routeWeatherCheckpointPeak => 'Altitudine max.';

  @override
  String get routeWeatherCheckpointFinish => 'Final';

  @override
  String get trailHighlightsTitle => 'Repere din teren';

  @override
  String get trailHighlightsEmpty =>
      'Niciun reper încă. Adaugă un sfat util la finalul turei.';

  @override
  String get trailHighlightsAddTipButton => 'Adaugă sfat';

  @override
  String get trailHighlightTipHint =>
      'Sfaturi despre potecă, apă, pasaje expuse…';

  @override
  String get trailHighlightTipTooShort =>
      'Scrie cel puțin 4 cuvinte ca sfatul să fie util.';

  @override
  String trailHighlightHelpfulCount(int count) {
    return 'Util ($count)';
  }

  @override
  String get trailHighlightGpsVerifiedLabel => 'Verificat GPS din teren';

  @override
  String get trailHighlightPrivateLandWarning =>
      'Atenție: zonă cu acces restricționat sau teren privat.';

  @override
  String get trailViewTitle => 'Poze din teren (Trail View)';

  @override
  String get trailViewFilterSeasonAll => 'Toate sezoanele';

  @override
  String get trailViewFilterSpring => 'Primăvară';

  @override
  String get trailViewFilterSummer => 'Vară';

  @override
  String get trailViewFilterAutumn => 'Toamnă';

  @override
  String get trailViewFilterWinter => 'Iarnă';

  @override
  String get trailViewReportTitle => 'Raportează fotografia';

  @override
  String get trailViewReportOutdated => 'Nu mai reflectă terenul actual';

  @override
  String get trailViewReportWrongPosition => 'Poziție greșită pe hartă';

  @override
  String get trailViewReportAccessBlocked =>
      'Acces interzis sau proprietate privată';

  @override
  String get postTourHighlightsTitle => 'Propune repere din fotografiile tale';

  @override
  String postTourHighlightsSubtitle(int count) {
    return 'Am găsit $count poze realizate chiar pe potecă.';
  }

  @override
  String get postTourHighlightsPublishButton => 'Publică reperele selectate';

  @override
  String get postTourPinHighlightButton => 'Marchează reper';

  @override
  String get seasonalityTitle => 'Sezonalitate recomandată';

  @override
  String seasonalityBestMonthsLabel(String months) {
    return 'Luni optime: $months';
  }

  @override
  String get seasonalityWinterAdvisory =>
      'Peste 1.800 m: iarna necesită colțari, piolet și verificare avalanșă.';

  @override
  String get navScreenTimeoutTitle => 'Comportament ecran în navigare';

  @override
  String get navScreenTimeoutKeepOn => 'Mereu aprins';

  @override
  String get navScreenTimeoutSystem => 'Setarea telefonului';

  @override
  String get navScreenTimeoutWakeForTurns => 'Aprinde doar înainte de viraje';

  @override
  String get navScreenTimeoutWakeShort => 'Wake viraje';

  @override
  String get navClimbsTitle => 'Urcări pe traseu';

  @override
  String get navClimbsAutoSwitchLabel => 'Deschide automat la urcări';

  @override
  String get navClimbsAutoSwitchOff => 'Oprit';

  @override
  String get navClimbsAutoSwitchClimbs => 'Doar urcări';

  @override
  String get navClimbsAutoSwitchBoth => 'Urcări și coborâri';

  @override
  String navClimbsPositionLabel(int current, int total) {
    return 'Urcarea $current din $total';
  }

  @override
  String navClimbsRemainingAscent(int meters) {
    return 'Rămas de urcat: +$meters m';
  }

  @override
  String get navClimbsUpcomingWaypoints => 'Puncte următoare';

  @override
  String get returnToStartReminderTitle =>
      'Ai ajuns înapoi la punctul de start';

  @override
  String get returnToStartReminderBody =>
      'Ești oprit de câteva minute lângă start. Încheiem înregistrarea?';

  @override
  String get returnToStartStopNowAction => 'Finalizează tura';

  @override
  String get returnToStartKeepGoingAction => 'Continuă';

  @override
  String get offlineProfileTitle => 'Ce includem în descărcările offline';

  @override
  String get offlineProfileIncludeDem => 'Relief DEM & pante (~18 MB/regiune)';

  @override
  String get offlineProfileIncludePhotos => 'Poze Trail View & repere';

  @override
  String get offlineProfileIncludeHighlights =>
      'Sfaturi & repere text din teren';

  @override
  String offlineDeltaUpdateAllButton(int count, String sizeMb) {
    return 'Actualizează $count regiuni ($sizeMb MB)';
  }

  @override
  String get offlineDeltaUpToDateBadge => 'Hărțile offline sunt la zi';

  @override
  String get mapDropPinTrailsNearbyAction => 'Trasee care pornesc de aici';

  @override
  String mapDropPinNearbySheetTitle(String km) {
    return 'Trasee pe o rază de $km km';
  }

  @override
  String get mapDropPinTrainBadge => 'Gară CFR aproape';

  @override
  String get mapDropPinEmpty =>
      'Niciun traseu salvat în rază. Încearcă la 15 km sau planifică unul nou.';

  @override
  String get postTourHighlightTitleLabel => 'Titlu';

  @override
  String get winterSportModeLabel => 'Tip activitate';

  @override
  String get winterSportHiking => 'Drumeție';

  @override
  String get winterSportSkiTouring => 'Schi de tură';

  @override
  String get winterSportAlpineSki => 'Schi alpin';

  @override
  String get winterSportSnowboard => 'Snowboard';

  @override
  String get winterSportSnowshoe => 'Rachete de zăpadă';

  @override
  String winterStatsRunsCount(int count) {
    return '$count coborâri';
  }

  @override
  String winterStatsDescentM(int meters) {
    return '-$meters m D-';
  }

  @override
  String winterStatsTopSpeed(String kmh) {
    return 'Viteză max. $kmh km/h';
  }

  @override
  String get winterLiftAutoDetectTip =>
      'Nu pune pauză pe telescaun — detectăm instalația automat.';

  @override
  String get timelineEditorTitle => 'Editor segmente tură';

  @override
  String get timelineEditorSplitAction => 'Împarte segmentul';

  @override
  String get timelineEditorRemoveSegment => 'Elimină porțiunea';

  @override
  String get timelineEditorReclassifyAction => 'Schimbă tipul';

  @override
  String timelineEditorVehicleBanner(int minutes) {
    return 'Am detectat $minutes min cu mașina — le poți elimina din statistici.';
  }

  @override
  String get timelineEditorSegHike => 'Urcare / mers';

  @override
  String get timelineEditorSegSkiRun => 'Coborâre schi';

  @override
  String get timelineEditorSegLift => 'Telescaun / telegondolă';

  @override
  String get timelineEditorSegPause => 'Pauză';

  @override
  String get timelineEditorSegVehicle => 'Drum auto';

  @override
  String get driveAwayReminderTitle => 'Ai plecat cu mașina?';

  @override
  String get driveAwayReminderBody =>
      'Pare că ești pe șosea. Oprește înregistrarea ca să nu strici statisticile.';

  @override
  String get rideVerdictTitle => 'Cum se parcurge azi';

  @override
  String get rideVerdictVoteAction => 'Spune cum e zăpada';

  @override
  String rideVerdictVotesCount(int count) {
    return '$count raportări recente';
  }

  @override
  String get rideVerdictNotEnoughData =>
      'Prea puține date încă — afișăm estimarea meteo.';

  @override
  String get rideVerdictFirmnessPowder => 'Pulver / afânată';

  @override
  String get rideVerdictFirmnessPacked => 'Bătătorită';

  @override
  String get rideVerdictFirmnessGranular => 'Granulară / transformată';

  @override
  String get rideVerdictFirmnessIcy => 'Înghețată / sticlă';

  @override
  String get rideVerdictFirmnessWet => 'Umedă / grea';

  @override
  String get rideVerdictCramponsAdvisory =>
      'Recomandat: colțari sau gheare pe porțiunile înclinate.';

  @override
  String get rideVerdictOvernightFreezeAlert =>
      'Îngheț la noapte: dimineața devreme risc ridicat de gheață.';

  @override
  String get rideVerdictWindHoldRisk =>
      'Vânt puternic pe creastă — posibile opriri la instalații.';

  @override
  String get dayPeriodTitle => 'Ferestre meteo pe ore';

  @override
  String get dayPeriodOvernight => 'Noapte (16–06)';

  @override
  String get dayPeriodMorning => 'Dimineață (06–10)';

  @override
  String get dayPeriodMidday => 'Prânz (10–13)';

  @override
  String get dayPeriodAfternoon => 'După-amiază (13–16)';

  @override
  String dayPeriodSnowPrecip(int prob, String precip) {
    return '$prob% · $precip zăpadă';
  }

  @override
  String get avalancheExposureTitle => 'Pante peste 30°';

  @override
  String avalancheExposureSteepSummary(int meters, int deg) {
    return '$meters m pe pante >= 30° (max $deg°)';
  }

  @override
  String avalancheExposureAspectLabel(String aspect) {
    return 'Orientare dominantă: $aspect';
  }

  @override
  String avalancheExposureSafeLowAngle(int deg) {
    return 'Fără sectoare >= 30° pe traseu (pantă max $deg°)';
  }

  @override
  String get avalancheExposureOfflineHint =>
      'Descarcă relieful DEM pentru analiza pantelor pe această zonă.';

  @override
  String get replayTitle => 'Replay 3D traseu';

  @override
  String get replayPlayAction => 'Pornește replay';

  @override
  String get replayPauseAction => 'Pauză replay';

  @override
  String get replaySkipLiftsAndPauses => 'Sari peste pauze și instalații';

  @override
  String replaySpeedMultiplier(String rate) {
    return 'Viteză $rate×';
  }

  @override
  String get replayColorBySpeed => 'După viteză';

  @override
  String get replayColorBySlope => 'După pantă';

  @override
  String replayTopSpeedLabel(String kmh) {
    return 'Max: $kmh km/h';
  }

  @override
  String get compareTitle => 'Compară două ture';

  @override
  String get comparePickActivityA => 'Alege tura A';

  @override
  String get comparePickActivityB => 'Alege tura B';

  @override
  String get compareDistanceMetric => 'Distanță';

  @override
  String get compareVerticalGainMetric => 'Urcare (D+)';

  @override
  String get compareVerticalLossMetric => 'Coborâre (D-)';

  @override
  String get compareTopSpeedMetric => 'Viteză maximă';

  @override
  String get compareActiveTimeMetric => 'Timp activ';

  @override
  String get compareRunsMetric => 'Coborâri';

  @override
  String compareDeltaFaster(String delta) {
    return 'Avantaj: $delta';
  }

  @override
  String get compareOpenButton => 'Compară ture';

  @override
  String winterRecapRunsBadge(int runs) {
    return '$runs coborâri';
  }

  @override
  String winterRecapVerticalDropBadge(int meters) {
    return '-$meters m D-';
  }

  @override
  String winterRecapSpeedBadge(String kmh) {
    return '$kmh km/h';
  }

  @override
  String get plannedTripTitle => 'Ieșiri planificate';

  @override
  String get plannedTripCreateButton => 'Planifică o ieșire';

  @override
  String get plannedTripUpcomingSection => 'Urmează';

  @override
  String get plannedTripPastSection => 'Trecute';

  @override
  String plannedTripDatesLabel(String dates) {
    return 'Perioada: $dates';
  }

  @override
  String get plannedTripInviteShareAction => 'Trimite invitație';

  @override
  String get plannedTripActivateLiveGroup => 'Activează grup live';

  @override
  String plannedTripGroupActiveToast(String code) {
    return 'Grup live activ ($code)';
  }

  @override
  String plannedTripCompanionsLabel(int count) {
    return '$count participanți';
  }

  @override
  String get plannedTripEmptyState =>
      'Nicio ieșire planificată încă. Invită prietenii pe o tură viitoare.';

  @override
  String get seasonCompareTitle => 'Comparație de sezon';

  @override
  String seasonCompareYtdLabel(String date) {
    return 'Până la $date';
  }

  @override
  String get seasonCompareFullSeasonLabel => 'Tot sezonul';

  @override
  String seasonCompareStreakDays(int days) {
    return 'Cel mai lung șir: $days zile';
  }

  @override
  String seasonCompareWinterDays(int days) {
    return 'Zile de iarnă: $days';
  }

  @override
  String get seasonCompareRodeWithTitle => 'Parteneri de tură';

  @override
  String get offlineAutoUpdateTitle => 'Actualizare automată hărți offline';

  @override
  String get offlineAutoUpdateWifiOnly => 'Doar pe Wi-Fi';

  @override
  String get offlineAutoUpdateWifiAndCellular => 'Wi-Fi și date mobile';

  @override
  String get offlineAutoUpdateManual => 'Doar manual';

  @override
  String get offlineAutoUpdateFooter =>
      'Actualizează automat delta pachetele de masive și regiunile vectoriale când ești online.';

  @override
  String offlineAutoUpdateLastChecked(String when) {
    return 'Ultima verificare: $when';
  }

  @override
  String get offlineAutoUpdateNever => 'Niciodată';

  @override
  String get nav_waiting_for_position => 'Așteptăm poziția…';

  @override
  String get nav_env_hazard_wildfire => 'Incendiu în zonă';

  @override
  String get nav_env_hazard_forest_disturbance =>
      'Doborâturi / perturbare forestieră';

  @override
  String get nav_env_hazard_generic => 'Pericol de mediu pe traseu';

  @override
  String get slope_avalanche_disclaimer => 'Nu e prognoză de avalanșă.';

  @override
  String get anm_nivology_bulletin_link => 'Buletinul nivologic ANM';

  @override
  String get moderation_more_actions => 'Mai multe acțiuni';

  @override
  String get moderation_report => 'Raportează';

  @override
  String get moderation_report_title => 'Raportează conținutul';

  @override
  String get moderation_report_subtitle =>
      'Spune-ne de ce nu ar trebui să apară aici.';

  @override
  String get moderation_reason_inappropriate =>
      'Conținut nepotrivit sau ofensator';

  @override
  String get moderation_reason_dangerous_info =>
      'Informații periculoase despre traseu';

  @override
  String get moderation_reason_privacy =>
      'Încalcă viața privată (fețe, case, numere auto)';

  @override
  String get moderation_reason_spam => 'Spam sau reclamă';

  @override
  String get moderation_reason_harassment => 'Hărțuire sau abuz';

  @override
  String get moderation_report_note_hint => 'Detalii opționale';

  @override
  String get moderation_report_submit => 'Trimite raportul';

  @override
  String get moderation_report_sent =>
      'Mulțumim! Am ascuns conținutul pentru tine și îl verificăm.';

  @override
  String get moderation_report_rate_limited =>
      'Ai atins limita zilnică de raportări. Încearcă mâine.';

  @override
  String get moderation_report_error =>
      'Nu am putut trimite raportul. Încearcă din nou.';

  @override
  String moderation_block_user(String name) {
    return 'Blochează pe $name';
  }

  @override
  String get moderation_block_generic => 'Blochează utilizatorul';

  @override
  String moderation_block_confirm_title(String name) {
    return 'Blochezi pe $name?';
  }

  @override
  String moderation_block_confirm_body(String name) {
    return 'Nu vei mai vedea postările și comentariile de la $name.';
  }

  @override
  String get moderation_block_confirm_action => 'Blochează';

  @override
  String moderation_blocked_toast(String name) {
    return 'Ai blocat pe $name.';
  }

  @override
  String get moderation_block_error =>
      'Nu am putut bloca utilizatorul. Încearcă din nou.';

  @override
  String get moderation_unblock => 'Deblochează';

  @override
  String moderation_unblocked_toast(String name) {
    return 'Ai deblocat pe $name.';
  }

  @override
  String sos_location_stale_minutes(int minutes) {
    return 'Poziție veche, de acum $minutes min';
  }

  @override
  String get sos_location_stale_unknown => 'Poziție veche (moment necunoscut)';

  @override
  String get incoming_sos_coming_ble_sent =>
      'Confirmare trimisă prin Bluetooth';

  @override
  String get liveCheckInExtendFailed =>
      'Nu am putut anunța contactele. Verifică semnalul și încearcă iar.';

  @override
  String get offlineMapBannerUsingPhone => 'Fără semnal · harta din telefon';

  @override
  String get offlineMapBannerNoSignal =>
      'Fără semnal · doar poziția ta pe hartă';

  @override
  String offlineMapDownloadedTrailsHeader(int count) {
    return 'Trasee descărcate ($count)';
  }

  @override
  String massifDownloadBannerDownloading(String massif, int percent) {
    return 'Se descarcă $massif · $percent%';
  }

  @override
  String get massifDownloadBannerBackgroundHint =>
      'Continuă în fundal chiar dacă schimbi ecranul.';

  @override
  String massifDownloadBannerFailed(String massif) {
    return 'Descărcarea pentru $massif a eșuat';
  }

  @override
  String get searchOfflineBanner =>
      'Ești offline · rezultate doar din traseele descărcate';

  @override
  String searchOfflineEmptyBody(String query) {
    return 'Ești offline. Niciun traseu descărcat nu se potrivește cu «$query».';
  }

  @override
  String get searchOfflineCategoryUnavailable =>
      'Ești offline. Căutarea online pentru această categorie necesită conexiune la internet.';

  @override
  String get reviews_load_more => 'Încarcă mai multe';

  @override
  String get trail_download_partial_coverage =>
      'O parte din traseu nu este acoperită de nicio regiune disponibilă.';

  @override
  String trail_download_starting(String name) {
    return 'Se descarcă $name…';
  }

  @override
  String get trail_download_aggregate_title => 'Se descarcă conținutul offline';

  @override
  String trail_download_aggregate_body(int percent, int count) {
    return 'Se descarcă… $percent% · $count pachete';
  }

  @override
  String get trail_download_saved => 'Traseu salvat pentru utilizare offline';

  @override
  String get trail_download_error => 'Eroare la salvarea traseului';

  @override
  String get review_publish => 'Publică recenzia';

  @override
  String get emergency_local_info =>
      'Datele sunt salvate pe telefon (și în cont când ești conectat) ca să le vezi tu și să le poți arăta salvatorilor.';

  @override
  String get tab_map => 'Hartă';

  @override
  String get me_saved_row => 'Salvate';

  @override
  String get me_saved_sub => 'Trasee favorite și liste';

  @override
  String get me_create_row => 'Creează';

  @override
  String get me_create_sub => 'Desenează traseu, importă GPX sau grup';

  @override
  String get map_action_record => 'Înregistrează';

  @override
  String get layers_tab_map => 'Hartă';

  @override
  String get layers_tab_details => 'Detalii';

  @override
  String get layers_tab_extra => 'Extra';

  @override
  String selected_trail_pager(int current, int total) {
    return '$current din $total';
  }

  @override
  String get map_trails_in_area => 'Trasee în zonă';

  @override
  String get map_search_hint => 'Caută trasee, masive...';

  @override
  String get map_tooltip_layers => 'Straturi hartă';

  @override
  String get map_tooltip_3d => 'Hartă 3D';

  @override
  String get map_tooltip_my_location => 'Locația mea';

  @override
  String get map_tooltip_record => 'Înregistrează tură';

  @override
  String get map_tooltip_profile => 'Profilul meu';

  @override
  String get selected_trail_prev => 'Traseul anterior';

  @override
  String get selected_trail_next => 'Traseul următor';

  @override
  String get trail_weather_light_title => 'Vremea și lumina';

  @override
  String get trail_sticky_offline_maps => 'Hărți fără net';

  @override
  String get trail_tag_train => 'Cu trenul';

  @override
  String get trail_tag_loop => 'Circuit';

  @override
  String get trail_tag_water => 'Apă pe traseu';

  @override
  String get trail_tag_views => 'Priveliști';

  @override
  String get trail_tag_cabin => 'Cabană';

  @override
  String get trail_tag_dogs_ok => 'Câini OK';

  @override
  String get trail_tag_family => 'Familie';

  @override
  String get reviews_hikers_say_title => 'Ce zic drumeții';

  @override
  String review_view_author_hike(String name) {
    return 'Vezi tura lui $name';
  }

  @override
  String get review_verified_hike_title => 'Tură verificată GPS';

  @override
  String review_verified_hike_coverage(int percent) {
    return 'Acoperire traseu: $percent%';
  }

  @override
  String get before_you_go_title => 'Înainte să pleci';

  @override
  String get before_you_go_offline_ready => 'Hartă salvată fără net';

  @override
  String get before_you_go_offline_missing => 'Harta nu e descărcată fără net';

  @override
  String get before_you_go_download_now => 'Descarcă';

  @override
  String before_you_go_battery_ok(int percent) {
    return 'Baterie $percent% — suficientă';
  }

  @override
  String before_you_go_battery_low(int percent) {
    return 'Baterie $percent% — ia o baterie externă';
  }

  @override
  String before_you_go_emergency_set(String name) {
    return 'Contact de urgență: $name';
  }

  @override
  String get before_you_go_emergency_missing =>
      'Niciun contact de urgență setat';

  @override
  String get before_you_go_set_contact => 'Setează';

  @override
  String before_you_go_sunset_ok(String finish, String sunset) {
    return 'Termini în jur de $finish, înainte de apus ($sunset)';
  }

  @override
  String before_you_go_sunset_tight(String sunset) {
    return 'Termini aproape de apus ($sunset) — ia frontală';
  }

  @override
  String before_you_go_sunset_late(String sunset) {
    return 'După apus ($sunset) — pleacă mai devreme sau ia frontală';
  }

  @override
  String get before_you_go_water_reported =>
      'Apă raportată pe traseu — ia totuși minim 1,5 L';

  @override
  String get before_you_go_water_unknown =>
      'Fără sursă de apă confirmată — ia apă suficientă';

  @override
  String get before_you_go_share_plan_label =>
      'Trimite cuiva traseul și ora la care crezi că termini';

  @override
  String get before_you_go_share_btn => 'Trimite';

  @override
  String get before_you_go_start_anyway => 'Pornește oricum';

  @override
  String before_you_go_share_message(
    String trail,
    String distance,
    String elevation,
    String finish,
  ) {
    return 'Plec pe $trail ($distance, ↑ $elevation). Estimez că termin în jur de $finish.';
  }

  @override
  String before_you_go_share_message_no_eta(
    String trail,
    String distance,
    String elevation,
  ) {
    return 'Plec pe $trail ($distance, ↑ $elevation).';
  }

  @override
  String get path_change_title => 'Schimbi traseul?';

  @override
  String path_change_body(
    String trail,
    String destination,
    String duration,
    String delta,
  ) {
    return 'Ești pe $trail. Ajungi la $destination în $duration ($delta).';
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
  String get path_change_delta_same => 'același timp';

  @override
  String get nav_alt_preview_switch => 'Schimbă';

  @override
  String get nav_alt_preview_close => 'Închide';

  @override
  String get nav_ready_title => 'Gata de plecare';

  @override
  String get nav_ready_start => 'Start';

  @override
  String get nav_ready_gps_waiting => 'Se caută semnal GPS…';

  @override
  String nav_ready_gps_ok(int meters) {
    return 'GPS activ (±$meters m)';
  }

  @override
  String nav_ready_battery(int percent) {
    return 'Baterie $percent%';
  }

  @override
  String get nav_menu_title => 'Meniul turei';

  @override
  String get nav_menu_activity => 'Activitate';

  @override
  String get nav_menu_conditions => 'Condiții';

  @override
  String get nav_menu_live_location => 'Locație live';

  @override
  String get nav_menu_alerts => 'Alerte';

  @override
  String get nav_menu_switch_trail => 'Schimbă traseul';

  @override
  String get nav_menu_add_point => 'Adaugă punct';

  @override
  String get nav_menu_gps_details => 'Detalii GPS';

  @override
  String nav_pause_title(String duration) {
    return 'Pauză · $duration';
  }

  @override
  String get nav_pause_subtitle => 'Timpul în mișcare e oprit';

  @override
  String get nav_pause_resume => 'Continuă';

  @override
  String get nav_pause_finish => 'Termină';

  @override
  String get nav_sunset_alert_30_title => 'Se lasă întunericul curând';

  @override
  String nav_sunset_alert_30_body(String sunset) {
    return 'Apusul e la $sunset. Pregătește frontala sau grăbește pasul.';
  }

  @override
  String get nav_sunset_alert_after_title => 'Tura trece de apus';

  @override
  String nav_sunset_alert_after_body(String sunset) {
    return 'Apusul e la $sunset. Aprinde frontala și fii atent la marcaje.';
  }

  @override
  String nav_sunset_pill_ridge(String sunset) {
    return 'Apus creastă $sunset · frontala pregătită';
  }

  @override
  String get nav_sunset_snooze => 'Amână 30 min';

  @override
  String get nav_sunset_dismiss => 'Am înțeles';

  @override
  String get nav_summit_title => 'Ai ajuns pe vârf!';

  @override
  String nav_summit_subtitle(String name, String altitude) {
    return '$name · $altitude';
  }

  @override
  String get nav_summit_take_photo => 'Fă o poză';

  @override
  String nav_offtrail_hero(int meters, String direction) {
    return 'Ești la $meters m · Poteca e spre $direction';
  }

  @override
  String get nav_offtrail_take_back => 'Du-mă înapoi';

  @override
  String get nav_offtrail_know_way => 'Știu, merg așa';

  @override
  String get nav_recording_speed => 'Viteză';

  @override
  String nav_recording_title(String duration) {
    return 'Se înregistrează · $duration';
  }

  @override
  String get tour_done_max_altitude => 'Altitudine max.';

  @override
  String get sos_countdown_title => 'Trimitem alerta SOS';

  @override
  String sos_countdown_seconds(int seconds) {
    return 'Se trimite în $seconds s';
  }

  @override
  String get sos_countdown_cancel => 'Anulează';

  @override
  String get sos_countdown_send_now => 'Trimite acum';

  @override
  String get sos_steps_header => 'Ce se întâmplă acum';

  @override
  String get sos_step_server_sent =>
      'Alertă trimisă grupului și drumeților activi din zonă';

  @override
  String get sos_step_server_waiting =>
      'Fără semnal — se trimite automat când revine';

  @override
  String sos_step_ble_active(int count) {
    return 'Drumeții din jur anunțați prin Bluetooth ($count detectați)';
  }

  @override
  String get sos_step_ble_active_zero =>
      'Căutăm telefoane hiiko prin Bluetooth în jur';

  @override
  String get sos_step_ble_salvamont_note =>
      'Ajunge la Salvamont doar dacă un telefon din apropiere are semnal.';

  @override
  String sos_step_sms_cta(String name) {
    return 'Trimite SMS lui $name';
  }

  @override
  String get sos_step_sms_cta_generic => 'Trimite SMS contactului de urgență';

  @override
  String sos_step_sms_body_coords(String coords, String trail) {
    return 'SOS de pe munte! Locația mea: $coords ($trail). Am nevoie de ajutor.';
  }

  @override
  String get sos_step_sms_body_no_coords =>
      'SOS de pe munte! Fără locație GPS. Am nevoie de ajutor.';

  @override
  String get sos_no_location => 'Fără locație';

  @override
  String sos_location_age_seconds(int seconds) {
    return 'acum $seconds s';
  }

  @override
  String sos_location_age_minutes(int minutes) {
    return 'acum $minutes min';
  }

  @override
  String sos_location_age_hours(int hours) {
    return 'acum $hours h';
  }

  @override
  String get sos_medical_notes_prefix => 'Note medicale';

  @override
  String get sos_help_coming_title => 'Ajutorul vine';

  @override
  String sos_responder_eta_approx(int minutes) {
    return '~$minutes min';
  }

  @override
  String get sos_incoming_popup_title => 'Alertă SOS în apropiere';

  @override
  String get sos_incoming_popup_view_map => 'Vezi pe hartă';

  @override
  String get sos_incoming_popup_can_help => 'Pot ajuta';

  @override
  String get sos_incoming_popup_cannot_help => 'Nu pot ajuta acum';

  @override
  String group_member_eta_to_me(int minutes) {
    return 'ajunge la tine în ~$minutes min';
  }

  @override
  String get group_live_share_title => 'Locație live';

  @override
  String get group_live_share_item_where => 'Unde ești pe hartă în timp real';

  @override
  String get group_live_share_item_eta => 'Ora estimată la care termini tura';

  @override
  String get group_live_share_item_stop =>
      'Linkul se oprește când închizi tura sau îl revoci';

  @override
  String get low_battery_title => 'Baterie mică';

  @override
  String get low_battery_subtitle =>
      'Sugestii ca să-ți ajungă bateria până jos:';

  @override
  String get low_battery_tip_brightness_title =>
      'Scade luminozitatea ecranului';

  @override
  String get low_battery_tip_brightness_body =>
      'Ecranul consumă cel mai mult pe munte. Reduce luminozitatea din setările telefonului.';

  @override
  String get low_battery_tip_map_title => 'Verifică harta fără net';

  @override
  String get low_battery_tip_map_body =>
      'Cu harta salvată poți opri datele mobile sau trece pe modul avion.';

  @override
  String get low_battery_tip_share_title => 'Trimite locația acum';

  @override
  String get low_battery_tip_share_body =>
      'Anunță pe cineva unde ești cât mai ai semnal și baterie.';

  @override
  String get low_battery_action_offline_maps => 'Hărți fără net';

  @override
  String get low_battery_action_share_now => 'Trimite locația';

  @override
  String get report_advice_bear =>
      'Nu fugi. Retrage-te încet, cu fața spre el, și vorbește calm.';

  @override
  String get report_advice_dogs => 'Ocolește stâna larg, nu fugi.';

  @override
  String get report_advice_ice_mud => 'Ia colțari, mergi încet.';

  @override
  String get report_advice_fallen_tree =>
      'Atenție la trecere, verifică terenul înainte.';

  @override
  String get report_advice_snow =>
      'Zăpadă pe traseu, verifică echipamentul de iarnă.';

  @override
  String get report_bear_guide_link => 'Ce faci dacă vezi un urs';

  @override
  String get report_bear_guide_title => 'Dacă întâlnești un urs';

  @override
  String get report_bear_guide_source => 'Recomandări Salvamont / Romsilva';

  @override
  String get report_bear_guide_b1 =>
      'Nu fugi și nu întoarce spatele — retrage-te încet, cu fața spre el.';

  @override
  String get report_bear_guide_b2 =>
      'Vorbește calm, fără mișcări bruște și fără contact vizual direct.';

  @override
  String get report_bear_guide_b3 =>
      'Nu arunca cu pietre, nu te apropia și nu te opri să faci poze.';

  @override
  String get report_bear_guide_b4 =>
      'Dacă ai mâncare la tine, las-o jos și îndepărtează-te ușor.';

  @override
  String get report_bear_guide_b5 =>
      'Dacă ai spray de urs la îndemână, pregătește-l; anunță 112 când ești în siguranță.';

  @override
  String get report_vote_thanks =>
      'Mulțumim, confirmarea ta ajută comunitatea.';

  @override
  String get report_ttl_permanent => 'Rămâne';

  @override
  String get report_offline_queue_hint =>
      'Se trimite și fără semnal, când prinzi net.';

  @override
  String get now_on_trail_title => 'Acum pe traseu';

  @override
  String get now_on_trail_anonymous_note =>
      'Număr anonim — nu arătăm cine e pe traseu.';

  @override
  String get now_on_trail_busy_hours_title => 'Când e aglomerat';

  @override
  String get now_on_trail_busy_hours_caption =>
      'Media ultimelor 14 zile · orele cu puțini drumeți nu se afișează.';

  @override
  String get now_on_trail_active_reports => 'Alerte active';

  @override
  String get now_on_trail_permanent_points => 'Puncte pe traseu';

  @override
  String get now_on_trail_no_reports => 'Nicio alertă activă acum.';

  @override
  String now_on_trail_expires_in(String time) {
    return 'expiră în $time';
  }

  @override
  String now_on_trail_votes_summary(int confirm, int dismiss) {
    return '$confirm confirmări · $dismiss nu mai e';
  }

  @override
  String selected_trail_alerts_count(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count de alerte',
      few: '$count alerte',
      one: '1 alertă',
    );
    return '$_temp0';
  }

  @override
  String get nav_ridge_wind_title => 'Vânt puternic pe creastă';

  @override
  String nav_ridge_wind_body(int kmh, int minutes) {
    return 'Rafale de $kmh km/h pe creastă în ~$minutes min.';
  }

  @override
  String get nav_ridge_wind_bypass => 'Ocolește creasta';

  @override
  String get nav_ridge_wind_ack => 'Am înțeles';

  @override
  String get nav_freezing_chip => 'Îngheț pe traseu · ia colțari';

  @override
  String get community_reel_see_trail => 'Vezi traseul';

  @override
  String get community_reel_start_trail => 'Pornește pe traseul ăsta';

  @override
  String get community_reel_open_trail_page => 'Deschide pagina traseului';

  @override
  String get community_reel_comments => 'Comentarii';

  @override
  String get community_reel_share => 'Distribuie';

  @override
  String get community_reel_more => 'Mai multe opțiuni';

  @override
  String get community_reel_like_tooltip => 'Apreciază';

  @override
  String get community_reel_no_route =>
      'Traseu fără rută înregistrată — poți vedea pagina traseului.';

  @override
  String get community_reel_view_list_tooltip => 'Mod listă';

  @override
  String get community_reel_view_reels_tooltip => 'Mod Reels';

  @override
  String get community_reel_empty => 'Încă nu sunt fotografii din ture aici.';

  @override
  String get tour_publish_show_start_label => 'Arată și startul';

  @override
  String get tour_publish_show_start_hint =>
      'Când e oprit, ascundem primii și ultimii 200 m din traseul public.';

  @override
  String get profile_tab_hikes => 'Ture';

  @override
  String get profile_tab_photos => 'Poze';

  @override
  String get profile_tab_reviews => 'Recenzii';

  @override
  String get profile_photos_empty => 'Încă nu sunt fotografii publice.';

  @override
  String get profile_reviews_empty => 'Încă nu sunt recenzii.';

  @override
  String get notifications_group_today => 'Astăzi';

  @override
  String get notifications_group_week => 'Săptămâna aceasta';

  @override
  String get notifications_group_earlier => 'Mai devreme';

  @override
  String get bluetooth_power_title => 'Pornești Bluetooth?';

  @override
  String get bluetooth_power_reason =>
      'Cu Bluetooth pornit, poți trimite și primi SOS chiar dacă nu ai semnal, iar cei din grup te văd pe hartă.';

  @override
  String get bluetooth_power_turn_on => 'Pornește';

  @override
  String get bluetooth_power_ios_hint =>
      'Pe iPhone îl pornești din Setări sau din Centrul de control.';

  @override
  String get bluetooth_power_never => 'Nu mai întreba';

  @override
  String onboarding_step_progress(int current, int total) {
    return 'Pasul $current din $total';
  }

  @override
  String get onboarding_skip => 'Mai târziu';

  @override
  String get onboarding_continue => 'Continuă';

  @override
  String get onboarding_start_exploring => 'Pornește pe hartă';

  @override
  String get onboarding_email_code_title => 'Confirmă adresa de email';

  @override
  String get onboarding_email_code_body =>
      'Introdu emailul tău sau continuă cu autentificarea clasică.';

  @override
  String get onboarding_pace_title => 'Cum urci de obicei?';

  @override
  String get onboarding_pace_subtitle =>
      'Folosim ritmul tău ca să calculăm corect timpul rămas pe traseu.';

  @override
  String get onboarding_pace_relaxed => 'Liniștit';

  @override
  String get onboarding_pace_relaxed_desc => 'Pauze dese, ritm relaxat';

  @override
  String get onboarding_pace_moderate => 'Mediu';

  @override
  String get onboarding_pace_moderate_desc => 'Ritm obișnuit de drumeție';

  @override
  String get onboarding_pace_fast => 'Rapid';

  @override
  String get onboarding_pace_fast_desc => 'Urcare susținută, opriri scurte';

  @override
  String get onboarding_permissions_title => 'Permisiuni pentru traseu și SOS';

  @override
  String get onboarding_permissions_location_reason =>
      'Locația arată unde ești pe hartă și te avertizează dacă ieși de pe traseu.';

  @override
  String get onboarding_permissions_notif_reason =>
      'Notificările te anunță la apus, pericole în față și alerte SOS.';

  @override
  String get onboarding_permissions_bt_reason =>
      'Bluetooth trimite și primește SOS chiar fără semnal și arată grupul pe hartă.';

  @override
  String get onboarding_permissions_allow => 'Acordă permisiunile';

  @override
  String get onboarding_emergency_subtitle =>
      'Salvat local pe telefon. Îl poți suna sau trimite SMS rapid din ecranul SOS.';

  @override
  String get onboarding_emergency_setup => 'Configurează contactul';

  @override
  String get onboarding_offline_subtitle =>
      'Pe munte semnalul dispare des. Îți sugerăm cel mai apropiat masiv:';

  @override
  String get onboarding_offline_open_manager => 'Deschide hărțile fără net';

  @override
  String get me_offline_maps_row => 'Hărți fără net';

  @override
  String get me_offline_maps_sub => 'Masive descărcate și spațiu ocupat';

  @override
  String get me_my_tours_row => 'Turele mele';

  @override
  String get me_my_tours_sub => 'Trasee înregistrate și ture salvate';

  @override
  String get me_settings_row => 'Setări';

  @override
  String get me_settings_sub => 'Cont, notificări, aspect și date';

  @override
  String offline_storage_summary(String used) {
    return 'Spațiu ocupat: $used';
  }

  @override
  String get offline_storage_empty => 'Nicio hartă descărcată încă';

  @override
  String offline_last_updated(String date) {
    return 'Actualizat: $date';
  }

  @override
  String get sun_scrubber_title => 'Soarele pe hartă';

  @override
  String get sun_scrubber_tilted_note =>
      'Relief înclinat (60°) cu direcția umbrelor după soare.';

  @override
  String sun_scrubber_sunrise(String time) {
    return 'Răsărit $time';
  }

  @override
  String sun_scrubber_sunset(String time) {
    return 'Apus $time';
  }

  @override
  String sun_scrubber_azimuth(int deg) {
    return 'Azimut $deg°';
  }

  @override
  String sun_scrubber_altitude(int deg) {
    return 'Altitudine $deg°';
  }

  @override
  String get sun_scrubber_now => 'Acum';

  @override
  String get compass_sheet_title => 'Busolă';

  @override
  String compass_heading_label(int deg, String cardinal) {
    return '$deg° $cardinal';
  }

  @override
  String compass_bearing_to_peak(String name, int deg, String cardinal) {
    return 'Direcție spre $name: $deg° $cardinal';
  }

  @override
  String compass_turn_left(int deg) {
    return 'Întoarce $deg° spre stânga';
  }

  @override
  String compass_turn_right(int deg) {
    return 'Întoarce $deg° spre dreapta';
  }

  @override
  String get compass_aligned => 'Ești aliniat cu vârful';

  @override
  String get compass_no_sensor =>
      'Busola nu este disponibilă pe acest dispozitiv.';

  @override
  String massif_trails_count(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count de trasee',
      few: '$count trasee',
      one: '1 traseu',
    );
    return '$_temp0';
  }

  @override
  String get massif_offline_ready => 'Harta masivului e descărcată';

  @override
  String get massif_offline_download => 'Descarcă harta fără net';

  @override
  String get massif_no_signal_downloaded =>
      'Fără semnal · harta descărcată funcționează normal';

  @override
  String get massif_no_signal_missing =>
      'Fără semnal · descarcă masivul când prinzi net';

  @override
  String cabin_sheet_elevation(int ele) {
    return 'Altitudine $ele m';
  }

  @override
  String cabin_sheet_distance(String dist) {
    return 'la $dist';
  }

  @override
  String get cabin_sheet_phone => 'Sună cabana';

  @override
  String get cabin_sheet_navigate => 'Navighează până aici';

  @override
  String get cabin_sheet_copy_coords => 'Copiază coordonatele';

  @override
  String get journal_today_title => 'Statistici azi';

  @override
  String get journal_today_empty => 'Nicio tură înregistrată azi.';

  @override
  String get crowd_conditions_title => 'Ce zic drumeții';

  @override
  String crowd_conditions_subtitle(int count) {
    return 'Ultimele 7 zile · $count raportări';
  }

  @override
  String get condition_label_dry => 'Uscat';

  @override
  String get condition_label_wind => 'Vânt';

  @override
  String get condition_label_fog => 'Ceață';

  @override
  String get segment_sheet_title => 'Porțiune de traseu';

  @override
  String segment_sheet_range(String startKm, String endKm) {
    return 'km $startKm – $endKm';
  }

  @override
  String segment_sheet_grade(String pct) {
    return 'Pantă medie $pct%';
  }

  @override
  String get activity_picker_title => 'Ce faci azi?';

  @override
  String get activity_picker_subtitle =>
      'Alege activitatea ca să adaptăm statisticile și profilul turei.';

  @override
  String get activity_type_hike => 'Drumeție';

  @override
  String get activity_type_ski_touring => 'Schi de tură';

  @override
  String get activity_type_resort_ski => 'Pârtie';

  @override
  String get activity_type_snowshoe => 'Rachete de zăpadă';

  @override
  String get activity_type_hike_desc =>
      'Traseu pe jos, statistici clasice de drumeție';

  @override
  String get activity_type_ski_touring_desc =>
      'Urcare + coborâri, pante peste 30° marcate';

  @override
  String get activity_type_resort_ski_desc =>
      'Schi alpin sau snowboard pe pârtie';

  @override
  String get activity_type_snowshoe_desc => 'Drumeție pe zăpadă cu rachete';

  @override
  String get googlePlacePhotosTitle => 'Fotografii comunitate';

  @override
  String get googlePlacePhotosViewOnMaps => 'Vezi pe Google Maps';

  @override
  String get googlePlacePhotosOpenInMaps => 'Deschide în Google Maps';

  @override
  String get googlePlacePhotosCloseTooltip => 'Închide fotografia';

  @override
  String get googlePlacePhotosSemantics => 'Fotografie Google Maps';

  @override
  String photo_credit_illustrative(String massif) {
    return 'Imagine ilustrativă · Munții $massif';
  }

  @override
  String get photo_credit_illustrative_generic => 'Imagine ilustrativă';

  @override
  String photo_credit_on_unsplash(String author) {
    return 'Foto: $author pe Unsplash';
  }

  @override
  String photo_credit_on_pexels(String author) {
    return 'Foto: $author pe Pexels';
  }

  @override
  String get photo_credit_details_title => 'Detalii fotografie';

  @override
  String get photo_credit_author_label => 'Autor';

  @override
  String get photo_credit_license_label => 'Licență';

  @override
  String get photo_credit_source_label => 'Sursă';

  @override
  String get photo_credit_open_source => 'Deschide sursa';

  @override
  String get start_photo_section_title => 'Locul de plecare';

  @override
  String start_photo_hiker_credit(String author, String date) {
    return 'Poză de la $author · $date';
  }

  @override
  String start_photo_hiker_credit_anon(String date) {
    return 'Poză de la un drumeț · $date';
  }

  @override
  String start_photo_mapillary_credit(String creator, String date) {
    return 'Poză de pe Mapillary · $creator · $date';
  }

  @override
  String start_photo_mapillary_credit_short(String date) {
    return 'Poză de pe Mapillary · $date';
  }

  @override
  String get start_photo_open_mapillary => 'Deschide pe Mapillary';

  @override
  String get start_photo_report_action => 'Raportează poza';

  @override
  String get start_photo_report_confirm => 'Poza nu arată locul de plecare?';

  @override
  String get start_photo_report_sent =>
      'Mulțumim. Raportul a fost înregistrat.';

  @override
  String get start_photo_report_already => 'Ai raportat deja această poză.';

  @override
  String get unmarked_trail_notice =>
      'Potecă nemarcată. Ai harta descărcată înainte să pleci.';

  @override
  String get start_photo_prompt_title => 'Faci o poză la intrarea în traseu?';

  @override
  String get start_photo_prompt_body =>
      'Îi ajuți pe drumeții care vin după tine să găsească ușor plecarea. Datele GPS sunt șterse automat.';

  @override
  String get start_photo_prompt_take => 'Fă o poză';

  @override
  String get start_photo_prompt_skip => 'Nu acum';

  @override
  String get start_photo_prompt_retake => 'Refă';

  @override
  String get start_photo_prompt_send_start => 'Trimite și pornește';

  @override
  String get start_photo_queued_offline =>
      'Mulțumim. Poza se trimite când ai semnal.';

  @override
  String get start_photo_uploaded_thanks =>
      'Mulțumim pentru poza de la intrarea în traseu.';

  @override
  String get start_photo_exif_note =>
      'Datele EXIF și GPS sunt șterse automat înainte de trimitere.';

  @override
  String get layers_field_photos => 'Poze de pe teren';

  @override
  String get layers_field_photos_subtitle =>
      'Poze de la drumeți și Mapillary (zoom apropiat)';

  @override
  String get layers_legend_stripe => 'Bandă (creastă)';

  @override
  String get layers_legend_triangle => 'Triunghi (vârf)';

  @override
  String get layers_legend_cross => 'Cruce (legătură)';

  @override
  String get layers_legend_dot => 'Punct (circuit)';

  @override
  String get layers_legend_contours => 'Curbe de nivel';

  @override
  String get layers_legend_water => 'Izvor / Apă';

  @override
  String get map_choose_trail => 'Alege traseul';

  @override
  String get error_generic_friendly =>
      'Nu am putut încărca datele acum. Încearcă din nou.';

  @override
  String get error_network_friendly =>
      'Fără conexiune la server. Verifică semnalul și încearcă din nou.';

  @override
  String get error_offline_maps_load_failed =>
      'Nu am putut încărca hărțile. Încearcă din nou.';

  @override
  String get error_offline_maps_auth_required =>
      'Intră în cont ca să vezi și să descarci hărțile fără net.';

  @override
  String get error_retry => 'Încearcă din nou';

  @override
  String get map_sheet_list_action => 'Listă';

  @override
  String map_trails_in_area_count(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count de trasee în zonă',
      few: '$count trasee în zonă',
      one: '1 traseu în zonă',
    );
    return '$_temp0';
  }

  @override
  String get search_recent_heading => 'Recente';

  @override
  String get search_clear_short => 'Șterge';

  @override
  String get filters_title => 'Filtre';

  @override
  String get filters_any => 'Orice';

  @override
  String filters_under_hours(int hours) {
    return 'Sub $hours h';
  }

  @override
  String filters_up_to_distance(String distance) {
    return 'Până la $distance';
  }

  @override
  String filters_up_to_climb(String elevation) {
    return 'Până la $elevation urcare';
  }

  @override
  String get filters_type_title => 'Tip';

  @override
  String get filters_type_all => 'Toate';

  @override
  String get filters_starts_near_station => 'Pornește lângă o gară';

  @override
  String get list_sort_recommended => 'Cele mai potrivite';

  @override
  String get layers_base_terrain => 'Teren';

  @override
  String get layers_section_on_map => 'Pe hartă';

  @override
  String get layers_other_maps => 'Alte hărți';

  @override
  String get layers_waymarks_short => 'Marcaje';

  @override
  String get layers_waymarks_subtitle => 'Semnele de pe stânci și copaci';

  @override
  String get layers_salvamont_subtitle => 'Baze și refugii de salvare montană';

  @override
  String get search_cabins_heading => 'Cabane';

  @override
  String get search_stations_heading => 'Gări';

  @override
  String get search_massif_type => 'Masiv';

  @override
  String trail_hero_photo_counter(int current, int total) {
    String _temp0 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: '$current / $total de poze',
      few: '$current / $total poze',
      one: '$current / $total poză',
    );
    return '$_temp0';
  }

  @override
  String get trail_elevation_profile_title => 'Profil de altitudine';

  @override
  String get trail_about_title => 'Despre traseu';

  @override
  String get trail_technical_details_title => 'Detalii tehnice';

  @override
  String trail_fact_train(String station, String distance) {
    return 'Gara $station e la $distance de start';
  }

  @override
  String trail_fact_train_near(String station) {
    return 'Gara $station este lângă start';
  }

  @override
  String trail_fact_marking(String marking) {
    return 'Marcaj: $marking';
  }

  @override
  String get trail_fact_water_reported => 'Apă raportată pe traseu';

  @override
  String trail_fact_water_named(String name) {
    return 'Apă pe traseu: $name';
  }

  @override
  String get trail_reviews_be_first => 'Fii primul care scrie o recenzie';

  @override
  String trail_reviews_summary_from(int count) {
    return 'Rezumat din $count recenzii';
  }

  @override
  String get trail_weather_short_title => 'Vremea';

  @override
  String get trail_weather_hourly_link => 'Pe ore';

  @override
  String get trail_weather_today => 'Azi';

  @override
  String get trail_crowd_now_quiet => 'Acum: puțină lume';

  @override
  String get trail_crowd_now_busy => 'Acum: aglomerat';

  @override
  String get trail_menu_group => 'Mergi cu grupul';

  @override
  String get trail_stat_distance_label => 'Distanță';

  @override
  String get trail_stat_climb_label => 'Urcare';

  @override
  String get trail_stat_time_label => 'Timp';

  @override
  String get nav_ready_gps_good => 'GPS bun';

  @override
  String get nav_ready_gps_weak => 'GPS slab';

  @override
  String get nav_ready_stat_time => 'timp';

  @override
  String get nav_ready_stat_distance => 'distanță';

  @override
  String nav_ready_battery_hours(int percent, int hours) {
    return 'Baterie $percent% · ajunge pentru ~$hours h';
  }

  @override
  String get nav_ready_permissions_hint =>
      'Notificările și locația «Mereu» păstrează ghidajul activ cu ecranul blocat.';

  @override
  String get nav_ready_permissions_allow => 'Activează';

  @override
  String get nav_remaining_short => 'rămași';

  @override
  String get nav_to_summit => 'până sus';

  @override
  String get nav_altitude => 'altitudine';

  @override
  String nav_sunset_note_ok(String sunset, String arrival) {
    return 'Apus la $sunset. Ajungi la vârf la $arrival, ai timp de coborâre.';
  }

  @override
  String nav_sunset_note_tight(String sunset, String arrival) {
    return 'Apus la $sunset. Ajungi la vârf la $arrival, grăbește-te.';
  }

  @override
  String get nav_sunset_note_after_now =>
      'Soarele a apus. Ai nevoie de frontală.';

  @override
  String nav_sunset_note_after_eta(String sunset, String arrival) {
    return 'Apus la $sunset. Ajungi după apus ($arrival), ia în calcul să te întorci.';
  }

  @override
  String get nav_status_gps_lost => 'GPS pierdut';

  @override
  String nav_status_calibrating(int count, int total) {
    return 'Calibrăm GPS ($count/$total)';
  }

  @override
  String nav_status_sunset(String sunset) {
    return 'Apus $sunset';
  }

  @override
  String get nav_status_sos => 'SOS activ';

  @override
  String get nav_btn_pause => 'Pauză';

  @override
  String get nav_btn_finish => 'Termină';

  @override
  String get nav_pause_live_location_note =>
      'Timpul e oprit. Locația live merge mai departe.';

  @override
  String nav_sunset_in(String duration) {
    return 'Apune în $duration.';
  }

  @override
  String get nav_sunset_passed => 'Soarele a apus.';

  @override
  String get nav_sunset_still_dark => 'Încă e întuneric.';

  @override
  String nav_sunset_descent_need(String duration) {
    return 'Până jos ai nevoie de $duration.';
  }

  @override
  String get nav_sunset_advice_generic =>
      'Întoarce-te acum sau coboară pe drumul cel mai scurt.';

  @override
  String nav_sunset_advice_via(String route) {
    return 'Întoarce-te acum sau coboară pe drumul cel mai scurt, prin $route.';
  }

  @override
  String get nav_sunset_show_descent => 'Arată coborârea';

  @override
  String get nav_sunset_have_headlamp => 'Am lanternă, continui';

  @override
  String get nav_recording_speed_now => 'viteză acum';

  @override
  String nav_menu_to_dest(String dest, String eta) {
    return 'Spre $dest · $eta';
  }

  @override
  String nav_menu_now_alt(String alt) {
    return 'acum $alt';
  }

  @override
  String get nav_menu_group => 'Grupul';

  @override
  String nav_menu_group_count(int count) {
    return '$count pe hartă';
  }

  @override
  String get nav_menu_live_on => 'Pornită';

  @override
  String get nav_menu_live_off => 'Oprită';

  @override
  String get nav_menu_alerts_summary => 'Ieșire de pe potecă · Apus';

  @override
  String get nav_menu_layers_3d => 'Straturi și 3D';

  @override
  String get nav_menu_layers_3d_on => '3D activ';

  @override
  String get nav_menu_add_point_label => 'Adaugă un punct';

  @override
  String get nav_exit_confirm_primary => 'Da, am terminat';

  @override
  String get nav_exit_give_up => 'Renunț la tură';

  @override
  String get nav_exit_give_up_title => 'Renunți la tură?';

  @override
  String get nav_exit_give_up_body =>
      'Datele înregistrate până acum se șterg și nu pot fi recuperate.';

  @override
  String get nav_exit_give_up_confirm => 'Da, renunț';

  @override
  String get nav_exit_back => 'Înapoi';

  @override
  String get nav_exit_activity_type => 'Tip de activitate';

  @override
  String get nav_exit_continue_short => 'Continuă';

  @override
  String get me_guest_title => 'Oaspete';

  @override
  String me_stats_summary(int hikes, String distance, int peaks) {
    String _temp0 = intl.Intl.pluralLogic(
      hikes,
      locale: localeName,
      other: '$hikes de ture',
      few: '$hikes ture',
      one: '1 tură',
      zero: '0 ture',
    );
    String _temp1 = intl.Intl.pluralLogic(
      peaks,
      locale: localeName,
      other: '$peaks de vârfuri',
      few: '$peaks vârfuri',
      one: '1 vârf',
      zero: '0 vârfuri',
    );
    return '$_temp0 · $distance · $_temp1';
  }

  @override
  String get me_offline_pack_ready => 'Gata';

  @override
  String me_offline_pack_downloading(int percent) {
    return 'Se descarcă · $percent%';
  }

  @override
  String get me_offline_add_massif => 'Adaugă un masiv';

  @override
  String me_saved_count(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count de trasee',
      few: '$count trasee',
      one: '1 traseu',
      zero: '0 trasee',
    );
    return '$_temp0';
  }

  @override
  String me_my_tours_latest(String name) {
    return 'Ultima: $name';
  }

  @override
  String get me_my_tours_empty => 'Nicio tură încă';

  @override
  String get me_group_row => 'Grupul meu';

  @override
  String get me_group_empty => 'Pornește sau intră într-un grup';

  @override
  String me_group_active(String names, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pe hartă',
      few: '$count pe hartă',
      one: '1 pe hartă',
    );
    return '$names · $_temp0';
  }

  @override
  String me_group_solo(String code) {
    return 'Grup activ · $code';
  }

  @override
  String get me_emergency_add => 'Adaugă un contact';

  @override
  String get community_reel_empty_nearby_title => 'Nu e nimeni pe aproape încă';

  @override
  String get community_reel_see_whole_country => 'Vezi toată țara';

  @override
  String get community_reel_send_label => 'Trimite';

  @override
  String community_post_comments_count(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count de comentarii',
      few: '$count comentarii',
      one: '1 comentariu',
      zero: '0 comentarii',
    );
    return '$_temp0';
  }

  @override
  String get community_comment_reply => 'Răspunde';

  @override
  String community_comment_reply_hint(String name) {
    return 'Răspunde lui $name…';
  }

  @override
  String get community_comment_input_hint => 'Scrie un comentariu…';

  @override
  String get community_comment_send_tooltip => 'Trimite comentariul';

  @override
  String get community_comment_like_tooltip => 'Apreciază comentariul';

  @override
  String get splash_tagline => 'Trasee și siguranță în Carpați';

  @override
  String get login_title => 'Intră în cont';

  @override
  String get login_subtitle => 'Turele și listele tale te așteaptă.';

  @override
  String get login_cta => 'Intră';

  @override
  String get login_no_account => 'N-ai cont?';

  @override
  String get login_create_one => 'Fă-ți unul';

  @override
  String get onboarding_consent_title => 'Înainte să începi';

  @override
  String get onboarding_consent_terms => 'Termeni și condiții';

  @override
  String get onboarding_consent_privacy => 'Politica de confidențialitate';

  @override
  String get onboarding_consent_read_all => 'Citește tot';

  @override
  String get onboarding_consent_accept => 'Accept și continuă';

  @override
  String get onboarding_consent_decline => 'Nu accept';

  @override
  String get onboarding_consent_guest_note =>
      'Poți folosi harta și SOS fără cont.';

  @override
  String get onboarding_welcome_title => 'Muntele, mai aproape și mai sigur.';

  @override
  String get onboarding_welcome_bullet_1 => 'Hărți care merg fără semnal';

  @override
  String get onboarding_welcome_bullet_2 => 'SOS care merge și fără rețea';

  @override
  String get onboarding_welcome_bullet_3 => 'Trasee la care ajungi cu trenul';

  @override
  String get onboarding_welcome_start => 'Începe';

  @override
  String get onboarding_welcome_have_account => 'Am deja cont';

  @override
  String get onboarding_account_title => 'Salvează-ți turele și grupul';

  @override
  String get onboarding_account_subtitle =>
      'Le găsești pe orice telefon și vezi cine e cu tine pe munte.';

  @override
  String get onboarding_account_email => 'Continuă cu email';

  @override
  String get onboarding_account_later => 'Mai târziu';

  @override
  String get onboarding_pace_train_toggle => 'Vin mai mult cu trenul';

  @override
  String get onboarding_location_title =>
      'Ca să te găsim pe hartă și în caz de SOS';

  @override
  String get onboarding_location_allow => 'Permite locația';

  @override
  String get onboarding_location_later => 'Nu acum';

  @override
  String get onboarding_notifications_title => 'Notificări';

  @override
  String get onboarding_notifications_subtitle =>
      'Îți trimitem alerte meteo, avertizări de traseu și mesaje de la grup.';

  @override
  String get onboarding_notifications_allow => 'Permite';

  @override
  String get onboarding_notifications_later => 'Mai târziu';

  @override
  String get onboarding_emergency_title =>
      'Pe cine anunțăm dacă ai nevoie de ajutor?';

  @override
  String get onboarding_emergency_pick => 'Alege din agendă';

  @override
  String get onboarding_offline_title =>
      'Descarcă harta muntelui la care mergi';

  @override
  String get onboarding_offline_wifi_note => 'Pe Wi-Fi, durează cam un minut.';

  @override
  String get onboarding_done_title => 'Gata, ești pregătit';

  @override
  String get onboarding_done_subtitle => 'Poți schimba oricând totul din Eu.';

  @override
  String get onboarding_done_cta => 'Mergi la hartă';

  @override
  String get settings_replay_onboarding => 'Vezi din nou prezentarea';

  @override
  String get reviews_all_title => 'Toate recenziile';

  @override
  String get reviews_sort_newest => 'Cele mai noi';

  @override
  String get reviews_sort_helpful => 'Cele mai utile';

  @override
  String get review_composer_title => 'Recenzie';

  @override
  String get review_composer_rating_q => 'Cum a fost tura?';

  @override
  String get review_composer_rating_hint => 'Atinge o stea';

  @override
  String get review_composer_conditions_q => 'Cum era poteca?';

  @override
  String get review_composer_tip_hint =>
      'Ce le-ai spune prietenilor? De exemplu: cât ți-a luat, unde ai făcut pauză, dacă era apă.';

  @override
  String get review_composer_publish => 'Publică';

  @override
  String get gallery_filter_recent => 'Recente';

  @override
  String get gallery_filter_views => 'Priveliști';

  @override
  String get gallery_filter_winter => 'Iarna';

  @override
  String get gallery_filter_trail => 'Traseul';

  @override
  String gallery_photos_count(int count) {
    return 'Poze · $count';
  }

  @override
  String get getting_there_title => 'Cum ajungi';

  @override
  String get getting_there_by_train => 'Cu trenul';

  @override
  String get getting_there_by_car => 'Cu mașina';

  @override
  String get getting_there_cfr_note =>
      'Orele sunt după mersul CFR. Verifică înainte să pleci.';

  @override
  String get getting_there_open_maps => 'Deschide în Hărți';

  @override
  String get getting_there_see_all => 'Vezi cum ajungi';

  @override
  String get offline_sheet_title => 'Descarcă traseul';

  @override
  String get offline_sheet_subtitle => 'Harta merge și sus, unde nu ai semnal.';

  @override
  String offline_sheet_radius(int mb) {
    return 'Traseul + 2 km în jur · $mb MB';
  }

  @override
  String offline_sheet_downloading(int pct) {
    return 'Se descarcă... $pct %';
  }

  @override
  String offline_sheet_mb_progress(int done, int total) {
    return '$done din $total MB';
  }

  @override
  String get offline_sheet_mobile_data => 'Merge și pe date mobile';

  @override
  String get offline_sheet_wifi_only => 'Doar pe Wi-Fi';

  @override
  String get offline_sheet_wifi_wait => 'Așteaptă să fii pe Wi-Fi';

  @override
  String get offline_sheet_stop => 'Oprește';

  @override
  String get offline_sheet_continue_bg => 'Continuă în fundal';

  @override
  String before_go_progress(int done, int total) {
    return '$done din $total';
  }

  @override
  String get before_go_auto_pill => 'automat';

  @override
  String get before_go_water => 'Apă 2 litri';

  @override
  String get before_go_flashlight => 'Lanternă';

  @override
  String get before_go_battery => 'Baterie peste 70 %';

  @override
  String get before_go_map_downloaded => 'Harta descărcată';

  @override
  String get before_go_wind_jacket => 'Geacă de vânt';

  @override
  String get before_go_share_route => 'Trimite cuiva traseul';

  @override
  String get before_go_note => 'Poți porni și fără toate bifele.';

  @override
  String get before_go_start_cta => 'Pornește traseul';

  @override
  String get group_sheet_title => 'Mergi cu grupul';

  @override
  String get group_sheet_subtitle => 'Vă vedeți unul pe altul pe hartă';

  @override
  String get group_sheet_code_label => 'Codul grupului';

  @override
  String get group_sheet_scan_hint =>
      'Prietenii scanează sau scriu codul în hiiko';

  @override
  String get group_sheet_whatsapp => 'Trimite pe WhatsApp';

  @override
  String get group_sheet_copy_link => 'Copiază link';

  @override
  String group_sheet_members_count(int count) {
    return 'În grup · $count';
  }

  @override
  String get group_sheet_start_cta => 'Pornim';

  @override
  String get my_tours_title => 'Turele mele';

  @override
  String get my_tours_period_week => 'Săptămână';

  @override
  String get my_tours_period_month => 'Lună';

  @override
  String get my_tours_period_year => 'An';

  @override
  String get my_tours_stat_distance => 'distanță';

  @override
  String get my_tours_stat_ascent => 'urcare';

  @override
  String get my_tours_stat_time => 'pe munte';

  @override
  String get my_tours_km_per_month => 'Kilometri pe lună';

  @override
  String my_tours_count_in_year(int count, int year) {
    return '$count ture în $year';
  }

  @override
  String get my_tours_peaks_title => 'Vârfurile mele';

  @override
  String get my_tours_see_list => 'Vezi lista';

  @override
  String get my_tours_peaks_empty => 'Încă nu ai vârfuri înregistrate.';

  @override
  String get my_tours_empty => 'Turele înregistrate sau importate apar aici.';

  @override
  String get settings_section_on_mountain => 'Pe munte';

  @override
  String get settings_section_safety => 'Siguranță';

  @override
  String get settings_section_help => 'Ajutor';

  @override
  String get offline_catalog_error_retry =>
      'Nu pot încărca lista de hărți acum. Încearcă din nou când ai semnal.';

  @override
  String get emergency_contact_sms_intro =>
      'Când apeși SOS, îți pregătim un SMS cu locul tău către ei. Îl trimiți tu, dintr-o apăsare.';

  @override
  String get emergency_contact_primary_badge => 'principal';

  @override
  String get emergency_contact_add => 'Adaugă un contact';

  @override
  String get emergency_contact_what_they_receive => 'Ce primesc';

  @override
  String get emergency_contact_sms_prepared =>
      'SMS pregătit · îl trimiți de pe numărul tău';

  @override
  String get emergency_contact_return_time_toggle =>
      'Trimite și ora la care plănuiesc să mă întorc';

  @override
  String get emergency_contact_return_time_sub =>
      'O luăm din tura pe care ai pornit-o.';

  @override
  String get alert_still_there => 'Încă e acolo';

  @override
  String get alert_gone => 'Nu mai e';

  @override
  String alert_thanks_helped(int count) {
    return 'Mulțumim! Ai ajutat $count drumeți din spate.';
  }

  @override
  String get alert_report_question => 'Ce ai văzut?';

  @override
  String get alert_report_subtitle => 'Îi ajuți pe cei care vin din spate.';

  @override
  String get alert_report_detail_hint => 'Adaugă un detaliu (opțional)';

  @override
  String get alert_report_submit => 'Trimite';

  @override
  String get alert_report_offline_note =>
      'Se trimite și fără semnal, când prinzi net.';

  @override
  String get alert_ttl_stays => 'Rămâne';

  @override
  String alert_on_trail_count(int count) {
    return '$count alerte pe traseu';
  }

  @override
  String alert_hikers_now(int count) {
    return '$count drumeți pe traseu acum';
  }

  @override
  String get alert_last_30_min => 'ultimele 30 min';

  @override
  String get alert_now_on_trail_title => 'Acum pe traseu';

  @override
  String get alert_hikers_half_hour => 'drumeți\nîn ultima jumătate de oră';

  @override
  String get alert_now_pill => 'acum';

  @override
  String get alert_when_busy => 'Când e aglomerat';

  @override
  String get alert_today => 'azi';

  @override
  String get alert_active_title => 'Alerte active';

  @override
  String get alert_useful_points => 'Puncte utile';

  @override
  String get alert_report_something => 'Raportează ceva';

  @override
  String alert_ridge_wind_body(int kmh, int hour, int minutes) {
    return 'Rafale de $kmh km/h după ora $hour. Ești la $minutes min de creastă.';
  }

  @override
  String get alert_ridge_avoid => 'Ocolește creasta';

  @override
  String get alert_ridge_understood => 'Am înțeles';

  @override
  String get alert_freezing_chip => 'Îngheț pe traseu · ia colțari';

  @override
  String get alert_preview_title => 'Previzualizare alerte H01–H05';

  @override
  String get emergency_contact_title => 'Contact de urgență';

  @override
  String get vf45_journal_title => 'Jurnal';

  @override
  String get vf45_journal_upcoming => 'Urmează';

  @override
  String vf45_journal_season(int year) {
    return 'Sezonul $year';
  }

  @override
  String get vf45_journal_days => 'zile';

  @override
  String get vf45_journal_on_mountain => 'pe munte';

  @override
  String get vf45_journal_walked => 'mers';

  @override
  String get vf45_journal_ascent => 'urcare';

  @override
  String get vf45_journal_peaks => 'vârfuri';

  @override
  String vf45_journal_in_days(int days) {
    return 'în $days zile';
  }

  @override
  String vf45_journal_summary_line(String gain, int days) {
    return '↑ $gain urcați · $days zile pe munte';
  }

  @override
  String get vf45_nearby_friends_title => 'Prieteni aproape';

  @override
  String vf45_nearby_friends_count(int count) {
    return '$count prieteni pe munte, lângă tine';
  }

  @override
  String get vf45_nearby_show_me => 'Arată-mă prietenilor din apropiere';

  @override
  String get vf45_nearby_show_me_sub =>
      'Doar prietenii care sunt și ei pe munte te văd.';

  @override
  String get vf45_nearby_watch_record => 'Pornește înregistrarea de pe ceas';

  @override
  String get vf45_official_map_title => 'Harta oficială';

  @override
  String get vf45_official_map_pinch_hint =>
      'Depărtează două degete ca să mărești';

  @override
  String get vf45_official_map_caption => 'Harta Salvamont Bucegi, ediția 2025';

  @override
  String get vf45_official_map_offline_note =>
      'Merge și fără net · ești pe Valea Cerbului';

  @override
  String get vf45_official_map_red_stripe => 'Bandă roșie';

  @override
  String get vf45_official_map_blue_cross => 'Cruce albastră';

  @override
  String get vf45_official_map_yellow_triangle => 'Triunghi galben';

  @override
  String get vf45_companions_title => 'Cu cine ai urcat';

  @override
  String get vf45_companions_tag => 'Etichetează';

  @override
  String get vf45_companions_invite => 'Invită';

  @override
  String get vf45_companions_how_did => 'Cum v-ați descurcat';

  @override
  String get vf45_companions_this_month => 'luna asta';

  @override
  String get vf45_companions_tab_ascent => 'Urcare';

  @override
  String get vf45_companions_tab_time => 'Timp';

  @override
  String get vf45_companions_tab_peaks => 'Vârfuri';

  @override
  String get vf45_companions_compare => 'Compară turele';

  @override
  String get vf45_companions_done => 'Gata';

  @override
  String get vf45_snow_day_title => 'Ziua pe zăpadă';

  @override
  String get vf45_snow_day_descents => 'coborâri';

  @override
  String get vf45_snow_day_max_speed => 'viteză max';

  @override
  String get vf45_snow_day_time => 'timp';

  @override
  String get vf45_snow_day_segments => 'Porțiunile zilei';

  @override
  String get vf45_snow_day_tap_hint => 'atinge ⋯ ca să corectezi';

  @override
  String get vf45_snow_day_split_here => 'Împarte aici';

  @override
  String get vf45_snow_day_is_ascent => 'E urcare';

  @override
  String get vf45_snow_day_is_descent => 'E coborâre';

  @override
  String get vf45_snow_day_delete_segment => 'Șterge porțiunea';

  @override
  String get vf45_snow_day_save => 'Salvează ziua';

  @override
  String get vf45_slopes_subtitle => 'Pârtiile de pe Postăvarul';

  @override
  String get vf45_slopes_green => 'verde';

  @override
  String get vf45_slopes_blue => 'albastră';

  @override
  String get vf45_slopes_red => 'roșie';

  @override
  String get vf45_slopes_black => 'neagră';

  @override
  String get vf45_slopes_lifts => 'telecabină, teleschi';

  @override
  String get vf45_slopes_no_live => 'date din hartă, fără stare live';

  @override
  String get vf45_slopes_length => 'lungime';

  @override
  String get vf45_slopes_drop => 'diferență de nivel';

  @override
  String get vf45_slopes_start => 'start';

  @override
  String get vf45_slopes_open_note =>
      'Nu știm dacă e deschisă azi. Întreabă la stațiune.';

  @override
  String get vf45_slopes_navigate => 'Navighează până la start';

  @override
  String get getting_there_parking_prefix => 'Parcare';

  @override
  String get settings_language_and_units => 'Limbă și unități';

  @override
  String get emergency_primary_sos_label =>
      'Primul contact · îl anunțăm la SOS';
}
