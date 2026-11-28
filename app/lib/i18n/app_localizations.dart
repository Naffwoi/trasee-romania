import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_ca.dart';
import 'app_localizations_cs.dart';
import 'app_localizations_de.dart';
import 'app_localizations_en.dart';
import 'app_localizations_es.dart';
import 'app_localizations_eu.dart';
import 'app_localizations_fr.dart';
import 'app_localizations_hu.dart';
import 'app_localizations_it.dart';
import 'app_localizations_nl.dart';
import 'app_localizations_no.dart';
import 'app_localizations_pl.dart';
import 'app_localizations_pt.dart';
import 'app_localizations_ro.dart';
import 'app_localizations_ru.dart';
import 'app_localizations_zh.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'i18n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('ca'),
    Locale('cs'),
    Locale('de'),
    Locale('en'),
    Locale('es'),
    Locale('eu'),
    Locale('fr'),
    Locale('hu'),
    Locale('it'),
    Locale('nl'),
    Locale('no'),
    Locale('pl'),
    Locale('pt'),
    Locale('ro'),
    Locale('ru'),
    Locale('zh'),
  ];

  /// Standalone heading used in three places: the 'About' tab on the trail detail panel (about the trail), prefixed to a username as 'About <username>' on the account screen, and the settings entry and title of the screen about the app itself. Needs to read as a section heading in all of them.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get about;

  /// About screen: subtitle under the 'Discord' link.
  ///
  /// In en, this message translates to:
  /// **'Chat with the community'**
  String get about_discord_subtitle;

  /// About screen: subtitle under the 'GitHub' link.
  ///
  /// In en, this message translates to:
  /// **'Source code, issues and contributions'**
  String get about_github_subtitle;

  /// About screen: link to hiiko's own license on GitHub. Singular, as opposed to 'about_licenses' (the libraries' licenses).
  ///
  /// In en, this message translates to:
  /// **'License'**
  String get about_license;

  /// About screen: opens the list of licenses of the libraries the app uses.
  ///
  /// In en, this message translates to:
  /// **'Open source licenses'**
  String get about_licenses;

  /// About screen: link to the privacy policy website.
  ///
  /// In en, this message translates to:
  /// **'Privacy policy'**
  String get about_privacy_policy;

  /// About screen: opens the app bug report form on GitHub.
  ///
  /// In en, this message translates to:
  /// **'Report a bug'**
  String get about_report_bug;

  /// About screen: the installed app version below the logo. {version} is e.g. '0.1.0 (10)', the number in brackets being the build.
  ///
  /// In en, this message translates to:
  /// **'Version {version}'**
  String about_version(String version);

  /// No description provided for @appearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get appearance;

  /// No description provided for @account.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get account;

  /// Confirmation message in the delete account dialog requiring the user's password.
  ///
  /// In en, this message translates to:
  /// **'This deletes your account, hikes and photos for good. Enter your password to confirm.'**
  String get account_delete_confirm;

  /// No description provided for @account_privacy.
  ///
  /// In en, this message translates to:
  /// **'Account privacy'**
  String get account_privacy;

  /// No description provided for @add_bio.
  ///
  /// In en, this message translates to:
  /// **'Add Bio'**
  String get add_bio;

  /// No description provided for @add_waypoint.
  ///
  /// In en, this message translates to:
  /// **'Add Waypoint'**
  String get add_waypoint;

  /// Used two ways. (1) Label above the date picker that filters for trails dated after the chosen day. (2) Prefixed to a distance on the waypoint sheet as 'After 2.4 km', meaning how far along the trail the waypoint sits. Pick wording that works for both a date and a distance.
  ///
  /// In en, this message translates to:
  /// **'After'**
  String get after;

  /// Filter chip in global search meaning 'all result categories' (trails, lists, places and users together), as opposed to one specific category.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get all;

  /// No description provided for @altitude.
  ///
  /// In en, this message translates to:
  /// **'Altitude'**
  String get altitude;

  /// Noun. Heading and input placeholder for the filter that narrows trails to a specific author's username.
  ///
  /// In en, this message translates to:
  /// **'Author'**
  String get author;

  /// No description provided for @background_location_body.
  ///
  /// In en, this message translates to:
  /// **'hiiko collects location data in the background so your trail keeps recording when the screen is off or the app is closed. Your recorded track stays on your device until you choose to save the trail.\n\nAndroid only offers this in system settings: open Permissions → Location and choose \"Allow all the time\".'**
  String get background_location_body;

  /// No description provided for @background_location_confirm.
  ///
  /// In en, this message translates to:
  /// **'Open settings'**
  String get background_location_confirm;

  /// No description provided for @background_location_title.
  ///
  /// In en, this message translates to:
  /// **'Keep recording in the background'**
  String get background_location_title;

  /// No description provided for @basic_info.
  ///
  /// In en, this message translates to:
  /// **'Basic Info'**
  String get basic_info;

  /// Label above the date picker that filters for trails dated before the chosen day. Pairs with the 'after' string.
  ///
  /// In en, this message translates to:
  /// **'Before'**
  String get before;

  /// Byline preposition, rendered lowercase and immediately followed by a username: 'by alice'. Appears on trail cards, list cards and summit log entries. Not the standalone word 'by' in any other sense.
  ///
  /// In en, this message translates to:
  /// **'by'**
  String get by;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @discard.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get discard;

  /// No description provided for @discard_trail_confirm.
  ///
  /// In en, this message translates to:
  /// **'Discard this trail and its changes?'**
  String get discard_trail_confirm;

  /// No description provided for @card.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1 {Card} other {Cards}}'**
  String card(num n);

  /// No description provided for @categories.
  ///
  /// In en, this message translates to:
  /// **'Categories'**
  String get categories;

  /// No description provided for @category.
  ///
  /// In en, this message translates to:
  /// **'Category'**
  String get category;

  /// No description provided for @change_email.
  ///
  /// In en, this message translates to:
  /// **'Change email'**
  String get change_email;

  /// No description provided for @change_password.
  ///
  /// In en, this message translates to:
  /// **'Change password'**
  String get change_password;

  /// No description provided for @clear_all.
  ///
  /// In en, this message translates to:
  /// **'Clear all'**
  String get clear_all;

  /// No description provided for @close.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get close;

  /// No description provided for @comment.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1 {Comment} other {Comments}}'**
  String comment(num n);

  /// No description provided for @completed.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get completed;

  /// No description provided for @completion_status.
  ///
  /// In en, this message translates to:
  /// **'Completion Status'**
  String get completion_status;

  /// No description provided for @couldnt_start_navigation.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t start navigation. Check your connection and try again.'**
  String get couldnt_start_navigation;

  /// No description provided for @location_services_disabled.
  ///
  /// In en, this message translates to:
  /// **'Location services are disabled. Please enable GPS to use navigation.'**
  String get location_services_disabled;

  /// No description provided for @location_permission_denied.
  ///
  /// In en, this message translates to:
  /// **'Location permission is required for navigation.'**
  String get location_permission_denied;

  /// No description provided for @location_permission_permanently_denied.
  ///
  /// In en, this message translates to:
  /// **'Location permission is permanently denied. Please enable it in Settings.'**
  String get location_permission_permanently_denied;

  /// No description provided for @location_unavailable.
  ///
  /// In en, this message translates to:
  /// **'Unable to determine your location. Please try again.'**
  String get location_unavailable;

  /// No description provided for @copy_link.
  ///
  /// In en, this message translates to:
  /// **'Copy Link'**
  String get copy_link;

  /// No description provided for @create_waypoint.
  ///
  /// In en, this message translates to:
  /// **'Create waypoint'**
  String get create_waypoint;

  /// No description provided for @creation_date.
  ///
  /// In en, this message translates to:
  /// **'Creation date'**
  String get creation_date;

  /// No description provided for @current_password.
  ///
  /// In en, this message translates to:
  /// **'Current password'**
  String get current_password;

  /// No description provided for @danger_zone.
  ///
  /// In en, this message translates to:
  /// **'Danger zone'**
  String get danger_zone;

  /// Noun. Used as a sort option ('sort trails by date'), as the heading of the date-range filter sheet, and as the label of the date field in the trail form. A single neutral noun is needed for all three.
  ///
  /// In en, this message translates to:
  /// **'Date'**
  String get date;

  /// No description provided for @delete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get delete;

  /// No description provided for @not_now.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get not_now;

  /// Verb. Menu action that opens a downloaded trail from the library. Not the adjective 'open' and not the opposite of 'closed'.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get open;

  /// No description provided for @delete_trail_confirm.
  ///
  /// In en, this message translates to:
  /// **'Do you really want to delete this trail? This action cannot be undone.'**
  String get delete_trail_confirm;

  /// No description provided for @delete_blocked_while_uploading.
  ///
  /// In en, this message translates to:
  /// **'This trail is uploading right now. Wait for the upload to finish, then try again.'**
  String get delete_blocked_while_uploading;

  /// No description provided for @delete_unsynced_trail_confirm.
  ///
  /// In en, this message translates to:
  /// **'Delete this trail? It hasn\'t been uploaded yet, so this can\'t be undone.'**
  String get delete_unsynced_trail_confirm;

  /// No description provided for @delete_needs_connection.
  ///
  /// In en, this message translates to:
  /// **'This trail is already on the server. Connect to the internet to delete it.'**
  String get delete_needs_connection;

  /// No description provided for @description.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get description;

  /// No description provided for @difficult.
  ///
  /// In en, this message translates to:
  /// **'Difficult'**
  String get difficult;

  /// No description provided for @difficulty.
  ///
  /// In en, this message translates to:
  /// **'Difficulty'**
  String get difficulty;

  /// No description provided for @directions.
  ///
  /// In en, this message translates to:
  /// **'Directions'**
  String get directions;

  /// No description provided for @distance.
  ///
  /// In en, this message translates to:
  /// **'Distance'**
  String get distance;

  /// No description provided for @download.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get download;

  /// No description provided for @duration.
  ///
  /// In en, this message translates to:
  /// **'Duration'**
  String get duration;

  /// No description provided for @easy.
  ///
  /// In en, this message translates to:
  /// **'Easy'**
  String get easy;

  /// No description provided for @edit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get edit;

  /// No description provided for @edit_needs_connection.
  ///
  /// In en, this message translates to:
  /// **'Editing works on the server copy of this trail. Connect to the internet to edit it.'**
  String get edit_needs_connection;

  /// No description provided for @edit_waypoint.
  ///
  /// In en, this message translates to:
  /// **'Edit Waypoint'**
  String get edit_waypoint;

  /// Adjective appended in parentheses after a comment's timestamp to mark that the comment was changed after posting: '2 hours ago (edited)'. Rendered lowercase.
  ///
  /// In en, this message translates to:
  /// **'edited'**
  String get edited;

  /// No description provided for @elevation_gain.
  ///
  /// In en, this message translates to:
  /// **'Elevation Gain'**
  String get elevation_gain;

  /// No description provided for @elevation_loss.
  ///
  /// In en, this message translates to:
  /// **'Elevation Loss'**
  String get elevation_loss;

  /// No description provided for @elevation_profile.
  ///
  /// In en, this message translates to:
  /// **'Elevation Profile'**
  String get elevation_profile;

  /// No description provided for @email.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get email;

  /// No description provided for @email_not_unique.
  ///
  /// In en, this message translates to:
  /// **'This email address is already in use.'**
  String get email_not_unique;

  /// No description provided for @email_updated.
  ///
  /// In en, this message translates to:
  /// **'Email updated'**
  String get email_updated;

  /// No description provided for @error_deleting_trail.
  ///
  /// In en, this message translates to:
  /// **'Error deleting trail'**
  String get error_deleting_trail;

  /// No description provided for @error_reading_file.
  ///
  /// In en, this message translates to:
  /// **'Error reading file'**
  String get error_reading_file;

  /// No description provided for @error_saving_settings.
  ///
  /// In en, this message translates to:
  /// **'Error saving settings'**
  String get error_saving_settings;

  /// No description provided for @error_saving_trail.
  ///
  /// In en, this message translates to:
  /// **'Error saving trail'**
  String get error_saving_trail;

  /// No description provided for @error_updating_password.
  ///
  /// In en, this message translates to:
  /// **'Error updating password'**
  String get error_updating_password;

  /// No description provided for @explore.
  ///
  /// In en, this message translates to:
  /// **'Explore'**
  String get explore;

  /// No description provided for @exit_navigation.
  ///
  /// In en, this message translates to:
  /// **'Exit'**
  String get exit_navigation;

  /// No description provided for @stop_recording.
  ///
  /// In en, this message translates to:
  /// **'Stop recording'**
  String get stop_recording;

  /// Hint above the category chips on the trail filter screen. A long press removes a category from the selection.
  ///
  /// In en, this message translates to:
  /// **'Press and hold to deselect a category'**
  String get filter_category_deselect_hint;

  /// No description provided for @filter_tags.
  ///
  /// In en, this message translates to:
  /// **'Filter tags'**
  String get filter_tags;

  /// No description provided for @filter_trails.
  ///
  /// In en, this message translates to:
  /// **'Filter trails'**
  String get filter_trails;

  /// Used two ways. (1) Noun: label of the last row in the trail's waypoint timeline, marking the end of the trail. (2) Tooltip on the route planner's confirm action, meaning 'finish planning this route'. Prefer wording that carries both, or the noun sense if it must be one.
  ///
  /// In en, this message translates to:
  /// **'Finish'**
  String get finish;

  /// No description provided for @finish_disabled_hint.
  ///
  /// In en, this message translates to:
  /// **'Add at least 2 anchors to finish your route.'**
  String get finish_disabled_hint;

  /// No description provided for @follow.
  ///
  /// In en, this message translates to:
  /// **'Follow'**
  String get follow;

  /// No description provided for @followers.
  ///
  /// In en, this message translates to:
  /// **'Followers'**
  String get followers;

  /// No description provided for @following.
  ///
  /// In en, this message translates to:
  /// **'Following'**
  String get following;

  /// No description provided for @from_photos.
  ///
  /// In en, this message translates to:
  /// **'From Photos'**
  String get from_photos;

  /// No description provided for @help.
  ///
  /// In en, this message translates to:
  /// **'Help'**
  String get help;

  /// No description provided for @hiking.
  ///
  /// In en, this message translates to:
  /// **'Hiking'**
  String get hiking;

  /// No description provided for @home.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get home;

  /// Noun. Label of the icon picker field in the waypoint form — which symbol to show for this waypoint on the map.
  ///
  /// In en, this message translates to:
  /// **'Icon'**
  String get icon;

  /// No description provided for @imperial.
  ///
  /// In en, this message translates to:
  /// **'Imperial'**
  String get imperial;

  /// No description provided for @joined.
  ///
  /// In en, this message translates to:
  /// **'Joined'**
  String get joined;

  /// No description provided for @language.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get language;

  /// No description provided for @latitude.
  ///
  /// In en, this message translates to:
  /// **'Latitude'**
  String get latitude;

  /// No description provided for @like_status.
  ///
  /// In en, this message translates to:
  /// **'Like Status'**
  String get like_status;

  /// Adjective. Filter toggle that narrows the list to trails you have liked.
  ///
  /// In en, this message translates to:
  /// **'Liked'**
  String get liked;

  /// No description provided for @likes.
  ///
  /// In en, this message translates to:
  /// **'Likes'**
  String get likes;

  /// No description provided for @list.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1 {List} other {Lists}}'**
  String list(num n);

  /// No description provided for @location.
  ///
  /// In en, this message translates to:
  /// **'Location'**
  String get location;

  /// No description provided for @locations.
  ///
  /// In en, this message translates to:
  /// **'Locations'**
  String get locations;

  /// No description provided for @center_on_my_location.
  ///
  /// In en, this message translates to:
  /// **'Center on my location'**
  String get center_on_my_location;

  /// No description provided for @location_tracking_notification_title.
  ///
  /// In en, this message translates to:
  /// **'hiiko'**
  String get location_tracking_notification_title;

  /// No description provided for @location_tracking_notification_text.
  ///
  /// In en, this message translates to:
  /// **'Recording your trail'**
  String get location_tracking_notification_text;

  /// No description provided for @location_tracking_notification_text_navigating.
  ///
  /// In en, this message translates to:
  /// **'Navigating {trail}'**
  String location_tracking_notification_text_navigating(String trail);

  /// No description provided for @login.
  ///
  /// In en, this message translates to:
  /// **'Login'**
  String get login;

  /// No description provided for @logout.
  ///
  /// In en, this message translates to:
  /// **'Logout'**
  String get logout;

  /// No description provided for @longitude.
  ///
  /// In en, this message translates to:
  /// **'Longitude'**
  String get longitude;

  /// No description provided for @map.
  ///
  /// In en, this message translates to:
  /// **'Map'**
  String get map;

  /// No description provided for @metric.
  ///
  /// In en, this message translates to:
  /// **'Metric'**
  String get metric;

  /// No description provided for @moderate.
  ///
  /// In en, this message translates to:
  /// **'Moderate'**
  String get moderate;

  /// No description provided for @my_account.
  ///
  /// In en, this message translates to:
  /// **'My Account'**
  String get my_account;

  /// No description provided for @in_distance.
  ///
  /// In en, this message translates to:
  /// **'in {distance}'**
  String in_distance(String distance);

  /// Noun. Used as a sort option ('sort by name') and as the label of the trail name field in the trail form.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get name;

  /// No description provided for @navigate.
  ///
  /// In en, this message translates to:
  /// **'Navigate'**
  String get navigate;

  /// No description provided for @new_password.
  ///
  /// In en, this message translates to:
  /// **'New password'**
  String get new_password;

  /// No description provided for @new_password_success.
  ///
  /// In en, this message translates to:
  /// **'The new password has been set'**
  String get new_password_success;

  /// No description provided for @new_trail.
  ///
  /// In en, this message translates to:
  /// **'New Trail'**
  String get new_trail;

  /// No description provided for @trail_source_planner.
  ///
  /// In en, this message translates to:
  /// **'Open trail planner'**
  String get trail_source_planner;

  /// No description provided for @trail_source_import_error.
  ///
  /// In en, this message translates to:
  /// **'Could not import file'**
  String get trail_source_import_error;

  /// Shown when the user picks a non-GPX file for import while offline. Names the formats that need a connection and points at GPX as the offline-capable alternative.
  ///
  /// In en, this message translates to:
  /// **'Only GPX files can be imported offline'**
  String get trail_source_offline_import_error;

  /// No description provided for @no_comments_so_far.
  ///
  /// In en, this message translates to:
  /// **'No comments so far'**
  String get no_comments_so_far;

  /// No description provided for @no_data.
  ///
  /// In en, this message translates to:
  /// **'No data'**
  String get no_data;

  /// No description provided for @no_description_for_now.
  ///
  /// In en, this message translates to:
  /// **'No description for now'**
  String get no_description_for_now;

  /// No description provided for @no_gps_data_in_image.
  ///
  /// In en, this message translates to:
  /// **'No GPS data found in this photo.'**
  String get no_gps_data_in_image;

  /// No description provided for @no_preference.
  ///
  /// In en, this message translates to:
  /// **'No preference'**
  String get no_preference;

  /// No description provided for @no_trails_found.
  ///
  /// In en, this message translates to:
  /// **'No trails found'**
  String get no_trails_found;

  /// No description provided for @not_completed.
  ///
  /// In en, this message translates to:
  /// **'Not completed'**
  String get not_completed;

  /// No description provided for @notifications.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get notifications;

  /// No description provided for @only_me.
  ///
  /// In en, this message translates to:
  /// **'Only me'**
  String get only_me;

  /// Divider word between the email login form and the OAuth provider buttons on the login screen.
  ///
  /// In en, this message translates to:
  /// **'or'**
  String get or;

  /// No description provided for @own_trails_empty_body.
  ///
  /// In en, this message translates to:
  /// **'Trails you record or save offline appear here, and upload automatically once you\'re back online.'**
  String get own_trails_empty_body;

  /// No description provided for @own_trails_empty_title.
  ///
  /// In en, this message translates to:
  /// **'Nothing saved yet'**
  String get own_trails_empty_title;

  /// No description provided for @own_trails_offline_banner.
  ///
  /// In en, this message translates to:
  /// **'Offline — showing only trails on this device.'**
  String get own_trails_offline_banner;

  /// Label of the profile trail count card when the count comes from local storage (unsynced captures plus downloaded trails) because the device is offline.
  ///
  /// In en, this message translates to:
  /// **'Trails (on device)'**
  String get trails_on_device;

  /// No description provided for @pause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get pause;

  /// No description provided for @password.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get password;

  /// No description provided for @password_confirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm password'**
  String get password_confirm;

  /// No description provided for @passwords_must_match.
  ///
  /// In en, this message translates to:
  /// **'Passwords must match'**
  String get passwords_must_match;

  /// No description provided for @photo_copy_failed_toast.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1 {Trail saved, but 1 photo couldn\'t be saved.} other {Trail saved, but {count} photos couldn\'t be saved.}}'**
  String photo_copy_failed_toast(num count);

  /// No description provided for @photos.
  ///
  /// In en, this message translates to:
  /// **'Photos & Videos'**
  String get photos;

  /// No description provided for @photos_skipped_no_gps.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1 {1 photo skipped — no GPS data} other {{count} photos skipped — no GPS data}}'**
  String photos_skipped_no_gps(num count);

  /// No description provided for @privacy.
  ///
  /// In en, this message translates to:
  /// **'Privacy'**
  String get privacy;

  /// No description provided for @private.
  ///
  /// In en, this message translates to:
  /// **'Private'**
  String get private;

  /// No description provided for @profile.
  ///
  /// In en, this message translates to:
  /// **'Profile'**
  String get profile;

  /// No description provided for @public.
  ///
  /// In en, this message translates to:
  /// **'Public'**
  String get public;

  /// No description provided for @reached_end_of_trail.
  ///
  /// In en, this message translates to:
  /// **'You\'ve reached the end of the trail.'**
  String get reached_end_of_trail;

  /// No description provided for @register.
  ///
  /// In en, this message translates to:
  /// **'Register'**
  String get register;

  /// No description provided for @reorder_photos_hint.
  ///
  /// In en, this message translates to:
  /// **'Long-press and drag to reorder photos.'**
  String get reorder_photos_hint;

  /// Verb. Button that clears every active filter back to its default. Not 'restart' and not 'reset password'.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get reset;

  /// No description provided for @resume.
  ///
  /// In en, this message translates to:
  /// **'Resume'**
  String get resume;

  /// No description provided for @resume_navigation_prompt.
  ///
  /// In en, this message translates to:
  /// **'Resume navigation on {trail}?'**
  String resume_navigation_prompt(String trail);

  /// No description provided for @resume_recording_prompt.
  ///
  /// In en, this message translates to:
  /// **'Resume recording?'**
  String get resume_recording_prompt;

  /// No description provided for @route.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1 {Route} other {Routes}}'**
  String route(num n);

  /// No description provided for @follow_roads.
  ///
  /// In en, this message translates to:
  /// **'Follow roads'**
  String get follow_roads;

  /// No description provided for @follow_roads_description.
  ///
  /// In en, this message translates to:
  /// **'Snap the recorded path to the nearest roads and trails.'**
  String get follow_roads_description;

  /// No description provided for @recalculate_heights.
  ///
  /// In en, this message translates to:
  /// **'Recalculate heights'**
  String get recalculate_heights;

  /// No description provided for @recalculate_heights_description.
  ///
  /// In en, this message translates to:
  /// **'Replace recorded GPS elevation with more accurate values from the map.'**
  String get recalculate_heights_description;

  /// No description provided for @track_transform_failed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t adjust the track. Check your connection and try again.'**
  String get track_transform_failed;

  /// No description provided for @save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// No description provided for @search.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get search;

  /// No description provided for @search_for_trails_places.
  ///
  /// In en, this message translates to:
  /// **'Search for trails, lists, places'**
  String get search_for_trails_places;

  /// No description provided for @select_date.
  ///
  /// In en, this message translates to:
  /// **'Select date'**
  String get select_date;

  /// No description provided for @settings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settings;

  /// No description provided for @settings_notification_comment_mention.
  ///
  /// In en, this message translates to:
  /// **'Someone mentioned you in a comment'**
  String get settings_notification_comment_mention;

  /// No description provided for @settings_notification_list_share.
  ///
  /// In en, this message translates to:
  /// **'Someone shared a list with you'**
  String get settings_notification_list_share;

  /// No description provided for @settings_notification_new_follower.
  ///
  /// In en, this message translates to:
  /// **'You have a new follower'**
  String get settings_notification_new_follower;

  /// No description provided for @settings_notification_summit_log_create.
  ///
  /// In en, this message translates to:
  /// **'Someone created a summit log on your trail'**
  String get settings_notification_summit_log_create;

  /// No description provided for @settings_notification_summit_log_mention.
  ///
  /// In en, this message translates to:
  /// **'Someone mentioned you in a summit log'**
  String get settings_notification_summit_log_mention;

  /// No description provided for @settings_notification_trail_comment.
  ///
  /// In en, this message translates to:
  /// **'Someone left a comment on your trail'**
  String get settings_notification_trail_comment;

  /// No description provided for @settings_notification_trail_like.
  ///
  /// In en, this message translates to:
  /// **'Someone liked your trail'**
  String get settings_notification_trail_like;

  /// No description provided for @settings_notification_trail_mention.
  ///
  /// In en, this message translates to:
  /// **'Someone mentioned you in a trail'**
  String get settings_notification_trail_mention;

  /// No description provided for @settings_notification_trail_share.
  ///
  /// In en, this message translates to:
  /// **'Someone shared a trail with you'**
  String get settings_notification_trail_share;

  /// No description provided for @settings_privacy_account_private.
  ///
  /// In en, this message translates to:
  /// **'Only you can see your profile. You will not appear in search results. Other users cannot follow you or share trails with you. You can still publish trails or lists.'**
  String get settings_privacy_account_private;

  /// No description provided for @settings_privacy_account_public.
  ///
  /// In en, this message translates to:
  /// **'Everyone can see your profile. You appear in search results. Other users can follow you and share trails with you.'**
  String get settings_privacy_account_public;

  /// No description provided for @settings_privacy_lists_private.
  ///
  /// In en, this message translates to:
  /// **'Your lists are private by default. No one except you will be able to see them. You can change this setting at any point for individual lists.'**
  String get settings_privacy_lists_private;

  /// No description provided for @settings_privacy_lists_public.
  ///
  /// In en, this message translates to:
  /// **'Your lists are public by default. Everyone will be able to see them. You can change this setting at any point for individual lists.'**
  String get settings_privacy_lists_public;

  /// No description provided for @settings_privacy_trails_private.
  ///
  /// In en, this message translates to:
  /// **'Your trails are private by default. No one except you will be able to see them. You can change this setting at any point for individual trails.'**
  String get settings_privacy_trails_private;

  /// No description provided for @settings_privacy_trails_public.
  ///
  /// In en, this message translates to:
  /// **'Your trails are public by default. Everyone will be able to see them. You can change this setting at any point for individual trails.'**
  String get settings_privacy_trails_public;

  /// No description provided for @share.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get share;

  /// No description provided for @share_profile.
  ///
  /// In en, this message translates to:
  /// **'Share profile'**
  String get share_profile;

  /// Adjective. Filter toggle that narrows the list to trails other users have shared with you.
  ///
  /// In en, this message translates to:
  /// **'Shared'**
  String get shared;

  /// App shortcut shown when long-pressing the app icon on the home screen (Android) or Home Screen (iOS); opens the screen to plan, record or import a new trail. Keep it short: launchers truncate shortcut labels after about 10 to 25 characters.
  ///
  /// In en, this message translates to:
  /// **'New trail'**
  String get shortcut_new_trail;

  /// No description provided for @show_on_map.
  ///
  /// In en, this message translates to:
  /// **'Show on map'**
  String get show_on_map;

  /// No description provided for @signout_unsynced_warning.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1 {You have 1 trail not uploaded yet. Signing out won\'t delete it — it\'ll be here when you sign back in — but it won\'t upload until then.} other {You have {count} trails not uploaded yet. Signing out won\'t delete them — they\'ll be here when you sign back in — but they won\'t upload until then.}}'**
  String signout_unsynced_warning(num count);

  /// No description provided for @slogan.
  ///
  /// In en, this message translates to:
  /// **'Your trails. Your data. Your server.'**
  String get slogan;

  /// Button label that opens the sort options for a trail or list collection. Verb or noun, whichever reads better as a short button.
  ///
  /// In en, this message translates to:
  /// **'Sort'**
  String get sort;

  /// Noun. Label of the current-speed readout on the live navigation screen.
  ///
  /// In en, this message translates to:
  /// **'Speed'**
  String get speed;

  /// Noun. Label of the first row in the trail's waypoint timeline, marking the trailhead. Not the verb 'to start'.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get start;

  /// Label for the subcategories filter section
  ///
  /// In en, this message translates to:
  /// **'Subcategories'**
  String get subcategories;

  /// No description provided for @summit_book.
  ///
  /// In en, this message translates to:
  /// **'Summit Book'**
  String get summit_book;

  /// No description provided for @sync_discard_draft_confirm.
  ///
  /// In en, this message translates to:
  /// **'Delete this recording? It hasn\'t been uploaded anywhere.'**
  String get sync_discard_draft_confirm;

  /// No description provided for @sync_draft.
  ///
  /// In en, this message translates to:
  /// **'Draft'**
  String get sync_draft;

  /// No description provided for @sync_failed.
  ///
  /// In en, this message translates to:
  /// **'Upload failed · Tap to retry'**
  String get sync_failed;

  /// No description provided for @sync_pending.
  ///
  /// In en, this message translates to:
  /// **'Waiting to upload'**
  String get sync_pending;

  /// No description provided for @sync_section_failed_body.
  ///
  /// In en, this message translates to:
  /// **'The upload didn\'t go through. Try again.'**
  String get sync_section_failed_body;

  /// No description provided for @sync_section_pending_online_body.
  ///
  /// In en, this message translates to:
  /// **'Uploads automatically in a moment.'**
  String get sync_section_pending_online_body;

  /// No description provided for @sync_section_uploading_body.
  ///
  /// In en, this message translates to:
  /// **'Sending this trail to your server.'**
  String get sync_section_uploading_body;

  /// No description provided for @sync_section_draft_body.
  ///
  /// In en, this message translates to:
  /// **'This recording is only on this device.'**
  String get sync_section_draft_body;

  /// No description provided for @sync_section_draft_title.
  ///
  /// In en, this message translates to:
  /// **'Not uploaded yet'**
  String get sync_section_draft_title;

  /// No description provided for @sync_section_failed_title.
  ///
  /// In en, this message translates to:
  /// **'Upload failed'**
  String get sync_section_failed_title;

  /// No description provided for @sync_section_pending_offline_body.
  ///
  /// In en, this message translates to:
  /// **'Uploads when you\'re back online'**
  String get sync_section_pending_offline_body;

  /// No description provided for @sync_section_retry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get sync_section_retry;

  /// No description provided for @sync_section_upload.
  ///
  /// In en, this message translates to:
  /// **'Upload'**
  String get sync_section_upload;

  /// No description provided for @sync_section_upload_now.
  ///
  /// In en, this message translates to:
  /// **'Upload now'**
  String get sync_section_upload_now;

  /// No description provided for @sync_uploading.
  ///
  /// In en, this message translates to:
  /// **'Uploading…'**
  String get sync_uploading;

  /// No description provided for @tags.
  ///
  /// In en, this message translates to:
  /// **'Tags'**
  String get tags;

  /// No description provided for @theme_dark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get theme_dark;

  /// No description provided for @theme_light.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get theme_light;

  /// No description provided for @theme_system.
  ///
  /// In en, this message translates to:
  /// **'Follow system'**
  String get theme_system;

  /// No description provided for @time_in_motion.
  ///
  /// In en, this message translates to:
  /// **'Time in Motion'**
  String get time_in_motion;

  /// No description provided for @trail.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1 {Trail} other {Trails}}'**
  String trail(num n);

  /// No description provided for @trail_saved_successfully.
  ///
  /// In en, this message translates to:
  /// **'Trail saved successfully'**
  String get trail_saved_successfully;

  /// No description provided for @trail_not_on_this_device.
  ///
  /// In en, this message translates to:
  /// **'This trail is no longer on this device.'**
  String get trail_not_on_this_device;

  /// No description provided for @trail_uploaded_reopen_to_edit.
  ///
  /// In en, this message translates to:
  /// **'This trail finished uploading. Re-open it from your trails to keep editing.'**
  String get trail_uploaded_reopen_to_edit;

  /// No description provided for @some_waypoints_failed_to_save.
  ///
  /// In en, this message translates to:
  /// **'Trail saved, but some waypoints failed to save'**
  String get some_waypoints_failed_to_save;

  /// No description provided for @units.
  ///
  /// In en, this message translates to:
  /// **'Units'**
  String get units;

  /// No description provided for @users.
  ///
  /// In en, this message translates to:
  /// **'Users'**
  String get users;

  /// No description provided for @username.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get username;

  /// No description provided for @username_not_unique.
  ///
  /// In en, this message translates to:
  /// **'This username is already taken. Please try another.'**
  String get username_not_unique;

  /// No description provided for @visibilty_status.
  ///
  /// In en, this message translates to:
  /// **'Visibility status'**
  String get visibilty_status;

  /// Noun naming a notification delivery channel: notifications shown in the web app, as opposed to push notifications on the phone. Appears as a toggle label under each notification type.
  ///
  /// In en, this message translates to:
  /// **'Web'**
  String get web;

  /// No description provided for @waypoints.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1 {Waypoint} other {Waypoints}}'**
  String waypoints(num n);

  /// No description provided for @wrong_username_or_password.
  ///
  /// In en, this message translates to:
  /// **'Wrong username or password'**
  String get wrong_username_or_password;

  /// No description provided for @oauth_provider_unavailable.
  ///
  /// In en, this message translates to:
  /// **'This server no longer offers this sign-in option.'**
  String get oauth_provider_unavailable;

  /// No description provided for @oauth_login_rate_limited.
  ///
  /// In en, this message translates to:
  /// **'Too many sign-in attempts from your network. Try again in a minute.'**
  String get oauth_login_rate_limited;

  /// No description provided for @oauth_login_rate_limited_seconds.
  ///
  /// In en, this message translates to:
  /// **'Too many sign-in attempts from your network. Try again in {seconds, plural, =1{1 second} other{{seconds} seconds}}.'**
  String oauth_login_rate_limited_seconds(int seconds);

  /// No description provided for @oauth_login_server_unavailable.
  ///
  /// In en, this message translates to:
  /// **'The server is temporarily unavailable. Try signing in again later.'**
  String get oauth_login_server_unavailable;

  /// No description provided for @oauth_login_rejected.
  ///
  /// In en, this message translates to:
  /// **'The server could not start this sign-in. Try again, and update the app if it keeps failing.'**
  String get oauth_login_rejected;

  /// No description provided for @server_incompatible_title.
  ///
  /// In en, this message translates to:
  /// **'Server not supported'**
  String get server_incompatible_title;

  /// No description provided for @server_incompatible.
  ///
  /// In en, this message translates to:
  /// **'This server runs a version of hiiko that the app does not support. Signing in becomes possible once it is updated.'**
  String get server_incompatible;

  /// No description provided for @server_incompatible_version.
  ///
  /// In en, this message translates to:
  /// **'Server version: {version}'**
  String server_incompatible_version(String version);

  /// No description provided for @you_have_arrived.
  ///
  /// In en, this message translates to:
  /// **'You\'ve arrived'**
  String get you_have_arrived;

  /// No description provided for @settings_categories_confirm_disable_title.
  ///
  /// In en, this message translates to:
  /// **'Hide this category?'**
  String get settings_categories_confirm_disable_title;

  /// No description provided for @settings_categories_confirm_disable_subcategory_title.
  ///
  /// In en, this message translates to:
  /// **'Hide this subcategory?'**
  String get settings_categories_confirm_disable_subcategory_title;

  /// No description provided for @settings_categories_confirm_disable_body.
  ///
  /// In en, this message translates to:
  /// **'{count} of your trails use this category. They will stay published but this filter will be hidden.'**
  String settings_categories_confirm_disable_body(int count);

  /// No description provided for @settings_categories_confirm_view_trails.
  ///
  /// In en, this message translates to:
  /// **'View trails'**
  String get settings_categories_confirm_view_trails;

  /// No description provided for @settings_categories_confirm_disable_confirm.
  ///
  /// In en, this message translates to:
  /// **'Disable anyway'**
  String get settings_categories_confirm_disable_confirm;

  /// No description provided for @settings_categories_empty_title.
  ///
  /// In en, this message translates to:
  /// **'No subcategories'**
  String get settings_categories_empty_title;

  /// No description provided for @settings_categories_empty_body.
  ///
  /// In en, this message translates to:
  /// **'This category has no subcategories to configure.'**
  String get settings_categories_empty_body;

  /// No description provided for @settings_categories_reorder_hint.
  ///
  /// In en, this message translates to:
  /// **'Categories control which trail types you see and in what order. Turn one off to hide it as a filter — your trails stay published, they just won\'t appear under that category. Tap a category to manage its subcategories individually.\n\nTo change the order, press and hold a row, then drag it to a new position. The order you set here is reflected everywhere categories are shown.'**
  String get settings_categories_reorder_hint;

  /// No description provided for @something_went_wrong.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong'**
  String get something_went_wrong;

  /// No description provided for @technical_details.
  ///
  /// In en, this message translates to:
  /// **'Technical Details'**
  String get technical_details;

  /// No description provided for @link.
  ///
  /// In en, this message translates to:
  /// **'Link'**
  String get link;

  /// No description provided for @url.
  ///
  /// In en, this message translates to:
  /// **'URL'**
  String get url;

  /// No description provided for @open_in_new_tab.
  ///
  /// In en, this message translates to:
  /// **'Open in new tab'**
  String get open_in_new_tab;

  /// No description provided for @remove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get remove;

  /// No description provided for @remove_download_confirm_body.
  ///
  /// In en, this message translates to:
  /// **'This removes the downloaded copy from this device. The trail itself is not deleted — you\'ll need to download it again to use it offline.'**
  String get remove_download_confirm_body;

  /// Verb. Confirm button in the rich text editor's link dialog — applies the entered link to the selected text.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get apply;

  /// No description provided for @add_at_least_2_anchors_hint.
  ///
  /// In en, this message translates to:
  /// **'Add at least 2 anchors to see the elevation profile.'**
  String get add_at_least_2_anchors_hint;

  /// No description provided for @reverse_direction.
  ///
  /// In en, this message translates to:
  /// **'Reverse direction'**
  String get reverse_direction;

  /// No description provided for @delete_all.
  ///
  /// In en, this message translates to:
  /// **'Delete all'**
  String get delete_all;

  /// No description provided for @auto_routing.
  ///
  /// In en, this message translates to:
  /// **'Auto-routing'**
  String get auto_routing;

  /// No description provided for @auto_routing_hint.
  ///
  /// In en, this message translates to:
  /// **'Automatically follow roads and paths between anchors.'**
  String get auto_routing_hint;

  /// No description provided for @travel_profile.
  ///
  /// In en, this message translates to:
  /// **'Travel profile'**
  String get travel_profile;

  /// Shown in place of the elevation chart when a trail has too few points with elevation. The track itself may still exist.
  ///
  /// In en, this message translates to:
  /// **'No elevation data'**
  String get no_elevation_data;

  /// No description provided for @available_offline.
  ///
  /// In en, this message translates to:
  /// **'Available offline'**
  String get available_offline;

  /// No description provided for @search_for_a_location.
  ///
  /// In en, this message translates to:
  /// **'Search for a location'**
  String get search_for_a_location;

  /// No description provided for @no_results_for_query.
  ///
  /// In en, this message translates to:
  /// **'No results for \"{query}\"'**
  String no_results_for_query(String query);

  /// Button label that opens the filter options for a trail collection. Verb or noun, whichever reads better as a short button.
  ///
  /// In en, this message translates to:
  /// **'Filter'**
  String get filter;

  /// No description provided for @no_bio_yet.
  ///
  /// In en, this message translates to:
  /// **'No bio yet.'**
  String get no_bio_yet;

  /// Button label that expands a truncated profile bio to its full text
  ///
  /// In en, this message translates to:
  /// **'Show more'**
  String get show_more;

  /// Button label that collapses an expanded profile bio back to its truncated form
  ///
  /// In en, this message translates to:
  /// **'Show less'**
  String get show_less;

  /// No description provided for @feed.
  ///
  /// In en, this message translates to:
  /// **'Feed'**
  String get feed;

  /// Shown under the Feed heading on your own profile when it has no activity yet. A New Trail button follows it.
  ///
  /// In en, this message translates to:
  /// **'You have no activity yet.'**
  String get profile_feed_empty_own;

  /// Shown under the Feed heading on another user profile when it has no activity yet.
  ///
  /// In en, this message translates to:
  /// **'{username} has no activity yet.'**
  String profile_feed_empty_other(String username);

  /// No description provided for @find_people.
  ///
  /// In en, this message translates to:
  /// **'Find people'**
  String get find_people;

  /// No description provided for @profile_trails_empty_other_title.
  ///
  /// In en, this message translates to:
  /// **'No public trails yet'**
  String get profile_trails_empty_other_title;

  /// No description provided for @profile_trails_empty_other_body.
  ///
  /// In en, this message translates to:
  /// **'Trails {username} makes public will appear here.'**
  String profile_trails_empty_other_body(String username);

  /// No description provided for @profile_lists_empty_own_title.
  ///
  /// In en, this message translates to:
  /// **'No lists yet'**
  String get profile_lists_empty_own_title;

  /// No description provided for @profile_lists_empty_own_body.
  ///
  /// In en, this message translates to:
  /// **'Lists group trails into collections, like a multi-day trek or your local favorites. You can create them in the web app.'**
  String get profile_lists_empty_own_body;

  /// No description provided for @profile_lists_empty_other_title.
  ///
  /// In en, this message translates to:
  /// **'No public lists yet'**
  String get profile_lists_empty_other_title;

  /// No description provided for @profile_lists_empty_other_body.
  ///
  /// In en, this message translates to:
  /// **'Lists {username} makes public will appear here.'**
  String profile_lists_empty_other_body(String username);

  /// No description provided for @profile_following_empty_title.
  ///
  /// In en, this message translates to:
  /// **'Not following anyone yet'**
  String get profile_following_empty_title;

  /// No description provided for @profile_following_empty_own_body.
  ///
  /// In en, this message translates to:
  /// **'Follow people to stay up to date with their newest public trails, including people on other instances.'**
  String get profile_following_empty_own_body;

  /// No description provided for @profile_following_empty_other_body.
  ///
  /// In en, this message translates to:
  /// **'Accounts {username} follows will appear here.'**
  String profile_following_empty_other_body(String username);

  /// No description provided for @profile_followers_empty_title.
  ///
  /// In en, this message translates to:
  /// **'No followers yet'**
  String get profile_followers_empty_title;

  /// No description provided for @profile_followers_empty_own_body.
  ///
  /// In en, this message translates to:
  /// **'People who follow you will appear here and stay up to date with your newest public trails.'**
  String get profile_followers_empty_own_body;

  /// No description provided for @profile_followers_empty_other_body.
  ///
  /// In en, this message translates to:
  /// **'People who follow {username} will appear here.'**
  String profile_followers_empty_other_body(String username);

  /// No description provided for @library_empty_title.
  ///
  /// In en, this message translates to:
  /// **'No downloaded trails'**
  String get library_empty_title;

  /// No description provided for @library_empty_body.
  ///
  /// In en, this message translates to:
  /// **'Trails you download are kept here so you can open them offline.'**
  String get library_empty_body;

  /// No description provided for @library_empty_search_body.
  ///
  /// In en, this message translates to:
  /// **'Try a different search term or clear your filters.'**
  String get library_empty_search_body;

  /// No description provided for @search_location.
  ///
  /// In en, this message translates to:
  /// **'Search location'**
  String get search_location;

  /// No description provided for @search_library.
  ///
  /// In en, this message translates to:
  /// **'Search library…'**
  String get search_library;

  /// No description provided for @language_and_units.
  ///
  /// In en, this message translates to:
  /// **'{language} & {units}'**
  String language_and_units(String language, String units);

  /// No description provided for @edit_route.
  ///
  /// In en, this message translates to:
  /// **'Edit route'**
  String get edit_route;

  /// No description provided for @undo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get undo;

  /// No description provided for @redo.
  ///
  /// In en, this message translates to:
  /// **'Redo'**
  String get redo;

  /// No description provided for @bold.
  ///
  /// In en, this message translates to:
  /// **'Bold'**
  String get bold;

  /// No description provided for @italic.
  ///
  /// In en, this message translates to:
  /// **'Italic'**
  String get italic;

  /// No description provided for @underline.
  ///
  /// In en, this message translates to:
  /// **'Underline'**
  String get underline;

  /// No description provided for @bullet_list.
  ///
  /// In en, this message translates to:
  /// **'Bullet list'**
  String get bullet_list;

  /// No description provided for @ordered_list.
  ///
  /// In en, this message translates to:
  /// **'Ordered list'**
  String get ordered_list;

  /// No description provided for @blockquote.
  ///
  /// In en, this message translates to:
  /// **'Blockquote'**
  String get blockquote;

  /// No description provided for @library.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get library;

  /// No description provided for @settings_offline_regions_title.
  ///
  /// In en, this message translates to:
  /// **'Offline maps'**
  String get settings_offline_regions_title;

  /// No description provided for @regions_search_hint.
  ///
  /// In en, this message translates to:
  /// **'Search regions'**
  String get regions_search_hint;

  /// No description provided for @regions_update_available.
  ///
  /// In en, this message translates to:
  /// **'Update available'**
  String get regions_update_available;

  /// No description provided for @regions_update_action.
  ///
  /// In en, this message translates to:
  /// **'Update'**
  String get regions_update_action;

  /// No description provided for @regions_retry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get regions_retry;

  /// No description provided for @regions_not_yet_available.
  ///
  /// In en, this message translates to:
  /// **'Not yet available'**
  String get regions_not_yet_available;

  /// No description provided for @regions_build_failed.
  ///
  /// In en, this message translates to:
  /// **'Build failed'**
  String get regions_build_failed;

  /// No description provided for @regions_delete_confirm_title.
  ///
  /// In en, this message translates to:
  /// **'Delete {name}?'**
  String regions_delete_confirm_title(String name);

  /// No description provided for @regions_delete_confirm_body.
  ///
  /// In en, this message translates to:
  /// **'This removes the downloaded map and elevation data for this region. You\'ll need to download it again to use it offline.'**
  String get regions_delete_confirm_body;

  /// No description provided for @regions_delete_confirm_action.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get regions_delete_confirm_action;

  /// No description provided for @regions_disk_usage_summary.
  ///
  /// In en, this message translates to:
  /// **'{size} used across {count} downloaded region(s)'**
  String regions_disk_usage_summary(String size, num count);

  /// No description provided for @regions_empty_search_title.
  ///
  /// In en, this message translates to:
  /// **'No matching regions'**
  String get regions_empty_search_title;

  /// No description provided for @regions_empty_search_body.
  ///
  /// In en, this message translates to:
  /// **'Try a different search term.'**
  String get regions_empty_search_body;

  /// No description provided for @regions_empty_catalog_title.
  ///
  /// In en, this message translates to:
  /// **'No offline regions available'**
  String get regions_empty_catalog_title;

  /// No description provided for @regions_empty_catalog_body.
  ///
  /// In en, this message translates to:
  /// **'Ask your hiiko instance administrator to configure downloadable regions.'**
  String get regions_empty_catalog_body;

  /// No description provided for @regions_vector_tile_title.
  ///
  /// In en, this message translates to:
  /// **'Vector'**
  String get regions_vector_tile_title;

  /// No description provided for @regions_dem_tile_title.
  ///
  /// In en, this message translates to:
  /// **'Elevation data'**
  String get regions_dem_tile_title;

  /// No description provided for @regions_download_failed.
  ///
  /// In en, this message translates to:
  /// **'Download failed'**
  String get regions_download_failed;

  /// No description provided for @regions_dem_locked_subtitle.
  ///
  /// In en, this message translates to:
  /// **'Download map data first'**
  String get regions_dem_locked_subtitle;

  /// No description provided for @regions_offline_unavailable_title.
  ///
  /// In en, this message translates to:
  /// **'Can\'t load regions'**
  String get regions_offline_unavailable_title;

  /// No description provided for @regions_offline_unavailable_body.
  ///
  /// In en, this message translates to:
  /// **'Connect to the internet to browse and manage downloadable regions.'**
  String get regions_offline_unavailable_body;

  /// No description provided for @regions_map_geometry_failed.
  ///
  /// In en, this message translates to:
  /// **'Could not load region outline'**
  String get regions_map_geometry_failed;

  /// No description provided for @regions_map_back_label.
  ///
  /// In en, this message translates to:
  /// **'Back to regions'**
  String get regions_map_back_label;

  /// No description provided for @regions_group_expand_label.
  ///
  /// In en, this message translates to:
  /// **'Expand {name}'**
  String regions_group_expand_label(String name);

  /// No description provided for @regions_group_collapse_label.
  ///
  /// In en, this message translates to:
  /// **'Collapse {name}'**
  String regions_group_collapse_label(String name);

  /// Title shown by the shared offline takeover state (map, list, profile) when the backend is unreachable.
  ///
  /// In en, this message translates to:
  /// **'You\'re offline'**
  String get offline_title;

  /// Retry button label on the shared offline takeover state.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get offline_try_again;

  /// Body copy for the map screen's offline takeover.
  ///
  /// In en, this message translates to:
  /// **'Connect to the internet to load the map. Downloaded trails are still available.'**
  String get offline_map_body;

  /// Body copy for the list screen's offline takeover.
  ///
  /// In en, this message translates to:
  /// **'Connect to the internet to load lists.'**
  String get offline_list_body;

  /// Body copy for the profile screen's offline takeover of network-only sections.
  ///
  /// In en, this message translates to:
  /// **'Connect to the internet to load your full profile.'**
  String get offline_profile_body;

  /// No description provided for @offline_settings_banner.
  ///
  /// In en, this message translates to:
  /// **'You\'re offline. Settings are read-only until you reconnect.'**
  String get offline_settings_banner;

  /// No description provided for @offline_action_unavailable.
  ///
  /// In en, this message translates to:
  /// **'You\'re offline — try again once you\'re back online.'**
  String get offline_action_unavailable;

  /// Body copy for the categories and subcategories settings screens' offline state.
  ///
  /// In en, this message translates to:
  /// **'Connect to the internet to manage categories.'**
  String get offline_categories_body;

  /// Body copy shown inside the map screen's draggable trail-results sheet when offline.
  ///
  /// In en, this message translates to:
  /// **'Connect to the internet to search for trails. Downloaded trails are still available.'**
  String get offline_trail_search_body;

  /// Heading of the map screen panel shown after tapping an empty spot on the map.
  ///
  /// In en, this message translates to:
  /// **'Selected location'**
  String get selected_location;

  /// Body of the map screen's selected-location panel. distance is pre-formatted with its unit, e.g. '2.40 km' or '350 m'.
  ///
  /// In en, this message translates to:
  /// **'{distance} from your location'**
  String distance_from_your_location(String distance);

  /// Button in the map screen's selected-location panel that opens the route planner centered on that location.
  ///
  /// In en, this message translates to:
  /// **'Plan route from here'**
  String get plan_route_from_here;

  /// Heading above the search history shown on the search screens while the query is empty.
  ///
  /// In en, this message translates to:
  /// **'Recent searches'**
  String get recent_searches;

  /// Tooltip of the trashcan next to the search history heading, and title of its confirmation dialog.
  ///
  /// In en, this message translates to:
  /// **'Clear search history'**
  String get clear_search_history;

  /// Body of the dialog confirming that the whole search history is removed.
  ///
  /// In en, this message translates to:
  /// **'Remove all recent searches?'**
  String get clear_search_history_confirm;

  /// No description provided for @nav_remaining.
  ///
  /// In en, this message translates to:
  /// **'Remaining'**
  String get nav_remaining;

  /// No description provided for @nav_arrival.
  ///
  /// In en, this message translates to:
  /// **'Arrival'**
  String get nav_arrival;

  /// No description provided for @nav_climb_left.
  ///
  /// In en, this message translates to:
  /// **'Climb left'**
  String get nav_climb_left;

  /// Second tab label in the group hike sheet for scheduling a future hike.
  ///
  /// In en, this message translates to:
  /// **'Schedule a hike'**
  String get group_tab_plan;

  /// Line in a shared hike invite message containing the join code.
  ///
  /// In en, this message translates to:
  /// **'Group code: {code}'**
  String group_code_share(String code);

  /// Title of the group card on the trail source selection screen.
  ///
  /// In en, this message translates to:
  /// **'Go with friends'**
  String get trail_source_group_title;

  /// Button label to capture a trail report photo with the camera.
  ///
  /// In en, this message translates to:
  /// **'Take a photo'**
  String get report_take_photo;

  /// Chip label on the navigation screen toggling low-power GPS mode.
  ///
  /// In en, this message translates to:
  /// **'Battery saver'**
  String get nav_battery_saver;

  /// Short label and tooltip for the group action button.
  ///
  /// In en, this message translates to:
  /// **'Group'**
  String get nav_group_short;

  /// Heading of the weather section on the trail detail screen.
  ///
  /// In en, this message translates to:
  /// **'Weather on the trail'**
  String get trail_weather_title;

  /// Heading of the trailhead street preview section on the trail detail screen.
  ///
  /// In en, this message translates to:
  /// **'Getting to the start'**
  String get trail_access_title;

  /// Toggle button label revealing local county/municipal Salvamont phone numbers.
  ///
  /// In en, this message translates to:
  /// **'Other Salvamont numbers ({count})'**
  String salvamont_more_numbers(int count);

  /// Title of the bottom sheet asking whether to end navigation or recording.
  ///
  /// In en, this message translates to:
  /// **'Finished your hike?'**
  String get nav_exit_title;

  /// Destructive button label in the navigation exit sheet to exit without saving the recorded hike.
  ///
  /// In en, this message translates to:
  /// **'Exit without saving'**
  String get nav_exit_discard;

  /// Primary button label in the navigation exit sheet when there is no recorded track to save.
  ///
  /// In en, this message translates to:
  /// **'Exit navigation'**
  String get nav_exit_leave;

  /// Dismiss button label in the navigation exit sheet to resume the hike.
  ///
  /// In en, this message translates to:
  /// **'Keep going'**
  String get nav_exit_continue;

  /// Notification title shown when the hiker has been off the trail past the dwell threshold.
  ///
  /// In en, this message translates to:
  /// **'You left the trail'**
  String get off_trail_title;

  /// Notification body showing the distance back to the trail in meters.
  ///
  /// In en, this message translates to:
  /// **'The trail is {meters} m away'**
  String off_trail_body(int meters);

  /// Short confirmation message when the hiker rejoins the trail after an off-trail alert.
  ///
  /// In en, this message translates to:
  /// **'You\'re back on the trail'**
  String get off_trail_back;

  /// Button label to silence off-trail alerts during a deliberate detour.
  ///
  /// In en, this message translates to:
  /// **'I know, I\'m going this way'**
  String get off_trail_snooze;

  /// Menu item in the navigation overflow sheet to open map layers.
  ///
  /// In en, this message translates to:
  /// **'Map layers'**
  String get nav_map_layers;

  /// Menu item in the navigation overflow sheet to open Peak Finder.
  ///
  /// In en, this message translates to:
  /// **'Which peak is that?'**
  String get nav_peak_finder;

  /// Placeholder text shown in the SOS dialog when no GPS position is available yet.
  ///
  /// In en, this message translates to:
  /// **'Finding your location…'**
  String get sos_locating;

  /// Label shown in the SOS dialog when displaying a fallback last-known position instead of a live GPS fix.
  ///
  /// In en, this message translates to:
  /// **'Last known location (approximate)'**
  String get sos_location_approximate;

  /// Primary button on the welcome screen allowing the user to browse and use the app without signing in.
  ///
  /// In en, this message translates to:
  /// **'Continue without an account'**
  String get welcome_continue_guest;

  /// Button on the welcome screen to sign in to an existing account.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get welcome_sign_in;

  /// Button on the welcome screen to create a new account.
  ///
  /// In en, this message translates to:
  /// **'Create account'**
  String get welcome_create_account;

  /// Short tagline shown on the welcome screen.
  ///
  /// In en, this message translates to:
  /// **'Trails, navigation and SOS for Romania\'s mountains'**
  String get welcome_tagline;

  /// Title of the prompt explaining that an account is required for a social or publishing action.
  ///
  /// In en, this message translates to:
  /// **'You need an account'**
  String get account_needed_title;

  /// Reason shown when a guest tries to publish a trail or hike.
  ///
  /// In en, this message translates to:
  /// **'Create an account to publish your hike.'**
  String get account_needed_publish;

  /// Reason shown when a guest tries to like or favourite a trail.
  ///
  /// In en, this message translates to:
  /// **'Create an account to save favourites everywhere.'**
  String get account_needed_like;

  /// Reason shown when a guest tries to follow another user.
  ///
  /// In en, this message translates to:
  /// **'Create an account to follow other hikers.'**
  String get account_needed_follow;

  /// Reason shown when a guest tries to create a live hiking group.
  ///
  /// In en, this message translates to:
  /// **'Create an account to start a group.'**
  String get account_needed_group;

  /// Explanation shown on the signed-out profile tab.
  ///
  /// In en, this message translates to:
  /// **'Create an account to see your hikes and stats.'**
  String get account_needed_profile;

  /// Dismiss button on the account-required prompt.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get account_not_now;

  /// Title of the account registration screen.
  ///
  /// In en, this message translates to:
  /// **'Create account'**
  String get register_title;

  /// Label for the display name field on registration and profile screens.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get register_display_name;

  /// Label for the email input field on registration.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get register_email;

  /// Label for the password input field on registration.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get register_password;

  /// Helper hint for minimum password length on registration.
  ///
  /// In en, this message translates to:
  /// **'At least 8 characters'**
  String get register_password_hint;

  /// Checkbox label for accepting the Terms during registration.
  ///
  /// In en, this message translates to:
  /// **'I agree to the Terms'**
  String get register_accept_terms;

  /// Checkbox label for acknowledging the Privacy policy during registration.
  ///
  /// In en, this message translates to:
  /// **'I have read the Privacy policy'**
  String get register_accept_privacy;

  /// Submit button label on the registration screen.
  ///
  /// In en, this message translates to:
  /// **'Create account'**
  String get register_submit;

  /// Message shown after registration asking the user to verify their email.
  ///
  /// In en, this message translates to:
  /// **'Check your email to confirm the account.'**
  String get register_check_email;

  /// Heading on the re-consent screen when legal documents have a newer version.
  ///
  /// In en, this message translates to:
  /// **'Our policies changed'**
  String get consent_updated_title;

  /// Confirm button on the updated policies consent screen.
  ///
  /// In en, this message translates to:
  /// **'I agree'**
  String get consent_accept;

  /// Title and link label for the Privacy policy document.
  ///
  /// In en, this message translates to:
  /// **'Privacy policy'**
  String get legal_privacy;

  /// Title and link label for the Terms document.
  ///
  /// In en, this message translates to:
  /// **'Terms'**
  String get legal_terms;

  /// Banner notice shown on draft legal documents.
  ///
  /// In en, this message translates to:
  /// **'This text is still being written.'**
  String get legal_draft_notice;

  /// App bar title for the account profile edit screen.
  ///
  /// In en, this message translates to:
  /// **'Your profile'**
  String get profile_title;

  /// Label for the phone number field in the user profile.
  ///
  /// In en, this message translates to:
  /// **'Phone'**
  String get profile_phone;

  /// Label for the city field in the user profile.
  ///
  /// In en, this message translates to:
  /// **'City'**
  String get profile_city;

  /// Label for the preferred language field in the user profile.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get profile_language;

  /// Label for the hiking experience level selector in the user profile.
  ///
  /// In en, this message translates to:
  /// **'Hiking experience'**
  String get profile_experience;

  /// Beginner hiking experience option.
  ///
  /// In en, this message translates to:
  /// **'Beginner'**
  String get experience_beginner;

  /// Intermediate hiking experience option.
  ///
  /// In en, this message translates to:
  /// **'Intermediate'**
  String get experience_intermediate;

  /// Advanced hiking experience option.
  ///
  /// In en, this message translates to:
  /// **'Advanced'**
  String get experience_advanced;

  /// Title for the emergency contact screen and settings entry.
  ///
  /// In en, this message translates to:
  /// **'Emergency contact'**
  String get emergency_title;

  /// Label for the emergency contact person's name.
  ///
  /// In en, this message translates to:
  /// **'Contact name'**
  String get emergency_name;

  /// Label for the emergency contact person's phone number.
  ///
  /// In en, this message translates to:
  /// **'Contact phone'**
  String get emergency_phone;

  /// Label for the relationship to the emergency contact.
  ///
  /// In en, this message translates to:
  /// **'Relation'**
  String get emergency_relation;

  /// Label for optional medical notes on the emergency contact screen.
  ///
  /// In en, this message translates to:
  /// **'Medical notes (optional)'**
  String get emergency_medical;

  /// Explicit consent checkbox text required before saving medical notes.
  ///
  /// In en, this message translates to:
  /// **'I agree that these notes are stored so I can view them and show them to rescuers.'**
  String get emergency_medical_consent;

  /// Settings action to export and download the user's personal data archive.
  ///
  /// In en, this message translates to:
  /// **'Download my data'**
  String get account_export;

  /// Settings action and dialog title to permanently delete the user's account.
  ///
  /// In en, this message translates to:
  /// **'Delete account'**
  String get account_delete;

  /// Title of the prompt shown after signing in when local guest hikes exist.
  ///
  /// In en, this message translates to:
  /// **'Save your hikes to your account?'**
  String get guest_upload_title;

  /// Body of the prompt showing how many local guest hikes can be uploaded.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1 {You recorded 1 hike without an account.} other {You recorded {count} hikes without an account.}}'**
  String guest_upload_body(int count);

  /// Confirm button to upload locally recorded guest hikes to the account.
  ///
  /// In en, this message translates to:
  /// **'Save them'**
  String get guest_upload_yes;

  /// Defer button on the guest hikes upload prompt.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get guest_upload_later;

  /// Section header in the library listing local hikes recorded without an account.
  ///
  /// In en, this message translates to:
  /// **'Hikes without an account'**
  String get guest_trails_section_title;

  /// Message shown when the user's cached authentication session is no longer valid and they need to sign in again.
  ///
  /// In en, this message translates to:
  /// **'Your session expired, please sign in again.'**
  String get session_expired_message;

  /// Message shown when deleting an account requires a fresh sign-in for safety.
  ///
  /// In en, this message translates to:
  /// **'For your safety, sign in again and then delete the account.'**
  String get delete_account_reauth;

  /// Navigation stat showing sunset time when the hiker is on track to finish before dark.
  ///
  /// In en, this message translates to:
  /// **'sunset {time} · on time'**
  String nav_sunset_safe(String time);

  /// Navigation stat showing sunset time when the hiker may finish after dark.
  ///
  /// In en, this message translates to:
  /// **'sunset {time} · hurry up'**
  String nav_sunset_hurry(String time);

  /// Badge text on a trail page when no hikers are currently active on the trail.
  ///
  /// In en, this message translates to:
  /// **'Nobody right now'**
  String get active_hikers_none;

  /// Badge text showing how many hikers are currently active on the trail.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 hiker on trail now} other{{count} hikers on trail now}}'**
  String active_hikers_count(int count);

  /// Heading for recent trail reports and environmental hazards on the trail detail screen.
  ///
  /// In en, this message translates to:
  /// **'Trail conditions today'**
  String get trail_conditions_today;

  /// Shown on the card while an SOS alert is being sent, before it is confirmed.
  ///
  /// In en, this message translates to:
  /// **'Sending SOS…'**
  String get sos_sending;

  /// No description provided for @sos_expired_title.
  ///
  /// In en, this message translates to:
  /// **'SOS expired on the server'**
  String get sos_expired_title;

  /// No description provided for @sos_resend.
  ///
  /// In en, this message translates to:
  /// **'Resend SOS'**
  String get sos_resend;

  /// Shown on the Resend SOS button after it was tapped while the server cannot be reached; the resend is retried automatically.
  ///
  /// In en, this message translates to:
  /// **'Resending SOS... waiting for a connection'**
  String get sos_resend_pending;

  /// Rescuer view of a nearby SOS: minutes since the hiker's last sign of life.
  ///
  /// In en, this message translates to:
  /// **'Last sign {n} min ago'**
  String sos_last_seen_minutes(int n);

  /// Rescuer view of a nearby SOS: hours without any sign of life (more than one hour). Shown highlighted.
  ///
  /// In en, this message translates to:
  /// **'No sign for {n} h'**
  String sos_no_sign_hours(int n);

  /// Title shown when an SOS alert could not be sent to the server.
  ///
  /// In en, this message translates to:
  /// **'SOS was not sent'**
  String get sos_send_failed_title;

  /// Body shown when an SOS alert failed; followed by call buttons.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t send the alert. Call directly:'**
  String get sos_send_failed_body;

  /// Button that dials 112 after a failed SOS.
  ///
  /// In en, this message translates to:
  /// **'Call 112'**
  String get sos_call_112;

  /// Button that alerts nearby hikers without dialing 112.
  ///
  /// In en, this message translates to:
  /// **'Alert people nearby'**
  String get sos_alert_nearby;

  /// Placeholder hint for optional short details in the SOS trigger sheet.
  ///
  /// In en, this message translates to:
  /// **'Short details (optional)...'**
  String get sos_details_hint;

  /// No description provided for @offline_edit_saved.
  ///
  /// In en, this message translates to:
  /// **'Saved on the phone. It will be sent when you have signal.'**
  String get offline_edit_saved;

  /// No description provided for @offline_edit_needs_network.
  ///
  /// In en, this message translates to:
  /// **'Points and the route can only be changed with internet. You can save the other changes now.'**
  String get offline_edit_needs_network;

  /// No description provided for @edit_conflict_title.
  ///
  /// In en, this message translates to:
  /// **'The trail changed on the server'**
  String get edit_conflict_title;

  /// No description provided for @edit_conflict_body.
  ///
  /// In en, this message translates to:
  /// **'It was changed from another device while you were offline.'**
  String get edit_conflict_body;

  /// No description provided for @edit_conflict_body_online.
  ///
  /// In en, this message translates to:
  /// **'It was changed from another device in the meantime.'**
  String get edit_conflict_body_online;

  /// No description provided for @edit_conflict_keep_mine.
  ///
  /// In en, this message translates to:
  /// **'Keep my version'**
  String get edit_conflict_keep_mine;

  /// No description provided for @edit_conflict_take_server.
  ///
  /// In en, this message translates to:
  /// **'Use the server version'**
  String get edit_conflict_take_server;

  /// No description provided for @live_report_queued.
  ///
  /// In en, this message translates to:
  /// **'Report saved. It will be sent when you have signal.'**
  String get live_report_queued;

  /// No description provided for @connected_devices_title.
  ///
  /// In en, this message translates to:
  /// **'Connected devices'**
  String get connected_devices_title;

  /// No description provided for @connected_devices_this.
  ///
  /// In en, this message translates to:
  /// **'This device'**
  String get connected_devices_this;

  /// No description provided for @connected_devices_last_used.
  ///
  /// In en, this message translates to:
  /// **'Last used {when}'**
  String connected_devices_last_used(String when);

  /// No description provided for @connected_devices_revoke.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get connected_devices_revoke;

  /// No description provided for @connected_devices_revoke_others.
  ///
  /// In en, this message translates to:
  /// **'Sign out other devices'**
  String get connected_devices_revoke_others;

  /// No description provided for @connected_devices_revoke_others_confirm.
  ///
  /// In en, this message translates to:
  /// **'Sign out of your account on all other devices?'**
  String get connected_devices_revoke_others_confirm;

  /// No description provided for @connected_devices_empty.
  ///
  /// In en, this message translates to:
  /// **'No connected devices.'**
  String get connected_devices_empty;

  /// No description provided for @session_revoked_message.
  ///
  /// In en, this message translates to:
  /// **'You were signed out on this device.'**
  String get session_revoked_message;

  /// No description provided for @update_required_title.
  ///
  /// In en, this message translates to:
  /// **'Update the app'**
  String get update_required_title;

  /// No description provided for @update_required_body.
  ///
  /// In en, this message translates to:
  /// **'A new version is available. Some features need the update.'**
  String get update_required_body;

  /// No description provided for @update_required_action.
  ///
  /// In en, this message translates to:
  /// **'Update'**
  String get update_required_action;

  /// No description provided for @update_required_later.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get update_required_later;

  /// Bottom tab label for the Community screen.
  ///
  /// In en, this message translates to:
  /// **'Community'**
  String get tab_community;

  /// Bottom tab label for the Saved screen.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get tab_saved;

  /// Bottom tab label for the Me/Profile screen.
  ///
  /// In en, this message translates to:
  /// **'Me'**
  String get tab_me;

  /// Accessibility label for the center + button.
  ///
  /// In en, this message translates to:
  /// **'Add: record, draw or import a hike'**
  String get plus_open_a11y;

  /// Title of the + bottom sheet and trail create screen.
  ///
  /// In en, this message translates to:
  /// **'What do you want to do?'**
  String get plus_title;

  /// Title of the record-a-hike option in the + menu.
  ///
  /// In en, this message translates to:
  /// **'Record a hike'**
  String get plus_record_title;

  /// Subtitle of the record-a-hike option in the + menu.
  ///
  /// In en, this message translates to:
  /// **'Start now, no trail needed'**
  String get plus_record_body;

  /// Title of the draw-a-route option in the + menu.
  ///
  /// In en, this message translates to:
  /// **'Draw a route'**
  String get plus_draw_title;

  /// Subtitle of the draw-a-route option in the + menu.
  ///
  /// In en, this message translates to:
  /// **'Pick the points on the map'**
  String get plus_draw_body;

  /// Subtitle of the group option in the + menu.
  ///
  /// In en, this message translates to:
  /// **'Create a group or join with a code'**
  String get plus_group_body;

  /// Title of the import-file option in the + menu.
  ///
  /// In en, this message translates to:
  /// **'Add a file'**
  String get plus_import_title;

  /// Subtitle of the import-file option in the + menu.
  ///
  /// In en, this message translates to:
  /// **'GPX, KML or FIT from your phone'**
  String get plus_import_body;

  /// Hint text in the Explore map search pill.
  ///
  /// In en, this message translates to:
  /// **'Where are you going today?'**
  String get explore_search_hint;

  /// Semantics label for the Explore map search pill.
  ///
  /// In en, this message translates to:
  /// **'Search trails or places'**
  String get explore_search_a11y;

  /// Semantics label for the Explore filter button.
  ///
  /// In en, this message translates to:
  /// **'Filters'**
  String get explore_filters_a11y;

  /// Semantics label for the map layers button.
  ///
  /// In en, this message translates to:
  /// **'Map layers'**
  String get map_layers_a11y;

  /// Semantics label for the 3D map toggle button.
  ///
  /// In en, this message translates to:
  /// **'3D mode'**
  String get map_3d_a11y;

  /// Short label shown on the 3D toggle button.
  ///
  /// In en, this message translates to:
  /// **'3D'**
  String get map_3d;

  /// Semantics label for the center-on-location button.
  ///
  /// In en, this message translates to:
  /// **'My location'**
  String get my_location_a11y;

  /// One-time session hint shown when 3D mode is turned on.
  ///
  /// In en, this message translates to:
  /// **'Tilt the map with two fingers moving up.'**
  String get map_3d_hint;

  /// Header title of the Explore trails bottom sheet.
  ///
  /// In en, this message translates to:
  /// **'Trails around'**
  String get explore_sheet_title;

  /// Subtitle showing trail count sorted nearest first.
  ///
  /// In en, this message translates to:
  /// **'{count} · closest first'**
  String explore_count_nearest(int count);

  /// Subtitle showing trail count when not sorted nearest first.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 trail} other{{count} trails}}'**
  String explore_count(num count);

  /// Explore quick chip for sorting trails nearest to user.
  ///
  /// In en, this message translates to:
  /// **'Near me'**
  String get chip_near_me;

  /// Explore quick chip for train-accessible trails.
  ///
  /// In en, this message translates to:
  /// **'By train'**
  String get chip_by_train;

  /// Explore quick chip for trails up to 4 hours.
  ///
  /// In en, this message translates to:
  /// **'Under 4 hours'**
  String get chip_under_4h;

  /// Location and distance from user shown on nearby trail rows.
  ///
  /// In en, this message translates to:
  /// **'{place} · {distance} from you'**
  String trail_where_from_you(String place, String distance);

  /// Pill under the Explore search bar when a live group session is active.
  ///
  /// In en, this message translates to:
  /// **'Your group · {code}'**
  String group_active_pill(String code);

  /// Accessibility label for the bookmark/save button on the map card.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save_a11y;

  /// Train access chip label on the selected trail map card.
  ///
  /// In en, this message translates to:
  /// **'By train · {distance}'**
  String train_chip(String distance);

  /// Title of the train access bottom sheet.
  ///
  /// In en, this message translates to:
  /// **'By train to the start'**
  String get train_sheet_title;

  /// Body line in the train access bottom sheet.
  ///
  /// In en, this message translates to:
  /// **'{station} station · {distance} on foot · blue line'**
  String train_sheet_body(String station, String distance);

  /// Primary button in the train access sheet to launch directions to the station.
  ///
  /// In en, this message translates to:
  /// **'Take me to the station'**
  String get train_go_station;

  /// Secondary button in the train access sheet to view train timetables.
  ///
  /// In en, this message translates to:
  /// **'See the trains'**
  String get train_see_trains;

  /// Label for a railway station marker or panel row.
  ///
  /// In en, this message translates to:
  /// **'{name} station'**
  String rail_station_label(String name);

  /// Segment label in Saved screen for downloaded trails.
  ///
  /// In en, this message translates to:
  /// **'Downloaded'**
  String get saved_downloaded;

  /// Segment label in Saved screen for liked/favorite trails.
  ///
  /// In en, this message translates to:
  /// **'Favorites'**
  String get saved_favorites;

  /// Segment label in Saved screen for user collections.
  ///
  /// In en, this message translates to:
  /// **'Collections'**
  String get saved_collections;

  /// Segment label in Saved screen for user-authored or local trails.
  ///
  /// In en, this message translates to:
  /// **'Mine'**
  String get saved_mine;

  /// Empty state message for Downloaded segment.
  ///
  /// In en, this message translates to:
  /// **'Trails you download show up here, also without signal.'**
  String get saved_empty_downloaded;

  /// Empty state message for Favorites segment.
  ///
  /// In en, this message translates to:
  /// **'Tap the heart on a trail to keep it here.'**
  String get saved_empty_favorites;

  /// Empty state message for Collections segment.
  ///
  /// In en, this message translates to:
  /// **'Group trails, e.g. „Weekend în Bucegi”.'**
  String get saved_empty_collections;

  /// Empty state message for Mine segment.
  ///
  /// In en, this message translates to:
  /// **'Hikes you record, draw or import show up here.'**
  String get saved_empty_mine;

  /// Button/row to create a new trail collection.
  ///
  /// In en, this message translates to:
  /// **'New collection'**
  String get collection_new;

  /// Hint for collection name input.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get collection_name_hint;

  /// Action to rename a collection.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get collection_rename;

  /// Action to delete a collection.
  ///
  /// In en, this message translates to:
  /// **'Delete collection'**
  String get collection_delete;

  /// Confirmation prompt before deleting a collection.
  ///
  /// In en, this message translates to:
  /// **'Delete „{name}”? The trails stay.'**
  String collection_delete_confirm(String name);

  /// Switch label making a collection public.
  ///
  /// In en, this message translates to:
  /// **'Anyone can see it'**
  String get collection_public;

  /// Action to remove a trail from a collection.
  ///
  /// In en, this message translates to:
  /// **'Remove from collection'**
  String get collection_remove_trail;

  /// Title of the Save trail bottom sheet.
  ///
  /// In en, this message translates to:
  /// **'Save to…'**
  String get save_sheet_title;

  /// Row label in Save trail bottom sheet to download for offline use.
  ///
  /// In en, this message translates to:
  /// **'Download for offline'**
  String get save_sheet_download;

  /// Account gate prompt for favorites and collections.
  ///
  /// In en, this message translates to:
  /// **'Sign in to keep favorites and collections on every phone.'**
  String get account_needed_collections;

  /// Auto-generated trail name from start place to summit or destination.
  ///
  /// In en, this message translates to:
  /// **'{from} → {to}'**
  String auto_trail_name_route(String from, String to);

  /// Fallback auto-generated trail name using the hike date.
  ///
  /// In en, this message translates to:
  /// **'Hike on {date}'**
  String auto_trail_name_date(String date);

  /// Short caption under trail duration clarifying it excludes breaks.
  ///
  /// In en, this message translates to:
  /// **'Walking time, no breaks'**
  String get duration_explainer;

  /// Label for the Salvamont dispatch call button.
  ///
  /// In en, this message translates to:
  /// **'Salvamont 0725 826 668'**
  String get salvamont_dispatch_label;

  /// Tooltip for the SOS floating button.
  ///
  /// In en, this message translates to:
  /// **'SOS'**
  String get sos_tooltip;

  /// Title of the map layers bottom sheet.
  ///
  /// In en, this message translates to:
  /// **'Layers'**
  String get layers_title;

  /// Vector base map chip in map layers sheet.
  ///
  /// In en, this message translates to:
  /// **'Map'**
  String get layers_base_vector;

  /// Satellite base map chip in map layers sheet.
  ///
  /// In en, this message translates to:
  /// **'Satellite'**
  String get layers_base_satellite;

  /// Cloudless Sentinel-2 satellite base map chip.
  ///
  /// In en, this message translates to:
  /// **'Satellite, no clouds'**
  String get layers_base_sentinel;

  /// OpenTopoMap base map chip.
  ///
  /// In en, this message translates to:
  /// **'Topographic'**
  String get layers_base_topo;

  /// Safety overlays section title in map layers sheet.
  ///
  /// In en, this message translates to:
  /// **'Safety'**
  String get layers_section_safety;

  /// Toggle label for Salvamont bases layer.
  ///
  /// In en, this message translates to:
  /// **'Salvamont bases'**
  String get layers_salvamont;

  /// Toggle label for steep slope angles over 30 degrees layer.
  ///
  /// In en, this message translates to:
  /// **'Slopes over 30°'**
  String get layers_slope;

  /// Toggle label for solar shadows layer.
  ///
  /// In en, this message translates to:
  /// **'Sun and shade'**
  String get layers_sun_shadow;

  /// Live satellite overlays section title in map layers sheet.
  ///
  /// In en, this message translates to:
  /// **'From satellite'**
  String get layers_section_live;

  /// Toggle label for satellite snow cover overlay.
  ///
  /// In en, this message translates to:
  /// **'Snow'**
  String get layers_snow;

  /// Toggle label for daily true-color satellite overlay.
  ///
  /// In en, this message translates to:
  /// **'Satellite photo'**
  String get layers_daily_sat;

  /// Label/default option for latest satellite pass date.
  ///
  /// In en, this message translates to:
  /// **'Yesterday'**
  String get layers_sat_date;

  /// Dropdown label for selecting satellite pass date.
  ///
  /// In en, this message translates to:
  /// **'Satellite pass date'**
  String get layers_sat_date_label;

  /// Toggle label for rain radar overlay.
  ///
  /// In en, this message translates to:
  /// **'Rain radar'**
  String get layers_radar;

  /// Toggle label for forest disturbance overlay.
  ///
  /// In en, this message translates to:
  /// **'Recent logging'**
  String get layers_forest_loss;

  /// Toggle label for hiking waymarks overlay.
  ///
  /// In en, this message translates to:
  /// **'Trail markings'**
  String get layers_waymarks;

  /// Title of the steep slope angle legend pill.
  ///
  /// In en, this message translates to:
  /// **'Slopes over 30°'**
  String get slope_legend_title;

  /// Disclaimer note on the slope angle legend pill.
  ///
  /// In en, this message translates to:
  /// **'Based on ~30 m DEM (Mapterhorn). Narrow <30 m features may be steeper.'**
  String get slope_legend_note;

  /// Header on the solar shadow time scrubber card.
  ///
  /// In en, this message translates to:
  /// **'Solar shadows · {time}'**
  String solar_shadows_time(String time);

  /// Sun altitude and azimuth readout on solar time scrubber.
  ///
  /// In en, this message translates to:
  /// **'Alt {alt}° · Az {az}°'**
  String solar_alt_az(int alt, int az);

  /// Badge count of hiker photos in the trail hero.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 photo from hikers} other{{n} photos from hikers}}'**
  String trail_photos_count(num n);

  /// Chip on trail page indicating train access.
  ///
  /// In en, this message translates to:
  /// **'By train'**
  String get trail_train_chip;

  /// Review count on trail header.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 review} other{{n} reviews}}'**
  String trail_reviews_count(num n);

  /// Stat tile label for trail length.
  ///
  /// In en, this message translates to:
  /// **'length'**
  String get trail_stat_length;

  /// Stat tile label for trail elevation gain.
  ///
  /// In en, this message translates to:
  /// **'climb'**
  String get trail_stat_climb;

  /// Stat tile label for estimated trail duration.
  ///
  /// In en, this message translates to:
  /// **'estimated'**
  String get trail_stat_estimated;

  /// Stat tile label for trail shape type.
  ///
  /// In en, this message translates to:
  /// **'type'**
  String get trail_stat_type;

  /// Trail shape value when start and end are apart.
  ///
  /// In en, this message translates to:
  /// **'One way'**
  String get trail_type_linear;

  /// Trail shape value when start and end form a loop.
  ///
  /// In en, this message translates to:
  /// **'Loop'**
  String get trail_type_loop;

  /// Expand link on truncated trail description.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get trail_read_more;

  /// Heading of the sunset/time-check card on trail page.
  ///
  /// In en, this message translates to:
  /// **'Do I have time?'**
  String get trail_time_title;

  /// Line predicting summit arrival time.
  ///
  /// In en, this message translates to:
  /// **'If you leave now, you reach the top at {time}.'**
  String trail_time_arrive_top(String time);

  /// Warning shown when starting now finishes after sunset.
  ///
  /// In en, this message translates to:
  /// **'You won\'t be back before dark. Leave by {time}.'**
  String trail_time_late(String time);

  /// Train access row in Getting There card.
  ///
  /// In en, this message translates to:
  /// **'{name} station · {distance} on foot'**
  String trail_train_row(String name, String distance);

  /// Action link to open train timetable.
  ///
  /// In en, this message translates to:
  /// **'See train times'**
  String get trail_train_timetable;

  /// Heading for trailhead parking row.
  ///
  /// In en, this message translates to:
  /// **'Parking at the start'**
  String get trail_parking_title;

  /// Parking fee status when free.
  ///
  /// In en, this message translates to:
  /// **'Free'**
  String get trail_parking_free;

  /// Parking fee status when paid.
  ///
  /// In en, this message translates to:
  /// **'Paid'**
  String get trail_parking_paid;

  /// Number of parking spaces.
  ///
  /// In en, this message translates to:
  /// **'{n} spaces'**
  String trail_parking_spaces(int n);

  /// Distance from parking to trailhead.
  ///
  /// In en, this message translates to:
  /// **'{distance} from the start'**
  String trail_parking_distance(String distance);

  /// Title of cabins card on trail page.
  ///
  /// In en, this message translates to:
  /// **'Cabins on the way'**
  String get trail_cabins_title;

  /// Walking duration from start to cabin.
  ///
  /// In en, this message translates to:
  /// **'{duration} from the start'**
  String trail_cabin_eta(String duration);

  /// Cabin open status chip.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get trail_cabin_open;

  /// Cabin closed status chip.
  ///
  /// In en, this message translates to:
  /// **'Closed'**
  String get trail_cabin_closed;

  /// Accessibility label for cabin phone button.
  ///
  /// In en, this message translates to:
  /// **'Call the cabin'**
  String get trail_cabin_call;

  /// Weather forecast at summit arrival time.
  ///
  /// In en, this message translates to:
  /// **'At the top at {time}: {temp}° · rain {rain}%'**
  String trail_weather_at_top(String time, int temp, int rain);

  /// Current or forecast ridge wind line.
  ///
  /// In en, this message translates to:
  /// **'Ridge wind {n} km/h'**
  String trail_weather_ridge_wind(int n);

  /// Sunset time line in trail weather card.
  ///
  /// In en, this message translates to:
  /// **'Sunset {time}'**
  String trail_weather_sunset(String time);

  /// Mud likelihood from 3-day rainfall.
  ///
  /// In en, this message translates to:
  /// **'Likely mud: {mm} mm of rain in 3 days'**
  String trail_weather_mud(int mm);

  /// Snow precipitation likelihood over the last 3 days at sub-zero temperatures.
  ///
  /// In en, this message translates to:
  /// **'Recent snow: {mm} mm precipitation in 3 days'**
  String trail_weather_snow_3d(int mm);

  /// Wind-chill feels-like temperature.
  ///
  /// In en, this message translates to:
  /// **'Feels like {t}°'**
  String trail_weather_feels_like(int t);

  /// Thunderstorm risk badge.
  ///
  /// In en, this message translates to:
  /// **'Storm risk'**
  String get trail_weather_storm;

  /// High water level warning in gorges.
  ///
  /// In en, this message translates to:
  /// **'High water in the gorge ({ratio}×)'**
  String trail_weather_gorge(String ratio);

  /// Contributor count for trail conditions today.
  ///
  /// In en, this message translates to:
  /// **'from {n} hikers'**
  String trail_conditions_from(int n);

  /// Condition chip: good markings.
  ///
  /// In en, this message translates to:
  /// **'Good markings'**
  String get trail_condition_marcaj_bun;

  /// Condition chip: faded markings.
  ///
  /// In en, this message translates to:
  /// **'Faded markings'**
  String get trail_condition_marcaj_sters;

  /// Condition chip: mud.
  ///
  /// In en, this message translates to:
  /// **'Mud'**
  String get trail_condition_noroi;

  /// Condition chip: ice.
  ///
  /// In en, this message translates to:
  /// **'Ice'**
  String get trail_condition_gheata;

  /// Condition chip: snow.
  ///
  /// In en, this message translates to:
  /// **'Snow'**
  String get trail_condition_zapada;

  /// Condition chip: fallen tree.
  ///
  /// In en, this message translates to:
  /// **'Fallen tree'**
  String get trail_condition_copac_cazut;

  /// Condition chip: spring flowing.
  ///
  /// In en, this message translates to:
  /// **'Spring flowing'**
  String get trail_condition_izvorul_curge;

  /// Condition chip: crowded.
  ///
  /// In en, this message translates to:
  /// **'Crowded'**
  String get trail_condition_aglomerat;

  /// Condition chip: quiet.
  ///
  /// In en, this message translates to:
  /// **'Quiet'**
  String get trail_condition_liniste;

  /// Located trail condition report.
  ///
  /// In en, this message translates to:
  /// **'{label} at km {km}'**
  String trail_condition_at_km(String label, String km);

  /// Title of trail ascents leaderboard section.
  ///
  /// In en, this message translates to:
  /// **'Ascent log'**
  String get ascents_title;

  /// Total verified/logged ascents count.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 ascent} other{{n} ascents}}'**
  String ascents_count(num n);

  /// Personal best ascent card title.
  ///
  /// In en, this message translates to:
  /// **'Your best time to {peak}'**
  String ascents_my_best(String peak);

  /// Personal improvement callout.
  ///
  /// In en, this message translates to:
  /// **'{min} min faster than last time'**
  String ascents_faster(int min);

  /// User leaderboard rank.
  ///
  /// In en, this message translates to:
  /// **'#{rank} of {total}'**
  String ascents_rank(int rank, int total);

  /// Leaderboard period segment: this month.
  ///
  /// In en, this message translates to:
  /// **'This month'**
  String get ascents_month;

  /// Leaderboard period segment: all time.
  ///
  /// In en, this message translates to:
  /// **'All time'**
  String get ascents_all;

  /// Leaderboard period segment: friends.
  ///
  /// In en, this message translates to:
  /// **'Friends'**
  String get ascents_friends;

  /// Badge on current user's leaderboard row.
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get ascents_you;

  /// Footnote explaining ascent leaderboard rules.
  ///
  /// In en, this message translates to:
  /// **'Only GPS-recorded hikes count, from the start to {peak}. Breaks are not subtracted.'**
  String ascents_rules(String peak);

  /// Link to full ascents screen.
  ///
  /// In en, this message translates to:
  /// **'See the whole log'**
  String get ascents_see_all;

  /// Fallback peak name when no named summit is near the top.
  ///
  /// In en, this message translates to:
  /// **'the top'**
  String get ascents_peak_fallback;

  /// Nearest Salvamont base title.
  ///
  /// In en, this message translates to:
  /// **'Salvamont {name}'**
  String salvamont_base_title(String name);

  /// Distance from nearest Salvamont base to trail.
  ///
  /// In en, this message translates to:
  /// **'{distance} from the trail'**
  String salvamont_distance_only(String distance);

  /// Signal note when GSM coverage is full.
  ///
  /// In en, this message translates to:
  /// **'good signal on the whole trail'**
  String get salvamont_signal_good;

  /// Signal note when terrain data is missing so GSM coverage along the trail cannot be assessed.
  ///
  /// In en, this message translates to:
  /// **'Signal: unknown (missing terrain data)'**
  String get salvamont_signal_unknown;

  /// Primary Salvamont dispatch call button.
  ///
  /// In en, this message translates to:
  /// **'Call · 0725 826 668'**
  String get salvamont_call_short;

  /// Section title for trail photo strip.
  ///
  /// In en, this message translates to:
  /// **'Photos from the trail'**
  String get trail_photos_title;

  /// Link to view all trail photos.
  ///
  /// In en, this message translates to:
  /// **'All {n}'**
  String trail_photos_all(int n);

  /// Title of reviews section on trail page.
  ///
  /// In en, this message translates to:
  /// **'Reviews'**
  String get reviews_title;

  /// Summary line under average rating.
  ///
  /// In en, this message translates to:
  /// **'{reviews} · {tours, plural, =1{1 hike done} other{{tours} hikes done}}'**
  String reviews_summary(String reviews, num tours);

  /// Accessibility label for star rating.
  ///
  /// In en, this message translates to:
  /// **'{x} out of 5 stars'**
  String reviews_stars_semantics(String x);

  /// Button to open review composer sheet.
  ///
  /// In en, this message translates to:
  /// **'Write a review'**
  String get reviews_write;

  /// Link to open all reviews screen.
  ///
  /// In en, this message translates to:
  /// **'See all'**
  String get reviews_see_all;

  /// Toast shown after publishing a review.
  ///
  /// In en, this message translates to:
  /// **'Thank you!'**
  String get review_thanks;

  /// Toast shown when review is queued offline.
  ///
  /// In en, this message translates to:
  /// **'Review saved. It will be sent when you have signal.'**
  String get review_queued;

  /// Prompt above 5-star selector.
  ///
  /// In en, this message translates to:
  /// **'How would you rate the trail?'**
  String get review_rating_q;

  /// Prompt above condition chips.
  ///
  /// In en, this message translates to:
  /// **'How was it today?'**
  String get review_today_q;

  /// Hint text for review comment field.
  ///
  /// In en, this message translates to:
  /// **'A tip for those coming after you'**
  String get review_tip_hint;

  /// Tooltip for offline download button.
  ///
  /// In en, this message translates to:
  /// **'Download for offline'**
  String get trail_action_offline;

  /// Tooltip/label for primary start navigation button.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get trail_action_start;

  /// Tooltip for group hike button.
  ///
  /// In en, this message translates to:
  /// **'Go with friends'**
  String get trail_action_group;

  /// Tooltip for share trail button.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get trail_action_share;

  /// Tooltip for save trail button.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get trail_action_save;

  /// Tooltip for back button on trail hero.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get trail_action_back;

  /// Confirmation dialog before sharing a private trail link.
  ///
  /// In en, this message translates to:
  /// **'Anyone with the link can see the trail.'**
  String get share_private_confirm;

  /// Toast when automatic region map download exceeds 150 MB.
  ///
  /// In en, this message translates to:
  /// **'The map around isn\'t on the phone. Download it from Saved.'**
  String get offline_map_missing;

  /// Sentence summarizing hike progress in exit sheet.
  ///
  /// In en, this message translates to:
  /// **'So far you walked {distance} in {time} and climbed {gain}.'**
  String nav_exit_so_far(String distance, String time, String gain);

  /// Lowercase stat label for distance.
  ///
  /// In en, this message translates to:
  /// **'distance'**
  String get stat_distance;

  /// Lowercase stat label for time.
  ///
  /// In en, this message translates to:
  /// **'time'**
  String get stat_time;

  /// Lowercase stat label for elevation climb.
  ///
  /// In en, this message translates to:
  /// **'climb'**
  String get stat_climb;

  /// Lowercase stat label for metres climbed.
  ///
  /// In en, this message translates to:
  /// **'metres climbed'**
  String get stat_meters_climbed;

  /// Congratulatory headline on Tour Done screen.
  ///
  /// In en, this message translates to:
  /// **'Well done!'**
  String get tour_done_congrats;

  /// Subtitle on Tour Done screen.
  ///
  /// In en, this message translates to:
  /// **'You finished the hike'**
  String get tour_done_finished;

  /// Chip showing peak climbed during tour.
  ///
  /// In en, this message translates to:
  /// **'You climbed {peak} · {ele} m'**
  String tour_done_peak(String peak, int ele);

  /// Section header for picking tour photos.
  ///
  /// In en, this message translates to:
  /// **'Your photos from the trail'**
  String get tour_done_photos_title;

  /// Subtitle showing count of matched photos.
  ///
  /// In en, this message translates to:
  /// **'found {n}'**
  String tour_done_photos_found(int n);

  /// Button to pick tour photos from gallery.
  ///
  /// In en, this message translates to:
  /// **'Add photos'**
  String get tour_done_add_photos;

  /// Privacy note under tour photo selector.
  ///
  /// In en, this message translates to:
  /// **'We pick them by the time and place of the hike. The exact photo location is not published.'**
  String get tour_done_photos_note;

  /// Primary button on Tour Done screen.
  ///
  /// In en, this message translates to:
  /// **'Share with the community'**
  String get tour_done_publish;

  /// Secondary button on Tour Done screen.
  ///
  /// In en, this message translates to:
  /// **'Just save it for me'**
  String get tour_done_keep_private;

  /// Toast when tour publish is queued offline.
  ///
  /// In en, this message translates to:
  /// **'Saved. It will be sent when you have signal.'**
  String get tour_done_queued;

  /// Trail marking label by shape and color.
  ///
  /// In en, this message translates to:
  /// **'{color, select, red{Red} yellow{Yellow} blue{Blue} green{Green} black{Black} orange{Orange} white{White} other{}} {shape, select, band{stripe} cross{cross} triangle{triangle} dot{dot} other{marking}}'**
  String marking_label(String shape, String color);

  /// Navigation instruction to follow trail marking by shape and color.
  ///
  /// In en, this message translates to:
  /// **'Follow the {color, select, red{red} yellow{yellow} blue{blue} green{green} black{black} orange{orange} white{white} other{}} {shape, select, band{stripe} cross{cross} triangle{triangle} dot{dot} other{marking}}'**
  String marking_follow(String shape, String color);

  /// Title of the full-screen SOS modal.
  ///
  /// In en, this message translates to:
  /// **'Need help?'**
  String get sos_screen_title;

  /// Offline badge when outage duration is unknown.
  ///
  /// In en, this message translates to:
  /// **'No signal'**
  String get sos_no_signal;

  /// Offline badge showing minutes without signal.
  ///
  /// In en, this message translates to:
  /// **'No signal for {minutes} min'**
  String sos_no_signal_for(int minutes);

  /// Title of coordinates card on SOS screen.
  ///
  /// In en, this message translates to:
  /// **'You are here'**
  String get sos_you_are_here;

  /// Nearest landmark and altitude line on SOS card.
  ///
  /// In en, this message translates to:
  /// **'near {place} · {ele} m altitude'**
  String sos_near_place_alt(String place, String ele);

  /// Copy coordinates button tooltip/label.
  ///
  /// In en, this message translates to:
  /// **'Copy coordinates'**
  String get sos_copy_coords;

  /// Feedback after copying coordinates.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get sos_copied;

  /// Expander label for DMS/UTM/Plus/SMS.
  ///
  /// In en, this message translates to:
  /// **'Other formats'**
  String get sos_more_formats;

  /// Label above SOS reason chips.
  ///
  /// In en, this message translates to:
  /// **'What happened?'**
  String get sos_reason_title;

  /// SOS reason chip: lost.
  ///
  /// In en, this message translates to:
  /// **'I\'m lost'**
  String get sos_reason_lost;

  /// SOS reason chip: injured.
  ///
  /// In en, this message translates to:
  /// **'I\'m injured'**
  String get sos_reason_injury;

  /// SOS reason chip: exhaustion.
  ///
  /// In en, this message translates to:
  /// **'Exhausted or no water'**
  String get sos_reason_exhaustion;

  /// SOS reason chip: other.
  ///
  /// In en, this message translates to:
  /// **'Something else'**
  String get sos_reason_other;

  /// Toggle label for optional SOS note field.
  ///
  /// In en, this message translates to:
  /// **'Add a few words'**
  String get sos_add_details;

  /// Explanation under Alert people nearby button.
  ///
  /// In en, this message translates to:
  /// **'The message hops from phone to phone over Bluetooth until it reaches someone with signal.'**
  String get sos_alert_nearby_body;

  /// Count of nearby BLE peers heard recently.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 phone with the app nearby.} other{{count} phones with the app nearby.}}'**
  String sos_nearby_phones(num count);

  /// Title of the GSM signal card when offline.
  ///
  /// In en, this message translates to:
  /// **'Where you get signal'**
  String get sos_signal_title;

  /// Signal recommendation when climb > 20m.
  ///
  /// In en, this message translates to:
  /// **'Climb {meters} m toward {direction}'**
  String sos_signal_climb(int meters, String direction);

  /// Signal recommendation when flat/descent.
  ///
  /// In en, this message translates to:
  /// **'Walk {meters} m toward {direction}'**
  String sos_signal_walk(int meters, String direction);

  /// Distance and ETA to GSM signal spot.
  ///
  /// In en, this message translates to:
  /// **'{distance} · about {minutes} min'**
  String sos_signal_detail(String distance, int minutes);

  /// Tag indicating signal spot is along the trail.
  ///
  /// In en, this message translates to:
  /// **'on the trail'**
  String get sos_signal_on_trail;

  /// Visible GSM tower count from signal spot.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 GSM tower visible from there} other{{count} GSM towers visible from there}}'**
  String sos_signal_towers(num count);

  /// Shown when already line-of-sight to GSM tower.
  ///
  /// In en, this message translates to:
  /// **'You should have signal for 112 right here.'**
  String get sos_signal_here;

  /// Button to route to GSM signal spot inside navigation.
  ///
  /// In en, this message translates to:
  /// **'Take me there'**
  String get sos_signal_go;

  /// Cardinal direction N.
  ///
  /// In en, this message translates to:
  /// **'north'**
  String get compass_n;

  /// Cardinal direction NE.
  ///
  /// In en, this message translates to:
  /// **'north-east'**
  String get compass_ne;

  /// Cardinal direction E.
  ///
  /// In en, this message translates to:
  /// **'east'**
  String get compass_e;

  /// Cardinal direction SE.
  ///
  /// In en, this message translates to:
  /// **'south-east'**
  String get compass_se;

  /// Cardinal direction S.
  ///
  /// In en, this message translates to:
  /// **'south'**
  String get compass_s;

  /// Cardinal direction SW.
  ///
  /// In en, this message translates to:
  /// **'south-west'**
  String get compass_sw;

  /// Cardinal direction W.
  ///
  /// In en, this message translates to:
  /// **'west'**
  String get compass_w;

  /// Cardinal direction NW.
  ///
  /// In en, this message translates to:
  /// **'north-west'**
  String get compass_nw;

  /// Honest 112/113 footer on SOS screen.
  ///
  /// In en, this message translates to:
  /// **'112 also works via any carrier network. If you can\'t speak: SMS 113 (only if your number is registered with 113).'**
  String get sos_footer;

  /// Nearby SOS responder accept button.
  ///
  /// In en, this message translates to:
  /// **'I\'m coming to help'**
  String get sos_responder_coming;

  /// Nearby SOS responder cancel button.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get sos_responder_cancel;

  /// Button to send SMS with rescue coordinates.
  ///
  /// In en, this message translates to:
  /// **'SMS Coordinates'**
  String get sos_sms_coords_btn;

  /// Button to open SMS to 113.
  ///
  /// In en, this message translates to:
  /// **'SMS 113'**
  String get sos_sms_113_btn;

  /// Short Salvamont label above national number.
  ///
  /// In en, this message translates to:
  /// **'Salvamont'**
  String get sos_salvamont_label;

  /// Hikers pill shown on navigation map.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 more hiker on the trail now} other{{count} more hikers on the trail now}}'**
  String nav_hikers_on_trail(num count);

  /// Semantics label for bottom report button.
  ///
  /// In en, this message translates to:
  /// **'Report something on the trail'**
  String get nav_report_semantics;

  /// Semantics label for bottom group pill.
  ///
  /// In en, this message translates to:
  /// **'Your group, {count} people'**
  String nav_group_semantics(int count);

  /// Off-trail alert body with side.
  ///
  /// In en, this message translates to:
  /// **'{side, select, left{The trail is {meters} m to your left} right{The trail is {meters} m to your right} other{The trail is {meters} m away}}'**
  String off_trail_body_side(int meters, String side);

  /// Title of the off-trail options sheet.
  ///
  /// In en, this message translates to:
  /// **'How do you want to get back?'**
  String get off_trail_how_back;

  /// Backtrack option title.
  ///
  /// In en, this message translates to:
  /// **'The way you came'**
  String get off_trail_opt_back;

  /// Shortest terrain return option title.
  ///
  /// In en, this message translates to:
  /// **'Shortest'**
  String get off_trail_opt_short;

  /// Minimum climb return option title.
  ///
  /// In en, this message translates to:
  /// **'Least climbing'**
  String get off_trail_opt_flat;

  /// Badge on backtrack option.
  ///
  /// In en, this message translates to:
  /// **'safest'**
  String get off_trail_safest;

  /// Description for backtrack option.
  ///
  /// In en, this message translates to:
  /// **'{distance} · {minutes} min · on your track, already walked'**
  String off_trail_back_desc(String distance, int minutes);

  /// Description for terrain return options.
  ///
  /// In en, this message translates to:
  /// **'{distance} · {minutes} min · +{ascent} m · slope up to {slope}°'**
  String off_trail_terrain_desc(
    String distance,
    int minutes,
    int ascent,
    int slope,
  );

  /// Primary CTA on off-trail sheet.
  ///
  /// In en, this message translates to:
  /// **'Show me the way'**
  String get off_trail_show_route;

  /// Sub-label or snooze action for off-trail sheet.
  ///
  /// In en, this message translates to:
  /// **'no alerts for 15 min'**
  String get off_trail_snooze_sub;

  /// Snooze CTA on off-trail sheet.
  ///
  /// In en, this message translates to:
  /// **'I know, I\'m going this way'**
  String get off_trail_snooze_cta;

  /// Escalation check-in dialog title.
  ///
  /// In en, this message translates to:
  /// **'Is everything okay?'**
  String get off_trail_checkin_title;

  /// Escalation check-in positive response.
  ///
  /// In en, this message translates to:
  /// **'Yes, I\'m fine'**
  String get off_trail_checkin_ok;

  /// Escalation check-in opens SOS screen.
  ///
  /// In en, this message translates to:
  /// **'I need help'**
  String get off_trail_checkin_help;

  /// Intro text on group sheet.
  ///
  /// In en, this message translates to:
  /// **'You see each other on the map and get an alert if someone falls behind.'**
  String get group_intro;

  /// Label above active group code.
  ///
  /// In en, this message translates to:
  /// **'Your group code'**
  String get group_your_code;

  /// Primary share button for group code.
  ///
  /// In en, this message translates to:
  /// **'Send code'**
  String get group_send_code;

  /// Button tooltip/label to toggle QR code.
  ///
  /// In en, this message translates to:
  /// **'Show QR code'**
  String get group_show_qr;

  /// Group member list header.
  ///
  /// In en, this message translates to:
  /// **'In group ({count})'**
  String group_members_title(int count);

  /// Member status when < 50 m away.
  ///
  /// In en, this message translates to:
  /// **'with you · {distance}'**
  String group_member_with_you(String distance);

  /// Member status when ahead.
  ///
  /// In en, this message translates to:
  /// **'ahead · {distance}'**
  String group_member_ahead(String distance);

  /// Member status when behind.
  ///
  /// In en, this message translates to:
  /// **'behind · {distance}'**
  String group_member_behind(String distance);

  /// Member status when off-trail.
  ///
  /// In en, this message translates to:
  /// **'went off trail'**
  String get group_member_off_trail;

  /// Label for join code field.
  ///
  /// In en, this message translates to:
  /// **'Got a code?'**
  String get group_join_label;

  /// Hint for join code field.
  ///
  /// In en, this message translates to:
  /// **'e.g. K7P4 2X9M'**
  String get group_join_hint;

  /// Button label to join group.
  ///
  /// In en, this message translates to:
  /// **'Join'**
  String get group_join;

  /// Bluetooth capability footnote in group sheet.
  ///
  /// In en, this message translates to:
  /// **'Also works without signal, over Bluetooth, as long as you stay within a few hundred metres.'**
  String get group_ble_note;

  /// Primary CTA to create a live group.
  ///
  /// In en, this message translates to:
  /// **'Create group'**
  String get group_create;

  /// Action to leave current group.
  ///
  /// In en, this message translates to:
  /// **'Leave group'**
  String get group_leave;

  /// Label for display name field.
  ///
  /// In en, this message translates to:
  /// **'Your name in the group'**
  String get group_display_name;

  /// Title of family live watch link row.
  ///
  /// In en, this message translates to:
  /// **'Link for family'**
  String get group_family_link;

  /// Description of family live watch link.
  ///
  /// In en, this message translates to:
  /// **'People at home can see where you are, no account or app needed.'**
  String get group_family_link_body;

  /// Badge/status when watch link is active.
  ///
  /// In en, this message translates to:
  /// **'Link is active'**
  String get group_family_link_active;

  /// Button to revoke active family watch link.
  ///
  /// In en, this message translates to:
  /// **'Stop link'**
  String get group_family_link_stop;

  /// Share message text for family link.
  ///
  /// In en, this message translates to:
  /// **'See where I am on the mountain: {url}'**
  String group_family_link_share(String url);

  /// Note shown when offline for family link.
  ///
  /// In en, this message translates to:
  /// **'The family link works only with signal.'**
  String get group_family_link_offline;

  /// Banner shown to all group members when watchActive.
  ///
  /// In en, this message translates to:
  /// **'Family is watching the group'**
  String get group_family_watching;

  /// Navigation alert when group member is >= 1 km behind.
  ///
  /// In en, this message translates to:
  /// **'{name} fell behind · {distance}'**
  String group_alert_behind(String name, String distance);

  /// Navigation alert when group member goes off trail.
  ///
  /// In en, this message translates to:
  /// **'{name} went off trail'**
  String group_alert_off_trail(String name);

  /// Plan hike form trail input label.
  ///
  /// In en, this message translates to:
  /// **'Trail / destination'**
  String get group_plan_trail_label;

  /// Plan hike form trail input hint.
  ///
  /// In en, this message translates to:
  /// **'e.g. Piatra Mare'**
  String get group_plan_trail_hint;

  /// Quick date chip tomorrow.
  ///
  /// In en, this message translates to:
  /// **'Tomorrow 08:30'**
  String get group_plan_tomorrow;

  /// Quick date chip Saturday.
  ///
  /// In en, this message translates to:
  /// **'Saturday 08:00'**
  String get group_plan_saturday;

  /// Quick date chip Sunday.
  ///
  /// In en, this message translates to:
  /// **'Sunday 08:30'**
  String get group_plan_sunday;

  /// Plan hike meeting point label.
  ///
  /// In en, this message translates to:
  /// **'Meeting point'**
  String get group_plan_meeting_label;

  /// Plan hike meeting point hint.
  ///
  /// In en, this message translates to:
  /// **'e.g. Trailhead parking'**
  String get group_plan_meeting_hint;

  /// Label beside attached code in plan form.
  ///
  /// In en, this message translates to:
  /// **'Attached group code:'**
  String get group_plan_attached_code;

  /// Copy plan invite button.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get group_plan_copy;

  /// Copied state on plan invite button.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get group_plan_copied;

  /// Share plan invite button.
  ///
  /// In en, this message translates to:
  /// **'Send invite'**
  String get group_plan_send_invite;

  /// Title line in planned hike share text.
  ///
  /// In en, this message translates to:
  /// **'Hike invite'**
  String get group_plan_invite_title;

  /// Date/time line in planned hike share text.
  ///
  /// In en, this message translates to:
  /// **'When: {when}'**
  String group_plan_when(String when);

  /// Meeting point line in planned hike share text.
  ///
  /// In en, this message translates to:
  /// **'Meeting point: {place}'**
  String group_plan_meeting_prefix(String place);

  /// Validation error for group code.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid 6- or 8-character code.'**
  String get group_code_invalid;

  /// Tooltip for copy group code button.
  ///
  /// In en, this message translates to:
  /// **'Copy code'**
  String get group_copy_code_tooltip;

  /// Tooltip for share group code button.
  ///
  /// In en, this message translates to:
  /// **'Share with friends'**
  String get group_share_code_tooltip;

  /// Caption next to QR code in group sheet.
  ///
  /// In en, this message translates to:
  /// **'Friends can scan this QR code to join right away (also works offline via Bluetooth).'**
  String get group_qr_hint;

  /// Label marking current user in group list.
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get group_you_label;

  /// Default display name when blank.
  ///
  /// In en, this message translates to:
  /// **'Hiker'**
  String get group_hiker_default;

  /// Title of the dialog shown at navigation start when the phone only shares an approximate location.
  ///
  /// In en, this message translates to:
  /// **'Approximate location'**
  String get approx_location_title;

  /// Body of the approximate-location dialog shown at navigation start.
  ///
  /// In en, this message translates to:
  /// **'Location is approximate. You need precise location for navigation.'**
  String get approx_location_body;

  /// Button that asks for precise location (iOS prompt or app settings on Android).
  ///
  /// In en, this message translates to:
  /// **'Enable precise location'**
  String get approx_location_enable;

  /// Button that starts navigation despite approximate location.
  ///
  /// In en, this message translates to:
  /// **'Continue anyway'**
  String get approx_location_continue;

  /// Fallback relative distance string.
  ///
  /// In en, this message translates to:
  /// **'{distance} away'**
  String group_away(String distance);

  /// Badge text when group is offline BLE.
  ///
  /// In en, this message translates to:
  /// **'Bluetooth Group · offline'**
  String get group_mode_ble;

  /// Badge text when group is online.
  ///
  /// In en, this message translates to:
  /// **'Active Group · Server + Bluetooth'**
  String get group_mode_online;

  /// Title of Waze report sheet.
  ///
  /// In en, this message translates to:
  /// **'What did you see?'**
  String get report_title;

  /// Subtitle of Waze report sheet.
  ///
  /// In en, this message translates to:
  /// **'Others see it on the map and get alerted when nearby.'**
  String get report_subtitle;

  /// Report category tile: bear.
  ///
  /// In en, this message translates to:
  /// **'Bear'**
  String get report_kind_bear;

  /// Report category tile: animals.
  ///
  /// In en, this message translates to:
  /// **'Animals'**
  String get report_kind_deer;

  /// Report category tile: shepherd dogs.
  ///
  /// In en, this message translates to:
  /// **'Shepherd dogs'**
  String get report_kind_dogs;

  /// Report category tile: ice or mud.
  ///
  /// In en, this message translates to:
  /// **'Ice / mud'**
  String get report_kind_ice_mud;

  /// Report category tile: fallen tree.
  ///
  /// In en, this message translates to:
  /// **'Fallen tree'**
  String get report_kind_fallen_tree;

  /// Report category tile: snow.
  ///
  /// In en, this message translates to:
  /// **'Snow'**
  String get report_kind_snow;

  /// Report category tile: spring.
  ///
  /// In en, this message translates to:
  /// **'Spring'**
  String get report_kind_spring;

  /// Report category tile: viewpoint.
  ///
  /// In en, this message translates to:
  /// **'Viewpoint'**
  String get report_kind_viewpoint;

  /// Report category tile: shelter.
  ///
  /// In en, this message translates to:
  /// **'Shelter'**
  String get report_kind_shelter;

  /// Label above report note input.
  ///
  /// In en, this message translates to:
  /// **'A few words (optional)'**
  String get report_note_label;

  /// Hint in report note input.
  ///
  /// In en, this message translates to:
  /// **'e.g. fresh tracks near the spring'**
  String get report_note_hint;

  /// Disabled primary CTA before selecting a category.
  ///
  /// In en, this message translates to:
  /// **'Choose what you saw'**
  String get report_pick_first;

  /// Enabled primary CTA with selected category.
  ///
  /// In en, this message translates to:
  /// **'Send: {kind}'**
  String report_send(String kind);

  /// Tooltip/label for gallery photo picker on report sheet.
  ///
  /// In en, this message translates to:
  /// **'Choose from gallery'**
  String get report_gallery;

  /// Privacy and quick-send hint on report sheet.
  ///
  /// In en, this message translates to:
  /// **'Photo location is removed automatically. Press and hold an icon to send right away.'**
  String get report_hold_hint;

  /// Title of nearby Waze alert prompt.
  ///
  /// In en, this message translates to:
  /// **'{kind} ahead'**
  String report_ahead_title(String kind);

  /// Meta line on nearby Waze alert prompt.
  ///
  /// In en, this message translates to:
  /// **'{distance} away · {ago} · {count, plural, =1{confirmed by 1 hiker} other{confirmed by {count} hikers}}'**
  String report_ahead_meta(String distance, String ago, num count);

  /// Confirm vote button on nearby hazard prompt.
  ///
  /// In en, this message translates to:
  /// **'Still there'**
  String get report_still_there;

  /// Dismiss vote button on nearby hazard prompt.
  ///
  /// In en, this message translates to:
  /// **'Gone'**
  String get report_gone;

  /// Confirm button on spring report prompt.
  ///
  /// In en, this message translates to:
  /// **'Water flowing'**
  String get report_spring_flowing;

  /// Dismiss button on spring report prompt.
  ///
  /// In en, this message translates to:
  /// **'Dry'**
  String get report_spring_dry;

  /// Header for 4-icon conditions strip.
  ///
  /// In en, this message translates to:
  /// **'Trail conditions today'**
  String get conditions_title;

  /// Contributor subtitle for conditions strip.
  ///
  /// In en, this message translates to:
  /// **'from {count} hikers'**
  String conditions_from(int count);

  /// Conditions strip icon label: mud.
  ///
  /// In en, this message translates to:
  /// **'Mud'**
  String get conditions_mud;

  /// Conditions strip icon label: fallen tree.
  ///
  /// In en, this message translates to:
  /// **'Fallen tree'**
  String get conditions_tree;

  /// Conditions strip icon label: snow.
  ///
  /// In en, this message translates to:
  /// **'Snow'**
  String get conditions_snow;

  /// Conditions strip icon label: spring water.
  ///
  /// In en, this message translates to:
  /// **'Water'**
  String get conditions_water;

  /// Android lock-screen notification title during navigation.
  ///
  /// In en, this message translates to:
  /// **'{instruction} · {distance}'**
  String lock_nav_title(String instruction, String distance);

  /// Android lock-screen notification body during navigation.
  ///
  /// In en, this message translates to:
  /// **'{remaining} left · arrive {eta} · sunset {sunset}'**
  String lock_nav_text(String remaining, String eta, String sunset);

  /// Android lock-screen hazard notification title.
  ///
  /// In en, this message translates to:
  /// **'{kind} {distance} ahead'**
  String lock_hazard_title(String kind, String distance);

  /// Android notification title when navigation finishes.
  ///
  /// In en, this message translates to:
  /// **'Well done, you finished the hike!'**
  String get lock_finished_title;

  /// Android notification body when navigation finishes.
  ///
  /// In en, this message translates to:
  /// **'{distance} · {duration} · tap to add photos and a note.'**
  String lock_finished_body(String distance, String duration);

  /// Resolve or cancel active SOS button label.
  ///
  /// In en, this message translates to:
  /// **'Resolved / Cancel SOS'**
  String get sos_banner_resolve;

  /// Active SOS banner line while queued locally offline without BLE.
  ///
  /// In en, this message translates to:
  /// **'SOS pending · retrying automatically'**
  String get sos_banner_pending_retry;

  /// Active SOS banner header while broadcasting over BLE without server confirm.
  ///
  /// In en, this message translates to:
  /// **'📡 Offline SOS · sent via Bluetooth'**
  String get sos_banner_offline_ble;

  /// Active SOS banner when zero responders have confirmed yet.
  ///
  /// In en, this message translates to:
  /// **'Active SOS · Broadcast to hikers within 5 km (waiting for responders)'**
  String get sos_banner_active_zero;

  /// Active SOS banner responder count base line.
  ///
  /// In en, this message translates to:
  /// **'SOS Active · {count, plural, =1{1 hiker is coming to you} other{{count} hikers are coming to you}}'**
  String sos_banner_active_responders(num count);

  /// Active SOS banner nearest responder distance and ETA suffix.
  ///
  /// In en, this message translates to:
  /// **'{base} · nearest {dist} (~{min} min)'**
  String sos_banner_nearest_suffix(String base, String dist, int min);

  /// Active SOS banner BLE acknowledgement count.
  ///
  /// In en, this message translates to:
  /// **'✓ Picked up via Bluetooth by {count, plural, =1{1 hiker} other{{count} hikers}}{etaSuffix}'**
  String sos_banner_ble_acks(num count, String etaSuffix);

  /// Active SOS banner when a BLE alert was relayed online.
  ///
  /// In en, this message translates to:
  /// **'✓ Alert reached server via nearby hiker'**
  String get sos_banner_relayed_online;

  /// Active SOS banner offline BLE explanation body.
  ///
  /// In en, this message translates to:
  /// **'Alert is automatically broadcast via Bluetooth and will sync online once signal returns.'**
  String get sos_banner_offline_info;

  /// Active SOS banner offline battery saving tip.
  ///
  /// In en, this message translates to:
  /// **'🔋 Offline battery saver: turn on Airplane Mode, keep Bluetooth and GPS active, and lock your screen.'**
  String get sos_banner_battery_tip;

  /// Responder banner title when SOS alert arrived via Bluetooth.
  ///
  /// In en, this message translates to:
  /// **'🆘 Nearby SOS Alert · via Bluetooth'**
  String get sos_responder_ble_header;

  /// Responder banner title when SOS alert arrived online.
  ///
  /// In en, this message translates to:
  /// **'🆘 Nearby hiker needs help!'**
  String get sos_responder_online_header;

  /// Responder banner BLE relay hop count.
  ///
  /// In en, this message translates to:
  /// **'{hops, plural, =1{1-hop relay} other{{hops}-hop relay}}'**
  String sos_responder_hops(num hops);

  /// Responder banner status when responding offline via BLE.
  ///
  /// In en, this message translates to:
  /// **'Offline rescue route active · confirmation sent via Bluetooth'**
  String get sos_responder_ble_ack_sent;

  /// Responder banner status when DEM A* route is active online.
  ///
  /// In en, this message translates to:
  /// **'DEM A* rescue route active ({count} responders)'**
  String sos_responder_dem_route(int count);

  /// Ridge border county badge on Salvamont card.
  ///
  /// In en, this message translates to:
  /// **'Ridge {counties}'**
  String sos_salvamont_ridge(String counties);

  /// Button label to calculate terrain route to Salvamont base.
  ///
  /// In en, this message translates to:
  /// **'Terrain route to {name}'**
  String sos_terrain_route_to(String name);

  /// Header title on the Community screen.
  ///
  /// In en, this message translates to:
  /// **'Community'**
  String get community_title;

  /// Community tab: followed hikers feed.
  ///
  /// In en, this message translates to:
  /// **'Friends'**
  String get community_tab_friends;

  /// Community tab: nearby public hikes.
  ///
  /// In en, this message translates to:
  /// **'Near me'**
  String get community_tab_nearby;

  /// Community tab: all public hikes in country.
  ///
  /// In en, this message translates to:
  /// **'Recent'**
  String get community_tab_country;

  /// Feed headline when hiker climbed a named peak.
  ///
  /// In en, this message translates to:
  /// **'{name} climbed {peak}'**
  String community_post_summit(String name, String peak);

  /// Feed headline when hiker completed a trail.
  ///
  /// In en, this message translates to:
  /// **'{name} hiked {trail}'**
  String community_post_hiked(String name, String trail);

  /// Feed headline when author added a planned route.
  ///
  /// In en, this message translates to:
  /// **'{name} added {trail}'**
  String community_post_added(String name, String trail);

  /// Feed headline when author shared a list.
  ///
  /// In en, this message translates to:
  /// **'{name} made a list: {list}'**
  String community_post_list(String name, String list);

  /// Bravo cheer button label on trail post card.
  ///
  /// In en, this message translates to:
  /// **'Bravo! · {count}'**
  String community_bravo(int count);

  /// Comments button label on community post card.
  ///
  /// In en, this message translates to:
  /// **'Comments · {count}'**
  String community_comments(int count);

  /// Action on community post to save/download trail.
  ///
  /// In en, this message translates to:
  /// **'Me too'**
  String get community_want_too;

  /// Toast after saving a trail from community.
  ///
  /// In en, this message translates to:
  /// **'Saved. Find it in Saved.'**
  String get community_saved_toast;

  /// Guest prompt on Friends tab.
  ///
  /// In en, this message translates to:
  /// **'Sign in to see your friends\' hikes.'**
  String get community_friends_guest;

  /// Empty state on Friends tab when following 0 users.
  ///
  /// In en, this message translates to:
  /// **'You don\'t follow anyone yet.'**
  String get community_friends_empty;

  /// Button switching from empty Friends tab to Near me.
  ///
  /// In en, this message translates to:
  /// **'See hikes near you'**
  String get community_friends_empty_action;

  /// Note when nearby community uses map center fallback.
  ///
  /// In en, this message translates to:
  /// **'Showing what\'s around the map.'**
  String get community_nearby_map_fallback;

  /// Empty state for community feed tabs.
  ///
  /// In en, this message translates to:
  /// **'Nothing here yet.'**
  String get community_empty;

  /// Capitalized stat label for distance on community post cards.
  ///
  /// In en, this message translates to:
  /// **'Distance'**
  String get community_stat_distance;

  /// Capitalized stat label for ascent on community post cards.
  ///
  /// In en, this message translates to:
  /// **'Ascent'**
  String get community_stat_ascent;

  /// Capitalized stat label for time on community post cards.
  ///
  /// In en, this message translates to:
  /// **'Time'**
  String get community_stat_time;

  /// Account gate copy for AccountReason.community.
  ///
  /// In en, this message translates to:
  /// **'Create an account to see what your friends are up to and who cheered you on.'**
  String get account_needed_community;

  /// Notifications screen title and bell label.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get notifications_title;

  /// Empty state on Notifications screen.
  ///
  /// In en, this message translates to:
  /// **'Nothing new yet.'**
  String get notifications_empty;

  /// Notification text for trail_like.
  ///
  /// In en, this message translates to:
  /// **'{user} cheered {trail}'**
  String notif_trail_like(String user, String trail);

  /// Notification text for trail_comment.
  ///
  /// In en, this message translates to:
  /// **'{user} wrote on {trail}'**
  String notif_trail_comment(String user, String trail);

  /// Notification text for new_follower.
  ///
  /// In en, this message translates to:
  /// **'{user} follows you now'**
  String notif_new_follower(String user);

  /// Notification text for trail_share.
  ///
  /// In en, this message translates to:
  /// **'{user} sent you a trail'**
  String notif_trail_share(String user);

  /// Notification text for list_share.
  ///
  /// In en, this message translates to:
  /// **'{user} sent you a list'**
  String notif_list_share(String user);

  /// Notification text for summit_log_create.
  ///
  /// In en, this message translates to:
  /// **'{user} hiked {trail}'**
  String notif_summit_log_create(String user, String trail);

  /// Notification text for mention notifications.
  ///
  /// In en, this message translates to:
  /// **'{user} mentioned you on {trail}'**
  String notif_mention(String user, String trail);

  /// Display name shown on Me screen for guests.
  ///
  /// In en, this message translates to:
  /// **'No account'**
  String get me_guest_name;

  /// Following count under Me header.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 friend} other{{count} friends}}'**
  String me_friends(num count);

  /// Public hikes count under Me header.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 public hike} other{{count} public hikes}}'**
  String me_public_hikes(num count);

  /// Year summary card heading on Me screen.
  ///
  /// In en, this message translates to:
  /// **'{year} in the mountains'**
  String me_year_title(int year);

  /// Year card label for hike count.
  ///
  /// In en, this message translates to:
  /// **'hikes'**
  String get me_year_hikes;

  /// Year card label for distance walked.
  ///
  /// In en, this message translates to:
  /// **'walked'**
  String get me_year_walked;

  /// Year card label for elevation climbed.
  ///
  /// In en, this message translates to:
  /// **'climbed'**
  String get me_year_climbed;

  /// Empty line on year card when 0 hikes.
  ///
  /// In en, this message translates to:
  /// **'No hikes this year yet.'**
  String get me_year_none;

  /// Everest comparison below 8849 m.
  ///
  /// In en, this message translates to:
  /// **'You climbed {pct}% of an Everest.'**
  String me_everest_pct(int pct);

  /// Everest comparison at or above 8849 m.
  ///
  /// In en, this message translates to:
  /// **'You climbed {whole, plural, one{1 Everest} other{{whole} Everests}}{frac, select, none{} third{ and a third} half{ and a half} twothirds{ and two thirds} other{}}.'**
  String me_everest(num whole, String frac);

  /// Massifs card title on Me screen.
  ///
  /// In en, this message translates to:
  /// **'My massifs'**
  String get me_massifs_title;

  /// Massifs progress readout.
  ///
  /// In en, this message translates to:
  /// **'{done} of {total}'**
  String me_massifs_count(int done, int total);

  /// Monthly streak card title.
  ///
  /// In en, this message translates to:
  /// **'One hike a month'**
  String get me_month_title;

  /// Monthly hike streak readout.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Start this month} one{1 month in a row} other{{count} months in a row}}'**
  String me_month_streak(num count);

  /// Row title opening Journal screen.
  ///
  /// In en, this message translates to:
  /// **'My journal'**
  String get me_journal_row;

  /// Row subtitle for My journal.
  ///
  /// In en, this message translates to:
  /// **'Peaks, kilometres, map of your hikes'**
  String get me_journal_sub;

  /// Row title opening Packing list screen.
  ///
  /// In en, this message translates to:
  /// **'What to pack'**
  String get me_packing_row;

  /// Row subtitle for What to pack.
  ///
  /// In en, this message translates to:
  /// **'Short list by season and length'**
  String get me_packing_sub;

  /// Direct emergency contact row on Me screen.
  ///
  /// In en, this message translates to:
  /// **'Emergency contact'**
  String get me_emergency_row;

  /// Subtitle when no emergency contact is configured.
  ///
  /// In en, this message translates to:
  /// **'Not set'**
  String get me_emergency_none;

  /// Journal section 1: map heading.
  ///
  /// In en, this message translates to:
  /// **'Map of my hikes'**
  String get journal_map;

  /// Journal section 2: km per year.
  ///
  /// In en, this message translates to:
  /// **'Kilometres per year'**
  String get journal_km_year;

  /// Journal section 3: climbed peaks.
  ///
  /// In en, this message translates to:
  /// **'Peaks climbed'**
  String get journal_peaks;

  /// Journal section 4: 32 massifs.
  ///
  /// In en, this message translates to:
  /// **'Massifs'**
  String get journal_massifs;

  /// Journal empty state.
  ///
  /// In en, this message translates to:
  /// **'No hikes yet. Start one from Explore.'**
  String get journal_empty;

  /// Banner when journal stats are offline/local only.
  ///
  /// In en, this message translates to:
  /// **'Showing hikes on this phone only.'**
  String get journal_partial;

  /// Title of packing list screen.
  ///
  /// In en, this message translates to:
  /// **'What to pack'**
  String get packing_title;

  /// Season filter row title.
  ///
  /// In en, this message translates to:
  /// **'Season'**
  String get packing_season;

  /// Season chip: summer.
  ///
  /// In en, this message translates to:
  /// **'Summer'**
  String get packing_summer;

  /// Season chip: spring/autumn.
  ///
  /// In en, this message translates to:
  /// **'Spring or autumn'**
  String get packing_shoulder;

  /// Season chip: winter.
  ///
  /// In en, this message translates to:
  /// **'Winter'**
  String get packing_winter;

  /// Duration filter row title.
  ///
  /// In en, this message translates to:
  /// **'How long'**
  String get packing_duration;

  /// Duration chip: hours.
  ///
  /// In en, this message translates to:
  /// **'A few hours'**
  String get packing_hours;

  /// Duration chip: day.
  ///
  /// In en, this message translates to:
  /// **'A full day'**
  String get packing_day;

  /// Duration chip: multi-day.
  ///
  /// In en, this message translates to:
  /// **'Several days'**
  String get packing_days;

  /// Altitude filter row title.
  ///
  /// In en, this message translates to:
  /// **'How high'**
  String get packing_altitude;

  /// Altitude chip: low.
  ///
  /// In en, this message translates to:
  /// **'Below 1 500 m'**
  String get packing_low;

  /// Altitude chip: mid.
  ///
  /// In en, this message translates to:
  /// **'1 500 – 2 000 m'**
  String get packing_mid;

  /// Altitude chip: high.
  ///
  /// In en, this message translates to:
  /// **'Above 2 000 m'**
  String get packing_high;

  /// Packing item: water.
  ///
  /// In en, this message translates to:
  /// **'Water (at least 1.5 l)'**
  String get pack_water;

  /// Packing item: food.
  ///
  /// In en, this message translates to:
  /// **'Food and something sweet'**
  String get pack_food;

  /// Packing item: phone & power bank.
  ///
  /// In en, this message translates to:
  /// **'Charged phone + power bank'**
  String get pack_phone;

  /// Packing item: offline map.
  ///
  /// In en, this message translates to:
  /// **'Map downloaded offline'**
  String get pack_map;

  /// Packing item: first-aid kit.
  ///
  /// In en, this message translates to:
  /// **'First-aid kit'**
  String get pack_firstaid;

  /// Packing item: whistle.
  ///
  /// In en, this message translates to:
  /// **'Whistle'**
  String get pack_whistle;

  /// Packing item: headlamp.
  ///
  /// In en, this message translates to:
  /// **'Head torch'**
  String get pack_headlamp;

  /// Packing item: rain jacket.
  ///
  /// In en, this message translates to:
  /// **'Rain jacket'**
  String get pack_rain;

  /// Packing item: warm fleece.
  ///
  /// In en, this message translates to:
  /// **'Warm layer (fleece)'**
  String get pack_warm;

  /// Packing item: hat & gloves.
  ///
  /// In en, this message translates to:
  /// **'Hat and gloves'**
  String get pack_hat_gloves;

  /// Packing item: sunglasses & sunscreen.
  ///
  /// In en, this message translates to:
  /// **'Sunglasses and sunscreen'**
  String get pack_sun;

  /// Packing item: hiking boots.
  ///
  /// In en, this message translates to:
  /// **'Boots with good grip'**
  String get pack_boots;

  /// Packing item: poles.
  ///
  /// In en, this message translates to:
  /// **'Trekking poles'**
  String get pack_poles;

  /// Packing item: crampons.
  ///
  /// In en, this message translates to:
  /// **'Crampons or microspikes'**
  String get pack_crampons;

  /// Packing item: gaiters.
  ///
  /// In en, this message translates to:
  /// **'Gaiters'**
  String get pack_gaiters;

  /// Packing item: sleeping bag.
  ///
  /// In en, this message translates to:
  /// **'Sleeping bag'**
  String get pack_sleeping;

  /// Packing item: shelter.
  ///
  /// In en, this message translates to:
  /// **'Tent or a cabin booking'**
  String get pack_shelter;

  /// Packing item: water purification.
  ///
  /// In en, this message translates to:
  /// **'Water purification tablets'**
  String get pack_purify;

  /// Packing item: ID + cash.
  ///
  /// In en, this message translates to:
  /// **'ID + cash'**
  String get pack_id_cash;

  /// Packing item: rubbish bag.
  ///
  /// In en, this message translates to:
  /// **'Bag for rubbish'**
  String get pack_trash;

  /// Dialable Salvamont footer on packing screen.
  ///
  /// In en, this message translates to:
  /// **'Salvamont 0725 826 668'**
  String get packing_footer;

  /// Settings section 1 header.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get settings_section_account;

  /// Settings section 2 header.
  ///
  /// In en, this message translates to:
  /// **'Map and app'**
  String get settings_section_app;

  /// Settings section 3 header.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get settings_section_about;

  /// Kind label of a Salvamont refuge point in its map sheet.
  ///
  /// In en, this message translates to:
  /// **'Rescue refuge (unmanned)'**
  String get salvamont_kind_refuge;

  /// Kind label of a seasonal Salvamont post.
  ///
  /// In en, this message translates to:
  /// **'Seasonal rescue post'**
  String get salvamont_kind_seasonal;

  /// Kind label of a permanent Salvamont base.
  ///
  /// In en, this message translates to:
  /// **'Rescue base, 24/7'**
  String get salvamont_kind_base;

  /// Suffix after a distance and direction, measured from the trail.
  ///
  /// In en, this message translates to:
  /// **'from the trail'**
  String get salvamont_from_trail;

  /// Suffix after a distance and direction, measured from the user.
  ///
  /// In en, this message translates to:
  /// **'from you'**
  String get salvamont_from_you;

  /// Button in the Salvamont point sheet that plans a route to it.
  ///
  /// In en, this message translates to:
  /// **'Route to the Salvamont base'**
  String get salvamont_route_to_base;

  /// Badge on a report photo taken at the reported spot.
  ///
  /// In en, this message translates to:
  /// **'Photo verified on site'**
  String get waze_photo_verified;

  /// Label on a report photo whose EXIF data was stripped.
  ///
  /// In en, this message translates to:
  /// **'Photo with location removed'**
  String get waze_photo_exif_stripped;

  /// Relative time for a report confirmed less than a minute ago.
  ///
  /// In en, this message translates to:
  /// **'just now'**
  String get waze_ago_now;

  /// Relative time in minutes.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min ago'**
  String waze_ago_minutes(int minutes);

  /// Relative time in hours.
  ///
  /// In en, this message translates to:
  /// **'{hours} h ago'**
  String waze_ago_hours(int hours);

  /// Relative time in days.
  ///
  /// In en, this message translates to:
  /// **'{days, plural, =1{1 day ago} other{{days} days ago}}'**
  String waze_ago_days(int days);

  /// Checkbox in the trail filter.
  ///
  /// In en, this message translates to:
  /// **'By train (reachable from a railway station)'**
  String get filter_train_accessible;

  /// Row in the trail filter that opens the sort screen.
  ///
  /// In en, this message translates to:
  /// **'Sort by'**
  String get sort_by;

  /// Compact duration with hours and minutes.
  ///
  /// In en, this message translates to:
  /// **'{hours} h {minutes} min'**
  String duration_hours_minutes(int hours, int minutes);

  /// Compact duration, whole hours.
  ///
  /// In en, this message translates to:
  /// **'{hours} h'**
  String duration_hours_only(int hours);

  /// Compact duration, minutes only.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min'**
  String duration_minutes_only(int minutes);

  /// Accessibility label for map zoom in button.
  ///
  /// In en, this message translates to:
  /// **'Zoom in'**
  String get map_zoom_in_a11y;

  /// Accessibility label for map zoom out button.
  ///
  /// In en, this message translates to:
  /// **'Zoom out'**
  String get map_zoom_out_a11y;

  /// Quick filter chip label for loop trails.
  ///
  /// In en, this message translates to:
  /// **'Loop'**
  String get chip_loop;

  /// Primary action label to finish active navigation or recorded hike.
  ///
  /// In en, this message translates to:
  /// **'Finish hike'**
  String get nav_finish_tour;

  /// Section title on trail page listing connecting trails.
  ///
  /// In en, this message translates to:
  /// **'You can keep going'**
  String get trail_connections_title;

  /// Suggestion line for continuing onto a nearby trail.
  ///
  /// In en, this message translates to:
  /// **'Continue with {name}'**
  String trail_connection_plain(String name);

  /// Suggestion line for linking to a trail that ends near a train station.
  ///
  /// In en, this message translates to:
  /// **'Link it with {name} to reach {station} station'**
  String trail_connection_station(String name, String station);

  /// Subtitle showing how far the connecting trail starts from the end of the current trail.
  ///
  /// In en, this message translates to:
  /// **'starts {distance} from the end'**
  String trail_connection_gap(String distance);

  /// Attribution badge on trail photos.
  ///
  /// In en, this message translates to:
  /// **'Photo: {author} · {license}'**
  String photo_credit(String author, String license);

  /// Hint pill shown when satellite overlay is enabled while zoomed in too close.
  ///
  /// In en, this message translates to:
  /// **'Satellite layers are sharp only from far away'**
  String get layers_zoom_hint;

  /// Action button label in the satellite zoom hint pill.
  ///
  /// In en, this message translates to:
  /// **'Zoom out'**
  String get layers_zoom_hint_action;

  /// Header above current coordinates on the active SOS banner.
  ///
  /// In en, this message translates to:
  /// **'You are here'**
  String get sos_active_here;

  /// Button label to call national Salvamont dispatch with its phone number.
  ///
  /// In en, this message translates to:
  /// **'Salvamont {phone}'**
  String sos_active_salvamont_national(String phone);

  /// Tappable line showing the nearest Salvamont base and phone number on an active SOS.
  ///
  /// In en, this message translates to:
  /// **'Nearest base: {name} · {phone}'**
  String sos_active_nearest_base(String name, String phone);

  /// Ridge wind speed and gusts at the target arrival or current hour.
  ///
  /// In en, this message translates to:
  /// **'Ridge wind at {time}: {wind} km/h, gusts {gust}'**
  String trail_weather_ridge_now(String time, int wind, int gust);

  /// Warning line when stronger ridge wind is expected later today.
  ///
  /// In en, this message translates to:
  /// **'Stronger at {time}: {wind} km/h'**
  String trail_weather_ridge_later(String time, int wind);

  /// Explanation shown before asking for step counter permission.
  ///
  /// In en, this message translates to:
  /// **'So we know when you\'re standing still and your dot stops jumping'**
  String get steps_permission_reason;

  /// Accept button on the step counter permission dialog.
  ///
  /// In en, this message translates to:
  /// **'Allow'**
  String get steps_permission_allow;

  /// Button offering to rejoin the last group the user left.
  ///
  /// In en, this message translates to:
  /// **'Rejoin group {code}'**
  String group_rejoin_last(String code);

  /// Message shown when a trail group has expired or ended.
  ///
  /// In en, this message translates to:
  /// **'This group has ended. Make a new one.'**
  String get group_expired;

  /// Notice when a group operates over Bluetooth only without internet.
  ///
  /// In en, this message translates to:
  /// **'No internet. The group works over Bluetooth only, with phones close by.'**
  String get group_offline_fallback;

  /// Subtitle showing how many minutes ago a group member was last seen.
  ///
  /// In en, this message translates to:
  /// **'seen {minutes} min ago'**
  String group_member_last_seen(int minutes);

  /// Status row shown while waiting for network to reconnect a saved group.
  ///
  /// In en, this message translates to:
  /// **'Waiting for signal to reconnect the group'**
  String get group_waiting_network;

  /// Banner title when user walks an alternate path toward the same destination.
  ///
  /// In en, this message translates to:
  /// **'Another path to {destination}'**
  String route_switch_title(String destination);

  /// Banner body when alternate path is longer than remaining planned trail.
  ///
  /// In en, this message translates to:
  /// **'{extraKm} km and {extraMin} min more than the planned trail'**
  String route_switch_body(String extraKm, int extraMin);

  /// Banner body when alternate path is shorter than remaining planned trail.
  ///
  /// In en, this message translates to:
  /// **'{savedKm} km shorter than the planned trail'**
  String route_switch_body_shorter(String savedKm);

  /// Primary action to accept switching to the alternate route.
  ///
  /// In en, this message translates to:
  /// **'Yes, switch'**
  String get route_switch_accept;

  /// Secondary action to keep the originally planned trail.
  ///
  /// In en, this message translates to:
  /// **'Stay on mine'**
  String get route_switch_keep;

  /// Offline banner asking whether to mute off-trail alerts on another path.
  ///
  /// In en, this message translates to:
  /// **'Looks like another path to {destination}. Stop the alerts?'**
  String route_switch_offline(String destination);

  /// Confirm button to mute off-trail alerts on an offline alternate path.
  ///
  /// In en, this message translates to:
  /// **'Yes'**
  String get route_switch_offline_yes;

  /// Decline button on the offline alternate path alert prompt.
  ///
  /// In en, this message translates to:
  /// **'No'**
  String get route_switch_offline_no;

  /// Fallback destination noun when trail name has no destination segment.
  ///
  /// In en, this message translates to:
  /// **'your destination'**
  String get route_switch_destination_fallback;

  /// Headline on incoming SOS full-screen alert.
  ///
  /// In en, this message translates to:
  /// **'{name} needs help'**
  String incoming_sos_title(String name);

  /// Fallback name when incoming SOS sender name is empty.
  ///
  /// In en, this message translates to:
  /// **'Someone'**
  String get incoming_sos_someone;

  /// Distance line on incoming SOS screen and notification.
  ///
  /// In en, this message translates to:
  /// **'{distance} from you'**
  String incoming_sos_distance(String distance);

  /// Button to start routing or open directions to the SOS sender.
  ///
  /// In en, this message translates to:
  /// **'Go to them'**
  String get incoming_sos_navigate;

  /// Button to notify the SOS sender that help is on the way.
  ///
  /// In en, this message translates to:
  /// **'I\'m coming'**
  String get incoming_sos_coming;

  /// Button to silence the alarm and dismiss the incoming SOS screen.
  ///
  /// In en, this message translates to:
  /// **'Seen'**
  String get incoming_sos_seen;

  /// Message shown when an incoming SOS alert has been resolved.
  ///
  /// In en, this message translates to:
  /// **'{name} doesn\'t need help anymore'**
  String incoming_sos_resolved(String name);

  /// Confirmation toast after sending an SOS coming response.
  ///
  /// In en, this message translates to:
  /// **'We told them you\'re coming'**
  String get incoming_sos_coming_sent;

  /// Error toast when sending an SOS coming response fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t send it. Try again when you have signal.'**
  String get incoming_sos_coming_failed;

  /// Android notification channel name for incoming SOS alerts.
  ///
  /// In en, this message translates to:
  /// **'SOS from other hikers'**
  String get incoming_sos_channel_name;

  /// Android notification channel description for incoming SOS alerts.
  ///
  /// In en, this message translates to:
  /// **'Rings when someone near you asks for help'**
  String get incoming_sos_channel_description;

  /// Explanation shown before requesting Android 14+ full-screen intent permission.
  ///
  /// In en, this message translates to:
  /// **'So SOS alerts can cover the whole screen, even when the phone is locked'**
  String get incoming_sos_fullscreen_reason;

  /// Accept button on the full-screen intent permission dialog.
  ///
  /// In en, this message translates to:
  /// **'Allow'**
  String get incoming_sos_fullscreen_allow;

  /// Settings About row to export and share the on-device error log.
  ///
  /// In en, this message translates to:
  /// **'Send error log'**
  String get crash_log_share;

  /// Hint shown when compass heading accuracy is poor.
  ///
  /// In en, this message translates to:
  /// **'Calibrate the compass: move the phone in a figure 8'**
  String get compass_calibrate_hint;

  /// Dialog title shown after repeated short launches with a saved session.
  ///
  /// In en, this message translates to:
  /// **'Continue your hike?'**
  String get nav_continue_session_title;

  /// Dialog body shown after two unexpected short launches.
  ///
  /// In en, this message translates to:
  /// **'The app closed unexpectedly twice.'**
  String get nav_continue_session_body;

  /// Confirm button to resume the saved hike after crash loop.
  ///
  /// In en, this message translates to:
  /// **'Yes, continue'**
  String get nav_continue_session_yes;

  /// Decline button to discard the saved hike after crash loop.
  ///
  /// In en, this message translates to:
  /// **'No, end the hike'**
  String get nav_continue_session_no;

  /// Banner shown during safe-start navigation with camera follow disabled.
  ///
  /// In en, this message translates to:
  /// **'The app closed twice. Map follow is off; tap the arrow to turn it on.'**
  String get nav_safe_start_banner;

  /// Tooltip for button that minimises active hike to browse main map.
  ///
  /// In en, this message translates to:
  /// **'Map'**
  String get nav_minimize_map;

  /// Mini bar label shown across screens while trail navigation is minimised.
  ///
  /// In en, this message translates to:
  /// **'On a hike · {trail} · {km} km left'**
  String nav_mini_bar(String trail, String km);

  /// Mini bar label shown across screens while free recording is minimised.
  ///
  /// In en, this message translates to:
  /// **'Recording · {km} km'**
  String nav_mini_bar_recording(String km);

  /// Semantics/button label to return from mini bar to active hike.
  ///
  /// In en, this message translates to:
  /// **'Back to the hike'**
  String get nav_mini_bar_return;

  /// Primary trail page button when another hike is currently active.
  ///
  /// In en, this message translates to:
  /// **'Switch to this trail'**
  String get trail_switch_to_this;

  /// Confirmation dialog title before switching active hike to another trail.
  ///
  /// In en, this message translates to:
  /// **'Switch trail?'**
  String get trail_switch_confirm_title;

  /// Confirmation dialog body explaining what happens when switching trails.
  ///
  /// In en, this message translates to:
  /// **'What you walked so far stays saved. We\'ll take you the shortest way to the new trail.'**
  String get trail_switch_confirm_body;

  /// Confirm button to switch to the selected trail.
  ///
  /// In en, this message translates to:
  /// **'Switch'**
  String get trail_switch_confirm_yes;

  /// Cancel button to stay on the current trail.
  ///
  /// In en, this message translates to:
  /// **'Keep mine'**
  String get trail_switch_confirm_no;

  /// Message shown when selected trail is too far away to switch to.
  ///
  /// In en, this message translates to:
  /// **'This trail is {km} km away. Start it when you\'re closer.'**
  String trail_switch_too_far(String km);

  /// Message shown when attempting to switch trails before a GPS fix is available.
  ///
  /// In en, this message translates to:
  /// **'Waiting for your GPS position. Try again in a moment.'**
  String get trail_switch_no_position;

  /// Warning shown when trail switch approach falls back to a straight line.
  ///
  /// In en, this message translates to:
  /// **'No route found: we show the straight line to the trail. Watch your step.'**
  String get trail_switch_straight_line;

  /// Error toast when switching active trail fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t switch the trail.'**
  String get trail_switch_failed;

  /// Maneuver instruction for the approach segment to a switched trail.
  ///
  /// In en, this message translates to:
  /// **'Walk to the trail'**
  String get trail_switch_approach;

  /// Title of the peak finder sheet.
  ///
  /// In en, this message translates to:
  /// **'Which peak is in front of me?'**
  String get peak_finder_title;

  /// Banner shown in peak finder when user is standing on a named peak.
  ///
  /// In en, this message translates to:
  /// **'You\'re on {name} ({ele} m)'**
  String peak_finder_on_peak(String name, int ele);

  /// Action label to highlight a peak from peak finder on the map.
  ///
  /// In en, this message translates to:
  /// **'On the map'**
  String get peak_finder_show_on_map;

  /// Tag for peaks whose line-of-sight occlusion lacks DEM terrain data.
  ///
  /// In en, this message translates to:
  /// **'unverified'**
  String get peak_unverified;

  /// Banner shown during cold-start GPS lock stabilization.
  ///
  /// In en, this message translates to:
  /// **'Stabilizing GPS lock ({count}/{total})…'**
  String gpsWarmupBanner(int count, int total);

  /// Warning title when battery saver is active and might throttle GPS.
  ///
  /// In en, this message translates to:
  /// **'Battery saver active — GPS may pause'**
  String get gpsHealthBatteryWarningTitle;

  /// Warning body explaining how battery optimization can stop GPS tracking in pocket.
  ///
  /// In en, this message translates to:
  /// **'Allow unrestricted battery use so your track doesn\'t pause in your pocket.'**
  String get gpsHealthBatteryWarningBody;

  /// Button to open battery optimization settings or request unrestricted battery use.
  ///
  /// In en, this message translates to:
  /// **'Allow unrestricted'**
  String get gpsHealthFixBatteryButton;

  /// Banner indicating GPS signal hasn't updated and watchdog is restarting receiver.
  ///
  /// In en, this message translates to:
  /// **'GPS signal stalled for {seconds}s — restarting…'**
  String gpsHealthOldLocationBanner(int seconds);

  /// Banner warning user of poor horizontal GPS accuracy.
  ///
  /// In en, this message translates to:
  /// **'Weak GPS accuracy ({accuracy} m) — keep phone near top of pack'**
  String gpsHealthExcursionBanner(int accuracy);

  /// Toast notification after automatic GPS restart attempt.
  ///
  /// In en, this message translates to:
  /// **'Restarted GPS receiver to recover signal.'**
  String get gpsHealthRestartedToast;

  /// Hint when automatic GPS recovery retries have been exhausted.
  ///
  /// In en, this message translates to:
  /// **'Auto-recovery exhausted. Check phone GPS and battery settings.'**
  String get gpsHealthManualRecoveryHint;

  /// Screen or sheet title for cropping start or end of recorded track.
  ///
  /// In en, this message translates to:
  /// **'Crop track ends'**
  String get cropTrackTitle;

  /// Banner suggesting to trim driving segment at the end of a recorded hike.
  ///
  /// In en, this message translates to:
  /// **'Looks like you drove the last {minutes} min. Trim that part?'**
  String cropTrackVehicleBanner(int minutes);

  /// Action button to automatically trim detected driving segment.
  ///
  /// In en, this message translates to:
  /// **'Trim driving tail'**
  String get cropTrackTrimAction;

  /// Label for the start crop handle or point.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get cropTrackStartLabel;

  /// Label for the end crop handle or point.
  ///
  /// In en, this message translates to:
  /// **'End'**
  String get cropTrackEndLabel;

  /// Button to apply selected crop to track.
  ///
  /// In en, this message translates to:
  /// **'Apply crop'**
  String get cropTrackApplyButton;

  /// Label for the high-contrast Sun Mode toggle switch in appearance settings.
  ///
  /// In en, this message translates to:
  /// **'Sun Mode (high contrast)'**
  String get sunModeToggleLabel;

  /// Sticky bottom bar action button to begin navigating the trail.
  ///
  /// In en, this message translates to:
  /// **'Start navigation'**
  String get trailStickyStartNav;

  /// Sticky bottom bar action button to download the trail and map area offline.
  ///
  /// In en, this message translates to:
  /// **'Download offline'**
  String get trailStickyDownload;

  /// Sticky bottom bar status indicator when the trail is already saved offline.
  ///
  /// In en, this message translates to:
  /// **'Saved offline'**
  String get trailStickyDownloaded;

  /// Section header for same-day trail condition reports.
  ///
  /// In en, this message translates to:
  /// **'Today on the trail'**
  String get trailTodayConditionsTitle;

  /// Empty state text when there are no recent trail condition reports.
  ///
  /// In en, this message translates to:
  /// **'No recent reports. Be the first to report trail conditions.'**
  String get trailTodayNoReports;

  /// Microcopy hint on the navigation finish button explaining the hold-to-confirm action.
  ///
  /// In en, this message translates to:
  /// **'Hold 1.5s to finish'**
  String get hudHoldToFinishHint;

  /// Accessibility action label for users who prefer tap-based finish confirmation.
  ///
  /// In en, this message translates to:
  /// **'Open finish dialog'**
  String get hudHoldToFinishAccessibilityHint;

  /// Header for GPS sensor and barometer hardware status sheet.
  ///
  /// In en, this message translates to:
  /// **'GPS & Barometer status'**
  String get gpsDiagnosticsTitle;

  /// Label for horizontal and vertical accuracy readout in GPS diagnostics.
  ///
  /// In en, this message translates to:
  /// **'Horizontal / vertical accuracy'**
  String get gpsDiagnosticsAccuracy;

  /// Label for OS battery optimization status in GPS diagnostics.
  ///
  /// In en, this message translates to:
  /// **'Battery optimization'**
  String get gpsDiagnosticsBatteryOpt;

  /// Label for count of automatic GPS watchdog recovery attempts.
  ///
  /// In en, this message translates to:
  /// **'Auto-recoveries'**
  String get gpsDiagnosticsRecoveryCount;

  /// Toast shown when user attempts to activate more than the allowed maximum number of overlays.
  ///
  /// In en, this message translates to:
  /// **'You can enable up to {max} overlays at once.'**
  String mapLayersMaxOverlaysToast(int max);

  /// Title of the bottom sheet or overlay showing the map layer quick legend.
  ///
  /// In en, this message translates to:
  /// **'Quick legend'**
  String get mapLayersLegendTitle;

  /// Title for the estimated trail surface type breakdown.
  ///
  /// In en, this message translates to:
  /// **'Estimated surface'**
  String get surfaceBreakdownTitle;

  /// Surface type label for footpath or walking trail.
  ///
  /// In en, this message translates to:
  /// **'Trail'**
  String get surfaceTrail;

  /// Surface type label for unpaved forest or gravel road.
  ///
  /// In en, this message translates to:
  /// **'Forest road'**
  String get surfaceForestRoad;

  /// Surface type label for paved asphalt road.
  ///
  /// In en, this message translates to:
  /// **'Asphalt'**
  String get surfaceAsphalt;

  /// Surface type label for alpine rock, scree, or boulder terrain.
  ///
  /// In en, this message translates to:
  /// **'Rock / scree'**
  String get surfaceRock;

  /// Button to reset all applied filters in explore trail catalog.
  ///
  /// In en, this message translates to:
  /// **'Clear all'**
  String get exploreClearAllFilters;

  /// Button label indicating how many trails match active filters.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Show 1 trail} other{Show {count} trails}}'**
  String exploreShowResultsCount(int count);

  /// Toggle label for offline voice coach navigation cues.
  ///
  /// In en, this message translates to:
  /// **'Offline voice coach'**
  String get voiceCoachToggleLabel;

  /// Button to test text-to-speech audio output.
  ///
  /// In en, this message translates to:
  /// **'Test voice'**
  String get voiceCoachTestButton;

  /// Toggle label to include trail waymark symbols in voice cues.
  ///
  /// In en, this message translates to:
  /// **'Announce trail markings'**
  String get voiceCoachMarkingsToggle;

  /// Badge indicating user completed the trail verified by GPS track recording.
  ///
  /// In en, this message translates to:
  /// **'GPS-verified completion'**
  String get verifiedCompletionBadge;

  /// Badge indicating review author completed the trail with GPS coverage percentage.
  ///
  /// In en, this message translates to:
  /// **'Verified hiker ({pct}%)'**
  String verifiedReviewBadge(num pct);

  /// Banner indicating recorded free hike matched a known catalog trail.
  ///
  /// In en, this message translates to:
  /// **'Auto-matched trail: {trailName} ({pct}%)'**
  String matchedTrailBanner(String trailName, num pct);

  /// Title of the tip recommending Airplane Mode in no-cellular areas.
  ///
  /// In en, this message translates to:
  /// **'Mountain tip: save ~40% battery'**
  String get airplaneTipBannerTitle;

  /// Body of the tip recommending Airplane Mode in no-cellular areas.
  ///
  /// In en, this message translates to:
  /// **'With no signal, Airplane Mode stops battery drain. GPS and offline maps keep working.'**
  String get airplaneTipBannerBody;

  /// Quick action button to extend estimated time of arrival by 30 minutes on live share.
  ///
  /// In en, this message translates to:
  /// **'+30 min ETA'**
  String get liveCheckInExtend30m;

  /// Toast confirming watchers were notified of extended ETA.
  ///
  /// In en, this message translates to:
  /// **'Notified watchers of a ~30 min extension.'**
  String get liveCheckInExtendedToast;

  /// Button to download complete offline massif pack with estimated megabytes.
  ///
  /// In en, this message translates to:
  /// **'Download massif ({sizeMb} MB)'**
  String massifPackDownloadButton(num sizeMb);

  /// Badge indicating entire mountain massif is downloaded offline.
  ///
  /// In en, this message translates to:
  /// **'Massif ready offline'**
  String get massifPackReadyBadge;

  /// Toggle to automatically download saved/favorite trails when connected to Wi-Fi.
  ///
  /// In en, this message translates to:
  /// **'Auto-download Saved on Wi-Fi'**
  String get wifiAutoDownloadSavedToggle;

  /// Toast confirming compass declination calibration angle was saved.
  ///
  /// In en, this message translates to:
  /// **'Compass calibration saved ({deg}°)'**
  String peakFinderCalibrationSaved(String deg);

  /// Button to export captured peak finder panorama image with peak labels overlay.
  ///
  /// In en, this message translates to:
  /// **'Save labeled panorama'**
  String get peakFinderExportPanorama;

  /// Quick chip or button label to open the Trip Assistant query screen.
  ///
  /// In en, this message translates to:
  /// **'Trip Assistant'**
  String get tripAssistantEntryTitle;

  /// Screen title for the mountain trip assistant recommendation tool.
  ///
  /// In en, this message translates to:
  /// **'Trip Assistant'**
  String get tripAssistantTitle;

  /// Action button to execute trip assistant query and find matching trails.
  ///
  /// In en, this message translates to:
  /// **'Find my trail'**
  String get tripAssistantRunButton;

  /// Safety indicator badge showing whether hike finishes before sunset.
  ///
  /// In en, this message translates to:
  /// **'Daylight margin: {status}'**
  String tripAssistantSafetyBadge(String status);

  /// Warning banner on steep trail segments with slope percentage and length in km.
  ///
  /// In en, this message translates to:
  /// **'Steep grade ({pct}%) over {segmentKm} km'**
  String routeIntelligenceGradeWarning(num pct, Object segmentKm);

  /// Advisory note for exposed ridge trail segments above tree line.
  ///
  /// In en, this message translates to:
  /// **'Exposed alpine ridge'**
  String get routeIntelligenceExposureNote;

  /// Action button to start 15-second 3D route flyover animation.
  ///
  /// In en, this message translates to:
  /// **'3D Flyover (15s)'**
  String get flyoverStartButton;

  /// Action button to stop active route flyover animation.
  ///
  /// In en, this message translates to:
  /// **'Stop flyover'**
  String get flyoverStopButton;

  /// Screen and card title for personal hiking route heatmap.
  ///
  /// In en, this message translates to:
  /// **'My Hike Heatmap'**
  String get activityHeatmapTitle;

  /// Card title for Carpathian mountain ranges passport tracking completed massifs.
  ///
  /// In en, this message translates to:
  /// **'Carpathian Passport ({done}/32)'**
  String carpathianPassportTitle(num done);

  /// Button to export and share personalized hike summary recap card.
  ///
  /// In en, this message translates to:
  /// **'Share recap card'**
  String get hikeRecapShareButton;

  /// Metric label for estimated calorie burn calculated from Pandolf equation.
  ///
  /// In en, this message translates to:
  /// **'Estimated burn'**
  String get caloriesEstimatedLabel;

  /// Button to export route as clean GPX formatted for Garmin, COROS, or Suunto watches.
  ///
  /// In en, this message translates to:
  /// **'Export GPX to watch'**
  String get exportWatchGpxButton;

  /// Title for Health Connect and Apple Health platform synchronization section.
  ///
  /// In en, this message translates to:
  /// **'Health Connect / Apple Health'**
  String get healthSyncConnectTitle;

  /// Route planner bottom sheet tab title listing waypoints.
  ///
  /// In en, this message translates to:
  /// **'Waypoints'**
  String get plannerTabAnchors;

  /// Route planner bottom sheet tab title showing elevation profile.
  ///
  /// In en, this message translates to:
  /// **'Elevation'**
  String get plannerTabElevation;

  /// Route planner bottom sheet tab title for travel profile and fitness pace.
  ///
  /// In en, this message translates to:
  /// **'Profile & pace'**
  String get plannerTabSettings;

  /// Section label in route planner settings for selecting fitness pace level.
  ///
  /// In en, this message translates to:
  /// **'Your pace'**
  String get plannerFitnessLabel;

  /// Fitness pace level 1 (1.28x duration multiplier).
  ///
  /// In en, this message translates to:
  /// **'Relaxed'**
  String get plannerFitnessRelaxed;

  /// Fitness pace level 2 (1.11x duration multiplier).
  ///
  /// In en, this message translates to:
  /// **'Steady'**
  String get plannerFitnessSteady;

  /// Fitness pace level 3 (1.00x baseline duration).
  ///
  /// In en, this message translates to:
  /// **'Moderate'**
  String get plannerFitnessModerate;

  /// Fitness pace level 4 (0.88x duration multiplier).
  ///
  /// In en, this message translates to:
  /// **'Fast'**
  String get plannerFitnessFast;

  /// Fitness pace level 5 (0.78x duration multiplier).
  ///
  /// In en, this message translates to:
  /// **'Very fast'**
  String get plannerFitnessVeryFast;

  /// Label for selecting maximum SAC hiking difficulty scale (T1-T6).
  ///
  /// In en, this message translates to:
  /// **'Max alpine grade (SAC)'**
  String get plannerMaxSacLabel;

  /// Toggle label in route planner settings to prefer gentler gradients.
  ///
  /// In en, this message translates to:
  /// **'Avoid steep slopes'**
  String get plannerAvoidSteepLabel;

  /// Heading above the trail/route waytype distribution breakdown bar.
  ///
  /// In en, this message translates to:
  /// **'Way types'**
  String get plannerWaytypeBreakdownTitle;

  /// Compact dual difficulty badge showing physical effort level and technical SAC/MTB grade.
  ///
  /// In en, this message translates to:
  /// **'Fitness {fitness} · Tech {tech}'**
  String plannerDifficultyDualBadge(String fitness, String tech);

  /// Title of bottom sheet shown when a planned segment cannot follow mapped trails.
  ///
  /// In en, this message translates to:
  /// **'Point isn\'t on a mapped trail'**
  String get plannerOffGridTitle;

  /// Prompt text inside the off-grid segment resolution sheet.
  ///
  /// In en, this message translates to:
  /// **'How would you like to connect this segment?'**
  String get plannerOffGridBody;

  /// Option to snap waypoint onto nearest mapped path.
  ///
  /// In en, this message translates to:
  /// **'Route to nearest trail'**
  String get plannerOffGridRouteNearest;

  /// Option to accept an explicit off-grid direct segment.
  ///
  /// In en, this message translates to:
  /// **'Continue off-grid'**
  String get plannerOffGridContinueDirect;

  /// Option to reposition the blocked waypoint manually on the map.
  ///
  /// In en, this message translates to:
  /// **'Move waypoint'**
  String get plannerOffGridMoveAnchor;

  /// Action button to retry routing a blocked planner segment.
  ///
  /// In en, this message translates to:
  /// **'Retry segment'**
  String get plannerOffGridRetry;

  /// Status toast while retrying a blocked route planner segment.
  ///
  /// In en, this message translates to:
  /// **'Retrying route…'**
  String get plannerOffGridRetryingToast;

  /// Banner title shown during navigation when moving backwards along the planned route.
  ///
  /// In en, this message translates to:
  /// **'Heading in the wrong direction'**
  String get navWrongDirectionTitle;

  /// Banner explanation showing cumulative backward progress and offering route reversal.
  ///
  /// In en, this message translates to:
  /// **'You\'ve moved {meters} m back along the route. Reverse navigation?'**
  String navWrongDirectionBody(int meters);

  /// Primary action on wrong-direction banner to flip navigation direction.
  ///
  /// In en, this message translates to:
  /// **'Reverse'**
  String get navWrongDirectionReverseAction;

  /// Dismiss action on wrong-direction banner keeping current direction.
  ///
  /// In en, this message translates to:
  /// **'Keep original'**
  String get navWrongDirectionKeepAction;

  /// Confirmation snackbar after reversing the active navigation track.
  ///
  /// In en, this message translates to:
  /// **'Navigation direction reversed.'**
  String get navWrongDirectionReversedToast;

  /// Quick action chip in route planner to close the route back to the start waypoint.
  ///
  /// In en, this message translates to:
  /// **'Close loop'**
  String get plannerCloseLoopAction;

  /// Quick action chip in route planner to mirror waypoints back to the start.
  ///
  /// In en, this message translates to:
  /// **'Out & back'**
  String get plannerOutAndBackAction;

  /// Title on collapsible route intelligence alert banner.
  ///
  /// In en, this message translates to:
  /// **'Route alerts ({count})'**
  String plannerAlertBannerTitle(int count);

  /// Alert inside route planner warning of a long stretch without mapped drinking water.
  ///
  /// In en, this message translates to:
  /// **'No known water source for {km} km'**
  String plannerAlertNoWater(String km);

  /// Filter chip label to show all mountain POI categories in planner.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get plannerPoiFilterAll;

  /// POI filter chip and category label for mountain huts and alpine shelters.
  ///
  /// In en, this message translates to:
  /// **'Huts & shelters'**
  String get plannerPoiHutRefuge;

  /// POI filter chip and category label for springs and drinking water.
  ///
  /// In en, this message translates to:
  /// **'Water'**
  String get plannerPoiWater;

  /// POI filter chip and category label for train stations and bus stops.
  ///
  /// In en, this message translates to:
  /// **'Train & bus'**
  String get plannerPoiTrainBus;

  /// POI filter chip and category label for trailhead parking.
  ///
  /// In en, this message translates to:
  /// **'Parking'**
  String get plannerPoiParking;

  /// POI filter chip and category label for Salvamont rescue bases.
  ///
  /// In en, this message translates to:
  /// **'Mountain rescue'**
  String get plannerPoiSalvamont;

  /// Button label inside POI mini-card to insert the POI into the planned route at minimal detour.
  ///
  /// In en, this message translates to:
  /// **'Include on route'**
  String get plannerPoiIncludeOnRoute;

  /// Confirmation toast after inserting a mountain POI into the route.
  ///
  /// In en, this message translates to:
  /// **'Added \"{name}\" to route.'**
  String plannerPoiAddedToast(String name);

  /// Action chip in route planner to split a long route into multi-day stages.
  ///
  /// In en, this message translates to:
  /// **'Multi-day split'**
  String get multiDayOpenPlannerButton;

  /// AppBar title on multi-day route stage planner screen.
  ///
  /// In en, this message translates to:
  /// **'Multi-day itinerary'**
  String get multiDayTitle;

  /// Label showing selected number of days for multi-day split.
  ///
  /// In en, this message translates to:
  /// **'Number of days: {days}'**
  String multiDayDaysLabel(int days);

  /// Label showing target daily hiking duration in hours.
  ///
  /// In en, this message translates to:
  /// **'Hours per day: {hours} h'**
  String multiDayHoursPerDayLabel(String hours);

  /// Toggle label to prefer ending daily stages near open huts or shelters.
  ///
  /// In en, this message translates to:
  /// **'Snap stages to huts & shelters'**
  String get multiDaySnapToHutsLabel;

  /// Tab title for day N in a multi-day itinerary.
  ///
  /// In en, this message translates to:
  /// **'Day {day}'**
  String multiDayDayTab(int day);

  /// Tab title showing overview of all stages in multi-day itinerary.
  ///
  /// In en, this message translates to:
  /// **'Summary'**
  String get multiDaySummaryTab;

  /// Warning badge when a single daily stage exceeds climb threshold.
  ///
  /// In en, this message translates to:
  /// **'Heavy climb day: over {gainM} m gain'**
  String multiDayClimbWarning(int gainM);

  /// Warning badge when estimated stage finish exceeds local ridge sunset.
  ///
  /// In en, this message translates to:
  /// **'Risk of darkness after ridge sunset ({time})'**
  String multiDaySunsetWarning(String time);

  /// Primary action button to export multi-day stage GPX tracks.
  ///
  /// In en, this message translates to:
  /// **'Export stages (GPX)'**
  String get multiDayExportBundleButton;

  /// Header for time-shifted weather checkpoints along a trail or planned route.
  ///
  /// In en, this message translates to:
  /// **'Weather along route'**
  String get routeWeatherTitle;

  /// Calm banner displayed when live forecast is unavailable offline.
  ///
  /// In en, this message translates to:
  /// **'Offline: showing elevation and sunset safety times.'**
  String get routeWeatherOfflineFallback;

  /// Checkpoint label for trailhead start time weather card.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get routeWeatherCheckpointStart;

  /// Checkpoint label for midpoint (~35%) time-shifted weather card.
  ///
  /// In en, this message translates to:
  /// **'Mid'**
  String get routeWeatherCheckpointMid;

  /// Checkpoint label for highest elevation point time-shifted weather card.
  ///
  /// In en, this message translates to:
  /// **'High point'**
  String get routeWeatherCheckpointPeak;

  /// Checkpoint label for route finish time-shifted weather card.
  ///
  /// In en, this message translates to:
  /// **'Finish'**
  String get routeWeatherCheckpointFinish;

  /// Section title for community trail highlights along a route.
  ///
  /// In en, this message translates to:
  /// **'Trail highlights'**
  String get trailHighlightsTitle;

  /// Empty state copy when a trail has no community highlights yet.
  ///
  /// In en, this message translates to:
  /// **'No highlights yet. Share a useful spot after your hike.'**
  String get trailHighlightsEmpty;

  /// Button label to add a short field tip to a trail highlight.
  ///
  /// In en, this message translates to:
  /// **'Add tip'**
  String get trailHighlightsAddTipButton;

  /// Placeholder text inside the trail highlight tip input field.
  ///
  /// In en, this message translates to:
  /// **'Tips on terrain, water, exposed sections…'**
  String get trailHighlightTipHint;

  /// Validation error shown when a submitted highlight tip has fewer than 4 words.
  ///
  /// In en, this message translates to:
  /// **'Please write at least 4 words so your tip is helpful.'**
  String get trailHighlightTipTooShort;

  /// Upvote count button label on a trail highlight or Trail View photo.
  ///
  /// In en, this message translates to:
  /// **'Helpful ({count})'**
  String trailHighlightHelpfulCount(int count);

  /// Badge label indicating a highlight or photo was GPS-verified on the trail.
  ///
  /// In en, this message translates to:
  /// **'GPS-verified on trail'**
  String get trailHighlightGpsVerifiedLabel;

  /// Warning badge on highlights near restricted access or private land.
  ///
  /// In en, this message translates to:
  /// **'Note: restricted access or private land.'**
  String get trailHighlightPrivateLandWarning;

  /// Title for the Trail View seasonal photo gallery sheet.
  ///
  /// In en, this message translates to:
  /// **'Trail View photos'**
  String get trailViewTitle;

  /// Season filter chip showing Trail View photos from all seasons.
  ///
  /// In en, this message translates to:
  /// **'All seasons'**
  String get trailViewFilterSeasonAll;

  /// Season filter chip for spring Trail View photos.
  ///
  /// In en, this message translates to:
  /// **'Spring'**
  String get trailViewFilterSpring;

  /// Season filter chip for summer Trail View photos.
  ///
  /// In en, this message translates to:
  /// **'Summer'**
  String get trailViewFilterSummer;

  /// Season filter chip for autumn Trail View photos.
  ///
  /// In en, this message translates to:
  /// **'Autumn'**
  String get trailViewFilterAutumn;

  /// Season filter chip for winter Trail View photos.
  ///
  /// In en, this message translates to:
  /// **'Winter'**
  String get trailViewFilterWinter;

  /// Dialog title for reporting a Trail View photo.
  ///
  /// In en, this message translates to:
  /// **'Report photo'**
  String get trailViewReportTitle;

  /// Report reason option when a Trail View photo shows outdated conditions.
  ///
  /// In en, this message translates to:
  /// **'Outdated conditions'**
  String get trailViewReportOutdated;

  /// Report reason option when a Trail View photo is pinned in the wrong spot.
  ///
  /// In en, this message translates to:
  /// **'Wrong position on map'**
  String get trailViewReportWrongPosition;

  /// Report reason option when a Trail View photo depicts restricted or private access.
  ///
  /// In en, this message translates to:
  /// **'Access not permitted'**
  String get trailViewReportAccessBlocked;

  /// Card and sheet title prompting the user to contribute highlights from tour photos.
  ///
  /// In en, this message translates to:
  /// **'Suggest highlights from your photos'**
  String get postTourHighlightsTitle;

  /// Subtitle showing how many GPS-matched photos were found along the recorded tour.
  ///
  /// In en, this message translates to:
  /// **'Found {count} photos taken right along the trail.'**
  String postTourHighlightsSubtitle(int count);

  /// Submit button label in the post-tour highlight contribution wizard.
  ///
  /// In en, this message translates to:
  /// **'Publish selected highlights'**
  String get postTourHighlightsPublishButton;

  /// Quick action button during active navigation to pin a trail highlight at current GPS position.
  ///
  /// In en, this message translates to:
  /// **'Pin highlight'**
  String get postTourPinHighlightButton;

  /// Card heading for the 12-month trail seasonality chart.
  ///
  /// In en, this message translates to:
  /// **'Best time to go'**
  String get seasonalityTitle;

  /// Subtitle listing recommended peak hiking months for a trail.
  ///
  /// In en, this message translates to:
  /// **'Peak months: {months}'**
  String seasonalityBestMonthsLabel(String months);

  /// Safety advisory banner shown on alpine trails reaching 1,800 m or higher.
  ///
  /// In en, this message translates to:
  /// **'Above 1,800 m: winter requires crampons, ice axe, and avalanche check.'**
  String get seasonalityWinterAdvisory;

  /// Setting title for screen wake and timeout behavior during active navigation.
  ///
  /// In en, this message translates to:
  /// **'Navigation screen timeout'**
  String get navScreenTimeoutTitle;

  /// Screen timeout option keeping the screen continuously awake during navigation.
  ///
  /// In en, this message translates to:
  /// **'Keep screen on'**
  String get navScreenTimeoutKeepOn;

  /// Screen timeout option following the device system screen timeout setting.
  ///
  /// In en, this message translates to:
  /// **'System default'**
  String get navScreenTimeoutSystem;

  /// Screen timeout option waking the display automatically before turns and alerts.
  ///
  /// In en, this message translates to:
  /// **'Wake for approaching turns'**
  String get navScreenTimeoutWakeForTurns;

  /// Compact chip label on navigation status strip for wake-for-turns mode.
  ///
  /// In en, this message translates to:
  /// **'Turn wake'**
  String get navScreenTimeoutWakeShort;

  /// Header and settings title for upcoming route climbs.
  ///
  /// In en, this message translates to:
  /// **'Upcoming climbs'**
  String get navClimbsTitle;

  /// Setting label controlling automatic climbs panel opening.
  ///
  /// In en, this message translates to:
  /// **'Auto-open on climbs'**
  String get navClimbsAutoSwitchLabel;

  /// Option disabling automatic climbs panel opening.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get navClimbsAutoSwitchOff;

  /// Option to auto-open climbs panel only on climbs.
  ///
  /// In en, this message translates to:
  /// **'Climbs only'**
  String get navClimbsAutoSwitchClimbs;

  /// Option to auto-open climbs panel on both climbs and descents.
  ///
  /// In en, this message translates to:
  /// **'Climbs & descents'**
  String get navClimbsAutoSwitchBoth;

  /// Header indicating the active climb index out of total detected climbs.
  ///
  /// In en, this message translates to:
  /// **'Climb {current} of {total}'**
  String navClimbsPositionLabel(int current, int total);

  /// Label showing remaining elevation gain in meters on the current climb.
  ///
  /// In en, this message translates to:
  /// **'Ascent left: +{meters} m'**
  String navClimbsRemainingAscent(int meters);

  /// Subheading for the next trail waypoints ahead along the route.
  ///
  /// In en, this message translates to:
  /// **'Upcoming waypoints'**
  String get navClimbsUpcomingWaypoints;

  /// Reminder title when the hiker has returned near the trailhead and stopped.
  ///
  /// In en, this message translates to:
  /// **'Back at your starting point'**
  String get returnToStartReminderTitle;

  /// Reminder body asking whether to finish recording after stopping near the start.
  ///
  /// In en, this message translates to:
  /// **'You\'ve stopped near the start. Finish recording this activity?'**
  String get returnToStartReminderBody;

  /// Action button on return-to-start reminder to finish the active recording.
  ///
  /// In en, this message translates to:
  /// **'Finish activity'**
  String get returnToStartStopNowAction;

  /// Dismiss action on return-to-start reminder to keep recording.
  ///
  /// In en, this message translates to:
  /// **'Keep recording'**
  String get returnToStartKeepGoingAction;

  /// Title for the collapsible card configuring which layers are included in offline downloads.
  ///
  /// In en, this message translates to:
  /// **'Offline download layers'**
  String get offlineProfileTitle;

  /// Toggle label to include elevation DEM and terrain slope data in offline packs.
  ///
  /// In en, this message translates to:
  /// **'Terrain DEM & slope (~18 MB/region)'**
  String get offlineProfileIncludeDem;

  /// Toggle label to include Trail View and highlight photos in offline packs.
  ///
  /// In en, this message translates to:
  /// **'Trail View & highlight photos'**
  String get offlineProfileIncludePhotos;

  /// Toggle label to include community highlight tips and text in offline packs.
  ///
  /// In en, this message translates to:
  /// **'Trail highlight tips & text'**
  String get offlineProfileIncludeHighlights;

  /// Batch action button to download updates for outdated offline map regions.
  ///
  /// In en, this message translates to:
  /// **'Update {count} regions ({sizeMb} MB)'**
  String offlineDeltaUpdateAllButton(int count, String sizeMb);

  /// Status badge shown when all downloaded offline regions and packs are up to date.
  ///
  /// In en, this message translates to:
  /// **'Offline maps up to date'**
  String get offlineDeltaUpToDateBadge;

  /// Button label in map drop-pin panel to discover trails starting near the pinned point.
  ///
  /// In en, this message translates to:
  /// **'Trails starting nearby'**
  String get mapDropPinTrailsNearbyAction;

  /// Bottom sheet title listing trails within a radius around the dropped pin.
  ///
  /// In en, this message translates to:
  /// **'Trails within {km} km'**
  String mapDropPinNearbySheetTitle(String km);

  /// Badge indicating a trailhead has train station access within 3 km.
  ///
  /// In en, this message translates to:
  /// **'Train access nearby'**
  String get mapDropPinTrainBadge;

  /// Empty state copy when no trails are found within the initial 5 km drop-pin radius.
  ///
  /// In en, this message translates to:
  /// **'No trails found nearby. Expand to 15 km or plan a new route.'**
  String get mapDropPinEmpty;

  /// Field label for the highlight title input in the post-tour highlight wizard.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get postTourHighlightTitleLabel;

  /// Section label for picking summer hiking or winter snow activity mode before recording.
  ///
  /// In en, this message translates to:
  /// **'Activity mode'**
  String get winterSportModeLabel;

  /// Standard mountain hiking activity mode.
  ///
  /// In en, this message translates to:
  /// **'Hiking'**
  String get winterSportHiking;

  /// Backcountry ski touring activity mode (skinning uphill + skiing downhill).
  ///
  /// In en, this message translates to:
  /// **'Ski touring'**
  String get winterSportSkiTouring;

  /// Resort / lift-served alpine skiing activity mode.
  ///
  /// In en, this message translates to:
  /// **'Alpine skiing'**
  String get winterSportAlpineSki;

  /// Snowboarding activity mode.
  ///
  /// In en, this message translates to:
  /// **'Snowboarding'**
  String get winterSportSnowboard;

  /// Winter snowshoeing activity mode.
  ///
  /// In en, this message translates to:
  /// **'Snowshoeing'**
  String get winterSportSnowshoe;

  /// Live winter HUD counter for detected ski or snowboard descents.
  ///
  /// In en, this message translates to:
  /// **'{count} runs'**
  String winterStatsRunsCount(int count);

  /// Live winter HUD label for cumulative vertical descent across runs.
  ///
  /// In en, this message translates to:
  /// **'-{meters} m vertical'**
  String winterStatsDescentM(int meters);

  /// Live winter HUD label for top descent speed in km/h.
  ///
  /// In en, this message translates to:
  /// **'Top speed {kmh} km/h'**
  String winterStatsTopSpeed(String kmh);

  /// Helpful tip shown during winter recording when a chairlift or gondola ascent is detected.
  ///
  /// In en, this message translates to:
  /// **'No need to pause on lifts — detected automatically.'**
  String get winterLiftAutoDetectTip;

  /// Modal sheet title for non-destructive post-tour activity segment editing.
  ///
  /// In en, this message translates to:
  /// **'Timeline editor'**
  String get timelineEditorTitle;

  /// Action button to split a selected timeline segment at a chosen track point.
  ///
  /// In en, this message translates to:
  /// **'Split segment'**
  String get timelineEditorSplitAction;

  /// Action button to exclude an unwanted segment such as vehicle driving from metrics and export.
  ///
  /// In en, this message translates to:
  /// **'Remove segment'**
  String get timelineEditorRemoveSegment;

  /// Action button to change a segment classification (hike, run, lift, pause, drive).
  ///
  /// In en, this message translates to:
  /// **'Reclassify'**
  String get timelineEditorReclassifyAction;

  /// Post-tour banner alerting the user to an auto-detected vehicle segment inside the recorded track.
  ///
  /// In en, this message translates to:
  /// **'Detected {minutes} min in a vehicle — remove from stats.'**
  String timelineEditorVehicleBanner(int minutes);

  /// Segment kind badge for uphill walking or ski skinning.
  ///
  /// In en, this message translates to:
  /// **'Hike / skinning'**
  String get timelineEditorSegHike;

  /// Segment kind badge for an active ski or snowboard descent.
  ///
  /// In en, this message translates to:
  /// **'Ski run'**
  String get timelineEditorSegSkiRun;

  /// Segment kind badge for a cableway, chairlift, or gondola ride.
  ///
  /// In en, this message translates to:
  /// **'Chairlift / gondola'**
  String get timelineEditorSegLift;

  /// Segment kind badge for a stationary rest stop.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get timelineEditorSegPause;

  /// Segment kind badge for accidental car or bus travel left in a recording.
  ///
  /// In en, this message translates to:
  /// **'Vehicle drive'**
  String get timelineEditorSegVehicle;

  /// Banner and notification title when sustained driving speed is detected during active recording.
  ///
  /// In en, this message translates to:
  /// **'Still recording in a vehicle?'**
  String get driveAwayReminderTitle;

  /// Body message prompting the user to stop recording after leaving the trailhead by vehicle.
  ///
  /// In en, this message translates to:
  /// **'Looks like you\'re driving. Stop recording to keep your stats clean.'**
  String get driveAwayReminderBody;

  /// Header for the snow and trail surface verdict card.
  ///
  /// In en, this message translates to:
  /// **'How it rides'**
  String get rideVerdictTitle;

  /// Action button to submit a user snow surface vote.
  ///
  /// In en, this message translates to:
  /// **'Report snow surface'**
  String get rideVerdictVoteAction;

  /// Subtitle showing how many recent snow surface reports contributed to the verdict.
  ///
  /// In en, this message translates to:
  /// **'{count} recent reports'**
  String rideVerdictVotesCount(int count);

  /// Fallback notice when community votes are sparse and the verdict uses weather estimation.
  ///
  /// In en, this message translates to:
  /// **'Not enough votes yet — showing weather estimate.'**
  String get rideVerdictNotEnoughData;

  /// Snow surface firmness label for fresh soft powder snow.
  ///
  /// In en, this message translates to:
  /// **'Powder'**
  String get rideVerdictFirmnessPowder;

  /// Snow surface firmness label for packed snow.
  ///
  /// In en, this message translates to:
  /// **'Packed'**
  String get rideVerdictFirmnessPacked;

  /// Snow surface firmness label for transformed granular snow.
  ///
  /// In en, this message translates to:
  /// **'Granular'**
  String get rideVerdictFirmnessGranular;

  /// Snow surface firmness label for hard icy crust.
  ///
  /// In en, this message translates to:
  /// **'Icy'**
  String get rideVerdictFirmnessIcy;

  /// Snow surface firmness label for wet heavy snow.
  ///
  /// In en, this message translates to:
  /// **'Wet / heavy'**
  String get rideVerdictFirmnessWet;

  /// Safety advisory shown when icy crust or freeze conditions call for crampons or microspikes.
  ///
  /// In en, this message translates to:
  /// **'Recommended: crampons or microspikes on steep slopes.'**
  String get rideVerdictCramponsAdvisory;

  /// Warning shown when freezing overnight temperatures create an icy morning crust.
  ///
  /// In en, this message translates to:
  /// **'Overnight freeze: expect icy crust early morning.'**
  String get rideVerdictOvernightFreezeAlert;

  /// Warning shown when ridge wind gusts exceed 55 km/h.
  ///
  /// In en, this message translates to:
  /// **'Strong ridge winds — lift wind-hold risk.'**
  String get rideVerdictWindHoldRisk;

  /// Header for the 4-block day period mountain weather breakdown.
  ///
  /// In en, this message translates to:
  /// **'Conditions by day period'**
  String get dayPeriodTitle;

  /// Day period label covering overnight hours 16:00 to 06:00.
  ///
  /// In en, this message translates to:
  /// **'Overnight (4p–6a)'**
  String get dayPeriodOvernight;

  /// Day period label covering morning hours 06:00 to 10:00.
  ///
  /// In en, this message translates to:
  /// **'Morning (6–10a)'**
  String get dayPeriodMorning;

  /// Day period label covering midday hours 10:00 to 13:00.
  ///
  /// In en, this message translates to:
  /// **'Midday (10a–1p)'**
  String get dayPeriodMidday;

  /// Day period label covering afternoon hours 13:00 to 16:00.
  ///
  /// In en, this message translates to:
  /// **'Afternoon (1–4p)'**
  String get dayPeriodAfternoon;

  /// Precipitation line inside day-period breakdown when temperature is at or below freezing.
  ///
  /// In en, this message translates to:
  /// **'{prob}% · {precip} snow'**
  String dayPeriodSnowPrecip(int prob, String precip);

  /// Header for the offline DEM steep slope exposure summary banner.
  ///
  /// In en, this message translates to:
  /// **'Slopes over 30°'**
  String get avalancheExposureTitle;

  /// Summary of route distance over slopes 30 degrees or steeper and maximum slope angle.
  ///
  /// In en, this message translates to:
  /// **'{meters} m over slopes >= 30° (max {deg}°)'**
  String avalancheExposureSteepSummary(int meters, int deg);

  /// Dominant compass aspect label for high-exposure slope segments.
  ///
  /// In en, this message translates to:
  /// **'Dominant aspect: {aspect}'**
  String avalancheExposureAspectLabel(String aspect);

  /// Reassuring summary when the route stays below 30 degrees slope angle.
  ///
  /// In en, this message translates to:
  /// **'No sectors >= 30° along route (max {deg}°)'**
  String avalancheExposureSafeLowAngle(int deg);

  /// Hint shown when offline DEM tiles are not available for slope exposure calculation.
  ///
  /// In en, this message translates to:
  /// **'Download DEM terrain for slope exposure analysis here.'**
  String get avalancheExposureOfflineHint;

  /// Header for the interactive 3D track replay sheet.
  ///
  /// In en, this message translates to:
  /// **'3D track replay'**
  String get replayTitle;

  /// Button label to start 3D track replay.
  ///
  /// In en, this message translates to:
  /// **'Play replay'**
  String get replayPlayAction;

  /// Button label to pause 3D track replay.
  ///
  /// In en, this message translates to:
  /// **'Pause replay'**
  String get replayPauseAction;

  /// Toggle label to skip pauses and ski lifts during track replay.
  ///
  /// In en, this message translates to:
  /// **'Skip pauses & lifts'**
  String get replaySkipLiftsAndPauses;

  /// Replay playback speed multiplier chip label.
  ///
  /// In en, this message translates to:
  /// **'{rate}× speed'**
  String replaySpeedMultiplier(String rate);

  /// Color mode option to color the replay heatmap by movement speed.
  ///
  /// In en, this message translates to:
  /// **'By speed'**
  String get replayColorBySpeed;

  /// Color mode option to color the replay heatmap by terrain slope angle.
  ///
  /// In en, this message translates to:
  /// **'By slope'**
  String get replayColorBySlope;

  /// Label showing peak speed reached during replay.
  ///
  /// In en, this message translates to:
  /// **'Peak: {kmh} km/h'**
  String replayTopSpeedLabel(String kmh);

  /// Screen title for side-by-side activity comparison.
  ///
  /// In en, this message translates to:
  /// **'Compare activities'**
  String get compareTitle;

  /// Selector prompt for the first activity in comparison.
  ///
  /// In en, this message translates to:
  /// **'Pick activity A'**
  String get comparePickActivityA;

  /// Selector prompt for the second activity in comparison.
  ///
  /// In en, this message translates to:
  /// **'Pick activity B'**
  String get comparePickActivityB;

  /// Distance metric row label in activity comparison.
  ///
  /// In en, this message translates to:
  /// **'Distance'**
  String get compareDistanceMetric;

  /// Elevation gain metric row label in activity comparison.
  ///
  /// In en, this message translates to:
  /// **'Elevation gain'**
  String get compareVerticalGainMetric;

  /// Vertical descent metric row label in activity comparison.
  ///
  /// In en, this message translates to:
  /// **'Vertical drop'**
  String get compareVerticalLossMetric;

  /// Top speed metric row label in activity comparison.
  ///
  /// In en, this message translates to:
  /// **'Top speed'**
  String get compareTopSpeedMetric;

  /// Active moving time metric row label in activity comparison.
  ///
  /// In en, this message translates to:
  /// **'Active time'**
  String get compareActiveTimeMetric;

  /// Descent runs count metric row label in activity comparison.
  ///
  /// In en, this message translates to:
  /// **'Runs'**
  String get compareRunsMetric;

  /// Comparison delta badge highlighting the leading margin between two activities.
  ///
  /// In en, this message translates to:
  /// **'Lead: {delta}'**
  String compareDeltaFaster(String delta);

  /// Button opening the side-by-side activity comparison screen.
  ///
  /// In en, this message translates to:
  /// **'Compare hikes'**
  String get compareOpenButton;

  /// Winter recap card badge showing total descent runs.
  ///
  /// In en, this message translates to:
  /// **'{runs} runs'**
  String winterRecapRunsBadge(int runs);

  /// Winter recap card badge showing total vertical drop in meters.
  ///
  /// In en, this message translates to:
  /// **'-{meters} m vertical'**
  String winterRecapVerticalDropBadge(int meters);

  /// Winter recap card badge showing top speed in km/h.
  ///
  /// In en, this message translates to:
  /// **'{kmh} km/h'**
  String winterRecapSpeedBadge(String kmh);

  /// Screen title for collaborative planned mountain trips.
  ///
  /// In en, this message translates to:
  /// **'Planned trips'**
  String get plannedTripTitle;

  /// Primary action button to create a new planned trip.
  ///
  /// In en, this message translates to:
  /// **'Create trip'**
  String get plannedTripCreateButton;

  /// Section header for upcoming planned trips.
  ///
  /// In en, this message translates to:
  /// **'Upcoming'**
  String get plannedTripUpcomingSection;

  /// Section header for completed past planned trips.
  ///
  /// In en, this message translates to:
  /// **'Past trips'**
  String get plannedTripPastSection;

  /// Formatted date range label on a planned trip card.
  ///
  /// In en, this message translates to:
  /// **'Dates: {dates}'**
  String plannedTripDatesLabel(String dates);

  /// Action button to share the trip invite link/code.
  ///
  /// In en, this message translates to:
  /// **'Share invite'**
  String get plannedTripInviteShareAction;

  /// One-tap action button to spin up or open the live group for a planned trip.
  ///
  /// In en, this message translates to:
  /// **'Start live group'**
  String get plannedTripActivateLiveGroup;

  /// Confirmation message shown after activating a live group for a planned trip.
  ///
  /// In en, this message translates to:
  /// **'Live group active ({code})'**
  String plannedTripGroupActiveToast(String code);

  /// Badge showing how many companions joined the planned trip.
  ///
  /// In en, this message translates to:
  /// **'{count} companions'**
  String plannedTripCompanionsLabel(int count);

  /// Empty state copy when the user has no planned trips yet.
  ///
  /// In en, this message translates to:
  /// **'No planned trips yet. Invite friends to an upcoming mountain day.'**
  String get plannedTripEmptyState;

  /// Header for the Year-to-Date season comparison journal card.
  ///
  /// In en, this message translates to:
  /// **'Season comparison'**
  String get seasonCompareTitle;

  /// Toggle or subtitle indicating Year-to-Date cutoff date.
  ///
  /// In en, this message translates to:
  /// **'Through {date}'**
  String seasonCompareYtdLabel(String date);

  /// Toggle option comparing full seasonal totals.
  ///
  /// In en, this message translates to:
  /// **'Full season'**
  String get seasonCompareFullSeasonLabel;

  /// Label showing the longest consecutive days active streak.
  ///
  /// In en, this message translates to:
  /// **'Longest streak: {days} days'**
  String seasonCompareStreakDays(int days);

  /// Label showing unique winter activity days count.
  ///
  /// In en, this message translates to:
  /// **'Winter days: {days}'**
  String seasonCompareWinterDays(int days);

  /// Section title for frequent trip companions in season summary.
  ///
  /// In en, this message translates to:
  /// **'Went with'**
  String get seasonCompareRodeWithTitle;

  /// Header for automatic offline map & massif pack update policy card.
  ///
  /// In en, this message translates to:
  /// **'Automatic offline updates'**
  String get offlineAutoUpdateTitle;

  /// Auto-update policy option restricting background syncs to Wi-Fi.
  ///
  /// In en, this message translates to:
  /// **'Wi-Fi only'**
  String get offlineAutoUpdateWifiOnly;

  /// Auto-update policy option allowing background syncs on Wi-Fi or cellular data.
  ///
  /// In en, this message translates to:
  /// **'Wi-Fi + Cellular'**
  String get offlineAutoUpdateWifiAndCellular;

  /// Auto-update policy option disabling automatic syncs.
  ///
  /// In en, this message translates to:
  /// **'Manual only'**
  String get offlineAutoUpdateManual;

  /// Informational footer explaining offline auto-update policy.
  ///
  /// In en, this message translates to:
  /// **'Automatically syncs outdated massif packs and vector regions.'**
  String get offlineAutoUpdateFooter;

  /// Timestamp label for the most recent offline map update check.
  ///
  /// In en, this message translates to:
  /// **'Last checked: {when}'**
  String offlineAutoUpdateLastChecked(String when);

  /// Placeholder value when offline map auto-update has never run.
  ///
  /// In en, this message translates to:
  /// **'Never'**
  String get offlineAutoUpdateNever;

  /// Toast/hint shown when tapping report without a GPS fix during navigation.
  ///
  /// In en, this message translates to:
  /// **'Waiting for position…'**
  String get nav_waiting_for_position;

  /// Banner title for a live wildfire environmental hazard alert.
  ///
  /// In en, this message translates to:
  /// **'Wildfire nearby'**
  String get nav_env_hazard_wildfire;

  /// Banner title for a live forest disturbance environmental hazard alert.
  ///
  /// In en, this message translates to:
  /// **'Forest disturbance nearby'**
  String get nav_env_hazard_forest_disturbance;

  /// Fallback banner title for a live environmental hazard alert.
  ///
  /// In en, this message translates to:
  /// **'Environmental hazard on trail'**
  String get nav_env_hazard_generic;

  /// Disclaimer under steep slope overlays clarifying it is slope angle only.
  ///
  /// In en, this message translates to:
  /// **'Not an avalanche forecast.'**
  String get slope_avalanche_disclaimer;

  /// Link label to open the official ANM nivological bulletin.
  ///
  /// In en, this message translates to:
  /// **'ANM avalanche bulletin'**
  String get anm_nivology_bulletin_link;

  /// Tooltip/label for the overflow menu on a community post or comment.
  ///
  /// In en, this message translates to:
  /// **'More actions'**
  String get moderation_more_actions;

  /// Menu item to report a post or comment.
  ///
  /// In en, this message translates to:
  /// **'Report'**
  String get moderation_report;

  /// Title of the report content sheet/dialog.
  ///
  /// In en, this message translates to:
  /// **'Report content'**
  String get moderation_report_title;

  /// Subtitle explaining why a reason is requested when reporting content.
  ///
  /// In en, this message translates to:
  /// **'Tell us why this shouldn\'t appear here.'**
  String get moderation_report_subtitle;

  /// Report reason for inappropriate or offensive content.
  ///
  /// In en, this message translates to:
  /// **'Inappropriate or offensive content'**
  String get moderation_reason_inappropriate;

  /// Report reason for dangerous trail information.
  ///
  /// In en, this message translates to:
  /// **'Dangerous trail information'**
  String get moderation_reason_dangerous_info;

  /// Report reason for privacy violations.
  ///
  /// In en, this message translates to:
  /// **'Privacy violation (faces, homes, license plates)'**
  String get moderation_reason_privacy;

  /// Report reason for spam or advertising.
  ///
  /// In en, this message translates to:
  /// **'Spam or advertising'**
  String get moderation_reason_spam;

  /// Report reason for harassment or abuse.
  ///
  /// In en, this message translates to:
  /// **'Harassment or abuse'**
  String get moderation_reason_harassment;

  /// Hint text for optional extra details when reporting content.
  ///
  /// In en, this message translates to:
  /// **'Optional details'**
  String get moderation_report_note_hint;

  /// Submit button label in the report content sheet.
  ///
  /// In en, this message translates to:
  /// **'Submit report'**
  String get moderation_report_submit;

  /// Confirmation toast shown after submitting a content report.
  ///
  /// In en, this message translates to:
  /// **'Thank you! We hid this content for you and will review it.'**
  String get moderation_report_sent;

  /// Error toast when the user hits the daily report limit.
  ///
  /// In en, this message translates to:
  /// **'You\'ve reached the daily report limit. Try again tomorrow.'**
  String get moderation_report_rate_limited;

  /// Generic error toast when submitting a content report fails.
  ///
  /// In en, this message translates to:
  /// **'Could not submit the report. Please try again.'**
  String get moderation_report_error;

  /// Menu item to block a named user.
  ///
  /// In en, this message translates to:
  /// **'Block {name}'**
  String moderation_block_user(String name);

  /// Fallback menu item to block a user when no display name is available.
  ///
  /// In en, this message translates to:
  /// **'Block user'**
  String get moderation_block_generic;

  /// Confirmation dialog title before blocking a user.
  ///
  /// In en, this message translates to:
  /// **'Block {name}?'**
  String moderation_block_confirm_title(String name);

  /// Confirmation dialog body explaining what blocking a user hides.
  ///
  /// In en, this message translates to:
  /// **'You will no longer see posts or comments from {name}.'**
  String moderation_block_confirm_body(String name);

  /// Confirm button label in the block user dialog.
  ///
  /// In en, this message translates to:
  /// **'Block'**
  String get moderation_block_confirm_action;

  /// Toast shown after blocking a user.
  ///
  /// In en, this message translates to:
  /// **'Blocked {name}.'**
  String moderation_blocked_toast(String name);

  /// Error toast when blocking a user fails.
  ///
  /// In en, this message translates to:
  /// **'Could not block user. Please try again.'**
  String get moderation_block_error;

  /// Action label to unblock a previously blocked user.
  ///
  /// In en, this message translates to:
  /// **'Unblock'**
  String get moderation_unblock;

  /// Toast shown after unblocking a user.
  ///
  /// In en, this message translates to:
  /// **'Unblocked {name}.'**
  String moderation_unblocked_toast(String name);

  /// Label marking a stale SOS GPS fix with its age in minutes.
  ///
  /// In en, this message translates to:
  /// **'Stale position, {minutes} min ago'**
  String sos_location_stale_minutes(int minutes);

  /// Label marking a stale SOS GPS fix whose capture timestamp is unknown.
  ///
  /// In en, this message translates to:
  /// **'Stale position (unknown time)'**
  String get sos_location_stale_unknown;

  /// Toast shown when an incoming SOS acknowledgement is sent over Bluetooth.
  ///
  /// In en, this message translates to:
  /// **'Confirmation sent via Bluetooth'**
  String get incoming_sos_coming_ble_sent;

  /// Error toast shown when extending the live check-in ETA fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t notify watchers. Check signal and try again.'**
  String get liveCheckInExtendFailed;

  /// Compact offline banner on map home when downloaded map tiles are available.
  ///
  /// In en, this message translates to:
  /// **'Offline · using downloaded maps'**
  String get offlineMapBannerUsingPhone;

  /// Compact offline banner on map home when no offline massif tiles are downloaded yet.
  ///
  /// In en, this message translates to:
  /// **'Offline · position still available'**
  String get offlineMapBannerNoSignal;

  /// Header for the list of locally downloaded trails shown when offline.
  ///
  /// In en, this message translates to:
  /// **'Downloaded trails ({count})'**
  String offlineMapDownloadedTrailsHeader(int count);

  /// Progress banner label while an offline massif pack downloads in the background.
  ///
  /// In en, this message translates to:
  /// **'Downloading {massif} · {percent}%'**
  String massifDownloadBannerDownloading(String massif, int percent);

  /// Hint explaining that massif download persists after leaving the offline regions screen.
  ///
  /// In en, this message translates to:
  /// **'Continues in the background if you leave this screen.'**
  String get massifDownloadBannerBackgroundHint;

  /// Error banner label when a background massif download fails.
  ///
  /// In en, this message translates to:
  /// **'Download failed for {massif}'**
  String massifDownloadBannerFailed(String massif);

  /// Banner shown on global search when offline and searching locally downloaded trails.
  ///
  /// In en, this message translates to:
  /// **'You\'re offline · showing downloaded trails only'**
  String get searchOfflineBanner;

  /// Empty state body when an offline local search finds no matching downloaded trails.
  ///
  /// In en, this message translates to:
  /// **'You\'re offline. No downloaded trails match \"{query}\".'**
  String searchOfflineEmptyBody(String query);

  /// Message shown when a non-trail search category is selected while offline.
  ///
  /// In en, this message translates to:
  /// **'You\'re offline. Searching this category requires an internet connection.'**
  String get searchOfflineCategoryUnavailable;

  /// Pagination button to load more trail reviews.
  ///
  /// In en, this message translates to:
  /// **'Load more'**
  String get reviews_load_more;

  /// Notice when only part of a trail is covered by available offline map regions.
  ///
  /// In en, this message translates to:
  /// **'Part of this trail isn\'t covered by any offered region.'**
  String get trail_download_partial_coverage;

  /// Progress label when starting download of an offline trail region.
  ///
  /// In en, this message translates to:
  /// **'Downloading {name}…'**
  String trail_download_starting(String name);

  /// Notification title for aggregate offline trail downloads.
  ///
  /// In en, this message translates to:
  /// **'Downloading offline content'**
  String get trail_download_aggregate_title;

  /// Notification body showing aggregate offline download progress and item count.
  ///
  /// In en, this message translates to:
  /// **'Downloading… {percent}% · {count} items'**
  String trail_download_aggregate_body(int percent, int count);

  /// Status message when a trail and its offline packs are saved.
  ///
  /// In en, this message translates to:
  /// **'Trail saved for offline use'**
  String get trail_download_saved;

  /// Error message when saving a trail for offline use fails.
  ///
  /// In en, this message translates to:
  /// **'Error saving trail'**
  String get trail_download_error;

  /// Submit button label in the trail review composer sheet.
  ///
  /// In en, this message translates to:
  /// **'Publish review'**
  String get review_publish;

  /// Honest note on the emergency contact screen explaining local and optional account storage without claiming automatic SOS notification.
  ///
  /// In en, this message translates to:
  /// **'Saved on this device (and in your account when signed in) so you can view and show them to rescuers.'**
  String get emergency_local_info;

  /// Bottom tab label for the Map screen.
  ///
  /// In en, this message translates to:
  /// **'Map'**
  String get tab_map;

  /// Row title in the Me screen linking to saved trails and lists.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get me_saved_row;

  /// Row subtitle in the Me screen for the Saved entry.
  ///
  /// In en, this message translates to:
  /// **'Favorite trails and lists'**
  String get me_saved_sub;

  /// Row title in the Me screen for creating or importing routes or groups.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get me_create_row;

  /// Row subtitle in the Me screen for the Create entry.
  ///
  /// In en, this message translates to:
  /// **'Draw route, import GPX or group'**
  String get me_create_sub;

  /// Short label for the Record action on the map screen.
  ///
  /// In en, this message translates to:
  /// **'Record'**
  String get map_action_record;

  /// Segment label for base map styles in the map layers sheet.
  ///
  /// In en, this message translates to:
  /// **'Map'**
  String get layers_tab_map;

  /// Segment label for detail overlays in the map layers sheet.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get layers_tab_details;

  /// Segment label for extra/satellite overlays in the map layers sheet.
  ///
  /// In en, this message translates to:
  /// **'Extra'**
  String get layers_tab_extra;

  /// Pager indicator on the selected trail map card showing current index out of total.
  ///
  /// In en, this message translates to:
  /// **'{current} of {total}'**
  String selected_trail_pager(int current, int total);

  /// Heading of the bottom sheet listing trails visible in the current map area.
  ///
  /// In en, this message translates to:
  /// **'Trails in area'**
  String get map_trails_in_area;

  /// Placeholder text inside the map screen top search pill.
  ///
  /// In en, this message translates to:
  /// **'Search trails, massifs...'**
  String get map_search_hint;

  /// Tooltip for the map layers button.
  ///
  /// In en, this message translates to:
  /// **'Map layers'**
  String get map_tooltip_layers;

  /// Tooltip for the 3D map toggle button.
  ///
  /// In en, this message translates to:
  /// **'3D map'**
  String get map_tooltip_3d;

  /// Tooltip for the recenter-on-my-location map button.
  ///
  /// In en, this message translates to:
  /// **'My location'**
  String get map_tooltip_my_location;

  /// Tooltip for the record hike button on the map.
  ///
  /// In en, this message translates to:
  /// **'Record hike'**
  String get map_tooltip_record;

  /// Tooltip for the profile/avatar button on the map.
  ///
  /// In en, this message translates to:
  /// **'My profile'**
  String get map_tooltip_profile;

  /// Tooltip for the previous trail pager button on the selected trail map card.
  ///
  /// In en, this message translates to:
  /// **'Previous trail'**
  String get selected_trail_prev;

  /// Tooltip for the next trail pager button on the selected trail map card.
  ///
  /// In en, this message translates to:
  /// **'Next trail'**
  String get selected_trail_next;

  /// Section title on trail detail screen for combined weather and daylight/sunset card.
  ///
  /// In en, this message translates to:
  /// **'Weather & light'**
  String get trail_weather_light_title;

  /// Label in trail sticky action bar for offline maps / download action.
  ///
  /// In en, this message translates to:
  /// **'Offline maps'**
  String get trail_sticky_offline_maps;

  /// Trail tag chip indicating trailhead is accessible by train.
  ///
  /// In en, this message translates to:
  /// **'By train'**
  String get trail_tag_train;

  /// Trail tag chip indicating a loop route.
  ///
  /// In en, this message translates to:
  /// **'Loop'**
  String get trail_tag_loop;

  /// Trail tag chip indicating water is available on route.
  ///
  /// In en, this message translates to:
  /// **'Water on route'**
  String get trail_tag_water;

  /// Trail tag chip indicating scenic viewpoints.
  ///
  /// In en, this message translates to:
  /// **'Views'**
  String get trail_tag_views;

  /// Trail tag chip indicating a mountain cabin along or near the trail.
  ///
  /// In en, this message translates to:
  /// **'Cabin'**
  String get trail_tag_cabin;

  /// Trail tag chip indicating dogs are allowed on the trail.
  ///
  /// In en, this message translates to:
  /// **'Dogs OK'**
  String get trail_tag_dogs_ok;

  /// Trail tag chip indicating family-friendly trail.
  ///
  /// In en, this message translates to:
  /// **'Family'**
  String get trail_tag_family;

  /// Heading for the community reviews summary section on the trail detail screen.
  ///
  /// In en, this message translates to:
  /// **'What hikers say'**
  String get reviews_hikers_say_title;

  /// Button or link label on a review card to view the reviewer's recorded hike.
  ///
  /// In en, this message translates to:
  /// **'View {name}\'s hike'**
  String review_view_author_hike(String name);

  /// Badge title indicating the review is backed by a GPS-verified hike.
  ///
  /// In en, this message translates to:
  /// **'GPS-verified hike'**
  String get review_verified_hike_title;

  /// Subtitle showing how much of the trail the reviewer's GPS track covered.
  ///
  /// In en, this message translates to:
  /// **'Trail coverage: {percent}%'**
  String review_verified_hike_coverage(int percent);

  /// Title of the pre-hike safety checklist sheet.
  ///
  /// In en, this message translates to:
  /// **'Before you go'**
  String get before_you_go_title;

  /// Checklist row status when the trail's offline map is downloaded.
  ///
  /// In en, this message translates to:
  /// **'Offline map saved'**
  String get before_you_go_offline_ready;

  /// Checklist row status when the trail's offline map is missing.
  ///
  /// In en, this message translates to:
  /// **'Offline map not downloaded'**
  String get before_you_go_offline_missing;

  /// Action button to download the offline map from the pre-hike checklist.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get before_you_go_download_now;

  /// Checklist row status when phone battery is sufficient.
  ///
  /// In en, this message translates to:
  /// **'Battery {percent}% — ready'**
  String before_you_go_battery_ok(int percent);

  /// Checklist row status when phone battery is low.
  ///
  /// In en, this message translates to:
  /// **'Battery {percent}% — bring a power bank'**
  String before_you_go_battery_low(int percent);

  /// Checklist row status showing the configured emergency contact.
  ///
  /// In en, this message translates to:
  /// **'Emergency contact: {name}'**
  String before_you_go_emergency_set(String name);

  /// Checklist row status when no emergency contact is configured.
  ///
  /// In en, this message translates to:
  /// **'No emergency contact set'**
  String get before_you_go_emergency_missing;

  /// Action button to configure an emergency contact from the pre-hike checklist.
  ///
  /// In en, this message translates to:
  /// **'Set up'**
  String get before_you_go_set_contact;

  /// Checklist row status when estimated finish is comfortably before sunset.
  ///
  /// In en, this message translates to:
  /// **'Estimated finish {finish}, before sunset ({sunset})'**
  String before_you_go_sunset_ok(String finish, String sunset);

  /// Checklist row status when estimated finish is close to sunset.
  ///
  /// In en, this message translates to:
  /// **'Finish close to sunset ({sunset}) — pack a headlamp'**
  String before_you_go_sunset_tight(String sunset);

  /// Checklist row status when estimated finish is after sunset.
  ///
  /// In en, this message translates to:
  /// **'After sunset ({sunset}) — start earlier or pack a headlamp'**
  String before_you_go_sunset_late(String sunset);

  /// Checklist row status when water is reported on the trail.
  ///
  /// In en, this message translates to:
  /// **'Water reported on route — still carry at least 1.5 L'**
  String get before_you_go_water_reported;

  /// Checklist row status when no confirmed water source is known on the trail.
  ///
  /// In en, this message translates to:
  /// **'No confirmed water source — carry enough water'**
  String get before_you_go_water_unknown;

  /// Prompt label in pre-hike checklist to share the hike plan with someone.
  ///
  /// In en, this message translates to:
  /// **'Send someone your trail and when you expect to finish'**
  String get before_you_go_share_plan_label;

  /// Share button label in the pre-hike checklist.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get before_you_go_share_btn;

  /// Primary CTA button label in the pre-hike checklist to start the hike.
  ///
  /// In en, this message translates to:
  /// **'Start anyway'**
  String get before_you_go_start_anyway;

  /// Share sheet message text with trail details and estimated finish time.
  ///
  /// In en, this message translates to:
  /// **'Heading out on {trail} ({distance}, ↑ {elevation}). Expecting to finish around {finish}.'**
  String before_you_go_share_message(
    String trail,
    String distance,
    String elevation,
    String finish,
  );

  /// Share sheet message text with trail details when no ETA is available.
  ///
  /// In en, this message translates to:
  /// **'Heading out on {trail} ({distance}, ↑ {elevation}).'**
  String before_you_go_share_message_no_eta(
    String trail,
    String distance,
    String elevation,
  );

  /// Title of the prompt asking whether to switch to an alternate trail.
  ///
  /// In en, this message translates to:
  /// **'Switch trail?'**
  String get path_change_title;

  /// Body of the trail switch prompt showing current trail, destination, duration, and time delta.
  ///
  /// In en, this message translates to:
  /// **'You\'re on {trail}. Reach {destination} in {duration} ({delta}).'**
  String path_change_body(
    String trail,
    String destination,
    String duration,
    String delta,
  );

  /// Positive time difference in minutes when switching trails.
  ///
  /// In en, this message translates to:
  /// **'+{minutes} min'**
  String path_change_delta_plus(int minutes);

  /// Negative time difference in minutes when switching trails.
  ///
  /// In en, this message translates to:
  /// **'-{minutes} min'**
  String path_change_delta_minus(int minutes);

  /// Label when the alternate trail takes the same time.
  ///
  /// In en, this message translates to:
  /// **'same time'**
  String get path_change_delta_same;

  /// Action button to switch to the previewed alternate route.
  ///
  /// In en, this message translates to:
  /// **'Switch'**
  String get nav_alt_preview_switch;

  /// Action button to close the alternate route preview.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get nav_alt_preview_close;

  /// Title of the pre-start navigation ready sheet.
  ///
  /// In en, this message translates to:
  /// **'Ready to go'**
  String get nav_ready_title;

  /// Primary button to start navigation.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get nav_ready_start;

  /// Status text while waiting for a GPS fix before starting.
  ///
  /// In en, this message translates to:
  /// **'Waiting for GPS fix…'**
  String get nav_ready_gps_waiting;

  /// Status text when GPS fix is ready with accuracy in meters.
  ///
  /// In en, this message translates to:
  /// **'GPS ready (±{meters} m)'**
  String nav_ready_gps_ok(int meters);

  /// Battery percentage chip shown on the navigation ready sheet.
  ///
  /// In en, this message translates to:
  /// **'Battery {percent}%'**
  String nav_ready_battery(int percent);

  /// Title of the active navigation hike menu sheet.
  ///
  /// In en, this message translates to:
  /// **'Hike menu'**
  String get nav_menu_title;

  /// Hike menu option for activity details.
  ///
  /// In en, this message translates to:
  /// **'Activity'**
  String get nav_menu_activity;

  /// Hike menu option for trail conditions.
  ///
  /// In en, this message translates to:
  /// **'Conditions'**
  String get nav_menu_conditions;

  /// Hike menu option for live location sharing.
  ///
  /// In en, this message translates to:
  /// **'Live location'**
  String get nav_menu_live_location;

  /// Hike menu option for navigation alerts.
  ///
  /// In en, this message translates to:
  /// **'Alerts'**
  String get nav_menu_alerts;

  /// Hike menu option to switch to another trail.
  ///
  /// In en, this message translates to:
  /// **'Switch trail'**
  String get nav_menu_switch_trail;

  /// Hike menu option to add a waypoint.
  ///
  /// In en, this message translates to:
  /// **'Add point'**
  String get nav_menu_add_point;

  /// Hike menu option to view GPS diagnostics.
  ///
  /// In en, this message translates to:
  /// **'GPS details'**
  String get nav_menu_gps_details;

  /// Title shown when navigation recording is paused with elapsed duration.
  ///
  /// In en, this message translates to:
  /// **'Paused · {duration}'**
  String nav_pause_title(String duration);

  /// Subtitle shown when navigation recording is paused.
  ///
  /// In en, this message translates to:
  /// **'Moving time is paused'**
  String get nav_pause_subtitle;

  /// Button to resume a paused navigation session.
  ///
  /// In en, this message translates to:
  /// **'Resume'**
  String get nav_pause_resume;

  /// Button to finish a paused navigation session.
  ///
  /// In en, this message translates to:
  /// **'Finish'**
  String get nav_pause_finish;

  /// Title of the 30-minute pre-sunset warning.
  ///
  /// In en, this message translates to:
  /// **'Darkness approaching'**
  String get nav_sunset_alert_30_title;

  /// Body of the 30-minute pre-sunset warning.
  ///
  /// In en, this message translates to:
  /// **'Sunset is at {sunset}. Ready your headlamp or pick up the pace.'**
  String nav_sunset_alert_30_body(String sunset);

  /// Title of the warning when estimated finish is after sunset.
  ///
  /// In en, this message translates to:
  /// **'Finish after sunset'**
  String get nav_sunset_alert_after_title;

  /// Body of the warning when estimated finish is after sunset.
  ///
  /// In en, this message translates to:
  /// **'Sunset is at {sunset}. Turn on your headlamp and watch the trail markers.'**
  String nav_sunset_alert_after_body(String sunset);

  /// Compact pill showing ridge sunset time and headlamp reminder.
  ///
  /// In en, this message translates to:
  /// **'Ridge sunset {sunset} · pack headlamp'**
  String nav_sunset_pill_ridge(String sunset);

  /// Button to snooze the sunset alert for 30 minutes.
  ///
  /// In en, this message translates to:
  /// **'Snooze 30 min'**
  String get nav_sunset_snooze;

  /// Button to dismiss the sunset alert.
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get nav_sunset_dismiss;

  /// Celebration title when arriving at a summit.
  ///
  /// In en, this message translates to:
  /// **'You reached the summit!'**
  String get nav_summit_title;

  /// Subtitle showing summit name and altitude.
  ///
  /// In en, this message translates to:
  /// **'{name} · {altitude}'**
  String nav_summit_subtitle(String name, String altitude);

  /// Action button to take a photo at the summit.
  ///
  /// In en, this message translates to:
  /// **'Take a photo'**
  String get nav_summit_take_photo;

  /// Off-trail banner hero text showing distance off trail and direction back.
  ///
  /// In en, this message translates to:
  /// **'You\'re {meters} m off · Trail is to your {direction}'**
  String nav_offtrail_hero(int meters, String direction);

  /// Primary action button to route back to the trail when off-trail.
  ///
  /// In en, this message translates to:
  /// **'Take me back'**
  String get nav_offtrail_take_back;

  /// Secondary action button to dismiss off-trail warning.
  ///
  /// In en, this message translates to:
  /// **'I know, keep going'**
  String get nav_offtrail_know_way;

  /// Label for current speed in the recording HUD.
  ///
  /// In en, this message translates to:
  /// **'Speed'**
  String get nav_recording_speed;

  /// Title showing active recording state and elapsed duration.
  ///
  /// In en, this message translates to:
  /// **'Recording · {duration}'**
  String nav_recording_title(String duration);

  /// Stat label for maximum altitude on the tour completion summary.
  ///
  /// In en, this message translates to:
  /// **'Max altitude'**
  String get tour_done_max_altitude;

  /// Title displayed on the SOS countdown screen before the alert is sent.
  ///
  /// In en, this message translates to:
  /// **'Sending SOS alert'**
  String get sos_countdown_title;

  /// Countdown text showing remaining seconds before sending the SOS alert.
  ///
  /// In en, this message translates to:
  /// **'Sending in {seconds} s'**
  String sos_countdown_seconds(int seconds);

  /// Button label to cancel the SOS alert during countdown.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get sos_countdown_cancel;

  /// Button label to skip the SOS countdown and send immediately.
  ///
  /// In en, this message translates to:
  /// **'Send now'**
  String get sos_countdown_send_now;

  /// Section header for the live SOS dispatch progress steps.
  ///
  /// In en, this message translates to:
  /// **'What\'s happening now'**
  String get sos_steps_header;

  /// SOS step status when the server alert has been delivered.
  ///
  /// In en, this message translates to:
  /// **'Alert sent to your group and active hikers nearby'**
  String get sos_step_server_sent;

  /// SOS step status when offline and queued to send once signal returns.
  ///
  /// In en, this message translates to:
  /// **'No signal — will send automatically when back online'**
  String get sos_step_server_waiting;

  /// SOS step status when nearby hikers are alerted via Bluetooth.
  ///
  /// In en, this message translates to:
  /// **'Nearby hikers alerted over Bluetooth ({count} detected)'**
  String sos_step_ble_active(int count);

  /// SOS step status when broadcasting over Bluetooth with no nearby devices detected yet.
  ///
  /// In en, this message translates to:
  /// **'Broadcasting over Bluetooth to nearby hiiko phones'**
  String get sos_step_ble_active_zero;

  /// Explanatory note that BLE relay reaches Salvamont only if a nearby phone has cellular signal.
  ///
  /// In en, this message translates to:
  /// **'Reaches Salvamont only if a nearby phone has signal.'**
  String get sos_step_ble_salvamont_note;

  /// Action button label to send an emergency SMS to a named contact.
  ///
  /// In en, this message translates to:
  /// **'Send SMS to {name}'**
  String sos_step_sms_cta(String name);

  /// Action button label to send an emergency SMS when no contact name is available.
  ///
  /// In en, this message translates to:
  /// **'Send SMS to emergency contact'**
  String get sos_step_sms_cta_generic;

  /// Pre-filled emergency SMS body including GPS coordinates and trail name.
  ///
  /// In en, this message translates to:
  /// **'Mountain SOS! My location: {coords} ({trail}). I need help.'**
  String sos_step_sms_body_coords(String coords, String trail);

  /// Pre-filled emergency SMS body when no exact GPS fix is available.
  ///
  /// In en, this message translates to:
  /// **'Mountain SOS! No location available. I need help.'**
  String get sos_step_sms_body_no_coords;

  /// Explicit label shown when an SOS alert has no valid GPS fix.
  ///
  /// In en, this message translates to:
  /// **'No location'**
  String get sos_no_location;

  /// Relative age label in seconds for an SOS GPS fix.
  ///
  /// In en, this message translates to:
  /// **'{seconds} s ago'**
  String sos_location_age_seconds(int seconds);

  /// Relative age label in minutes for an SOS GPS fix.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min ago'**
  String sos_location_age_minutes(int minutes);

  /// Relative age label in hours for an SOS GPS fix.
  ///
  /// In en, this message translates to:
  /// **'{hours} h ago'**
  String sos_location_age_hours(int hours);

  /// Prefix label before user medical notes on an SOS card.
  ///
  /// In en, this message translates to:
  /// **'Medical notes'**
  String get sos_medical_notes_prefix;

  /// Banner title shown when at least one responder has accepted an SOS alert.
  ///
  /// In en, this message translates to:
  /// **'Help is on the way'**
  String get sos_help_coming_title;

  /// Approximate ETA label for an incoming SOS responder.
  ///
  /// In en, this message translates to:
  /// **'~{minutes} min'**
  String sos_responder_eta_approx(int minutes);

  /// Title of the incoming nearby SOS alert dialog.
  ///
  /// In en, this message translates to:
  /// **'Nearby SOS alert'**
  String get sos_incoming_popup_title;

  /// Button label to view a nearby SOS alert location on the map.
  ///
  /// In en, this message translates to:
  /// **'View on map'**
  String get sos_incoming_popup_view_map;

  /// Primary action button confirming the user can respond to an SOS alert.
  ///
  /// In en, this message translates to:
  /// **'I can help'**
  String get sos_incoming_popup_can_help;

  /// Secondary action button declining to respond to an SOS alert.
  ///
  /// In en, this message translates to:
  /// **'Can\'t help right now'**
  String get sos_incoming_popup_cannot_help;

  /// ETA string indicating when a group member will reach the current user.
  ///
  /// In en, this message translates to:
  /// **'reaches you in ~{minutes} min'**
  String group_member_eta_to_me(int minutes);

  /// Title for the live location sharing sheet or section.
  ///
  /// In en, this message translates to:
  /// **'Live location'**
  String get group_live_share_title;

  /// Bullet explaining that live location sharing shows real-time map position.
  ///
  /// In en, this message translates to:
  /// **'Where you are on the map in real time'**
  String get group_live_share_item_where;

  /// Bullet explaining that live location sharing includes estimated hike finish time.
  ///
  /// In en, this message translates to:
  /// **'Estimated time when you finish'**
  String get group_live_share_item_eta;

  /// Bullet explaining when the live location share link expires.
  ///
  /// In en, this message translates to:
  /// **'The link stops when you end the hike or revoke it'**
  String get group_live_share_item_stop;

  /// Title of the low battery advisory sheet.
  ///
  /// In en, this message translates to:
  /// **'Low battery'**
  String get low_battery_title;

  /// Subtitle introducing battery-saving tips during a hike.
  ///
  /// In en, this message translates to:
  /// **'Suggestions to make your battery last:'**
  String get low_battery_subtitle;

  /// Title for the screen brightness battery-saving tip.
  ///
  /// In en, this message translates to:
  /// **'Lower screen brightness'**
  String get low_battery_tip_brightness_title;

  /// Body text for the screen brightness battery-saving tip.
  ///
  /// In en, this message translates to:
  /// **'The display uses the most power on the trail. Lower brightness in phone settings.'**
  String get low_battery_tip_brightness_body;

  /// Title for the offline maps battery-saving tip.
  ///
  /// In en, this message translates to:
  /// **'Check offline maps'**
  String get low_battery_tip_map_title;

  /// Body text for the offline maps battery-saving tip.
  ///
  /// In en, this message translates to:
  /// **'With saved maps you can turn off mobile data or use airplane mode.'**
  String get low_battery_tip_map_body;

  /// Title for the share location battery-saving tip.
  ///
  /// In en, this message translates to:
  /// **'Share your location now'**
  String get low_battery_tip_share_title;

  /// Body text for the share location battery-saving tip.
  ///
  /// In en, this message translates to:
  /// **'Let someone know where you are while you still have signal and battery.'**
  String get low_battery_tip_share_body;

  /// Action button on the low battery sheet to open offline maps.
  ///
  /// In en, this message translates to:
  /// **'Offline maps'**
  String get low_battery_action_offline_maps;

  /// Action button on the low battery sheet to share current location.
  ///
  /// In en, this message translates to:
  /// **'Share location'**
  String get low_battery_action_share_now;

  /// Short actionable safety advice shown on bear report card.
  ///
  /// In en, this message translates to:
  /// **'Don\'t run. Back away slowly facing it and speak calmly.'**
  String get report_advice_bear;

  /// Short actionable safety advice shown on sheepfold dogs report card.
  ///
  /// In en, this message translates to:
  /// **'Give the sheepfold a wide berth, don\'t run.'**
  String get report_advice_dogs;

  /// Short actionable safety advice shown on ice/mud report card.
  ///
  /// In en, this message translates to:
  /// **'Wear traction spikes, move slowly.'**
  String get report_advice_ice_mud;

  /// Short actionable safety advice shown on fallen tree report card.
  ///
  /// In en, this message translates to:
  /// **'Watch your footing and check the terrain ahead.'**
  String get report_advice_fallen_tree;

  /// Short actionable safety advice shown on snow report card.
  ///
  /// In en, this message translates to:
  /// **'Snow on trail, check your winter gear.'**
  String get report_advice_snow;

  /// Link label opening the bear encounter safety guide.
  ///
  /// In en, this message translates to:
  /// **'What to do if you see a bear'**
  String get report_bear_guide_link;

  /// Title of the bear encounter safety guide sheet.
  ///
  /// In en, this message translates to:
  /// **'If you encounter a bear'**
  String get report_bear_guide_title;

  /// Source attribution subtitle for the bear encounter safety guide.
  ///
  /// In en, this message translates to:
  /// **'Salvamont / Romsilva guidance'**
  String get report_bear_guide_source;

  /// First safety bullet in the bear encounter guide.
  ///
  /// In en, this message translates to:
  /// **'Don\'t run and don\'t turn your back — back away slowly while facing it.'**
  String get report_bear_guide_b1;

  /// Second safety bullet in the bear encounter guide.
  ///
  /// In en, this message translates to:
  /// **'Speak calmly, avoid sudden movements and direct eye contact.'**
  String get report_bear_guide_b2;

  /// Third safety bullet in the bear encounter guide.
  ///
  /// In en, this message translates to:
  /// **'Don\'t throw stones, never approach, and don\'t stop to take photos.'**
  String get report_bear_guide_b3;

  /// Fourth safety bullet in the bear encounter guide.
  ///
  /// In en, this message translates to:
  /// **'If you carry food, leave it behind and move away slowly.'**
  String get report_bear_guide_b4;

  /// Fifth safety bullet in the bear encounter guide.
  ///
  /// In en, this message translates to:
  /// **'If you carry bear spray, keep it ready; call 112 once safe.'**
  String get report_bear_guide_b5;

  /// Feedback snackbar or banner after voting on a trail report.
  ///
  /// In en, this message translates to:
  /// **'Thanks, your update helps the trail community.'**
  String get report_vote_thanks;

  /// Label indicating a permanent trail landmark does not expire.
  ///
  /// In en, this message translates to:
  /// **'Stays'**
  String get report_ttl_permanent;

  /// Hint explaining a report queued offline will sync once signal returns.
  ///
  /// In en, this message translates to:
  /// **'Sends even without signal, once you\'re back online.'**
  String get report_offline_queue_hint;

  /// Title of the live trail activity and reports sheet.
  ///
  /// In en, this message translates to:
  /// **'On trail now'**
  String get now_on_trail_title;

  /// Privacy note explaining hiker counts on trail are anonymous.
  ///
  /// In en, this message translates to:
  /// **'Anonymous count — we never show who is on trail.'**
  String get now_on_trail_anonymous_note;

  /// Section title for typical busy hours chart on a trail.
  ///
  /// In en, this message translates to:
  /// **'Usually busy'**
  String get now_on_trail_busy_hours_title;

  /// Caption below busy hours chart explaining 14-day aggregation and k-anonymity hiding.
  ///
  /// In en, this message translates to:
  /// **'14-day average · low-traffic hours are hidden.'**
  String get now_on_trail_busy_hours_caption;

  /// Section heading for active temporary reports on the trail.
  ///
  /// In en, this message translates to:
  /// **'Active alerts'**
  String get now_on_trail_active_reports;

  /// Section heading for permanent trail landmarks.
  ///
  /// In en, this message translates to:
  /// **'Trail landmarks'**
  String get now_on_trail_permanent_points;

  /// Empty state message when there are no active trail reports.
  ///
  /// In en, this message translates to:
  /// **'No active alerts right now.'**
  String get now_on_trail_no_reports;

  /// Relative expiry label for an active trail report.
  ///
  /// In en, this message translates to:
  /// **'expires in {time}'**
  String now_on_trail_expires_in(String time);

  /// Summary of community confirmation and dismissal votes for a report.
  ///
  /// In en, this message translates to:
  /// **'{confirm} confirmed · {dismiss} gone'**
  String now_on_trail_votes_summary(int confirm, int dismiss);

  /// Badge count of active alerts on a selected trail.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 alert} other{{count} alerts}}'**
  String selected_trail_alerts_count(int count);

  /// Title of the ridge wind warning banner during navigation.
  ///
  /// In en, this message translates to:
  /// **'Strong ridge wind'**
  String get nav_ridge_wind_title;

  /// Body of the ridge wind warning banner showing gust speed and ETA.
  ///
  /// In en, this message translates to:
  /// **'Gusts of {kmh} km/h on the ridge in ~{minutes} min.'**
  String nav_ridge_wind_body(int kmh, int minutes);

  /// Action button to switch to a ridge-bypassing route.
  ///
  /// In en, this message translates to:
  /// **'Bypass ridge'**
  String get nav_ridge_wind_bypass;

  /// Dismissal button acknowledging the ridge wind warning.
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get nav_ridge_wind_ack;

  /// Compact warning chip shown during navigation when freezing conditions are expected.
  ///
  /// In en, this message translates to:
  /// **'Freezing on trail · bring spikes'**
  String get nav_freezing_chip;

  /// Primary action label on a community reel post to view the linked trail.
  ///
  /// In en, this message translates to:
  /// **'See trail'**
  String get community_reel_see_trail;

  /// Action sheet option to start navigation on the trail from a community reel.
  ///
  /// In en, this message translates to:
  /// **'Start this trail'**
  String get community_reel_start_trail;

  /// Action sheet option to open the trail detail page from a community reel.
  ///
  /// In en, this message translates to:
  /// **'Open trail page'**
  String get community_reel_open_trail_page;

  /// Tooltip and label for comments action on a community reel post.
  ///
  /// In en, this message translates to:
  /// **'Comments'**
  String get community_reel_comments;

  /// Tooltip and label for share action on a community reel post.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get community_reel_share;

  /// Tooltip for more options menu on a community reel post.
  ///
  /// In en, this message translates to:
  /// **'More options'**
  String get community_reel_more;

  /// Tooltip for the like button on a community reel post.
  ///
  /// In en, this message translates to:
  /// **'Like'**
  String get community_reel_like_tooltip;

  /// Snackbar or notice shown when a community reel post has no recorded GPX route.
  ///
  /// In en, this message translates to:
  /// **'No recorded route for this post — you can view the trail page.'**
  String get community_reel_no_route;

  /// Tooltip for switching community feed to list view.
  ///
  /// In en, this message translates to:
  /// **'List view'**
  String get community_reel_view_list_tooltip;

  /// Tooltip for switching community feed to full-screen reels view.
  ///
  /// In en, this message translates to:
  /// **'Reels view'**
  String get community_reel_view_reels_tooltip;

  /// Empty state message when there are no hike photos in the community reels feed.
  ///
  /// In en, this message translates to:
  /// **'No hike photos here yet.'**
  String get community_reel_empty;

  /// Toggle label on tour publish sheet to show or hide start and finish segments.
  ///
  /// In en, this message translates to:
  /// **'Show start & finish'**
  String get tour_publish_show_start_label;

  /// Helper text explaining the 200m start and finish privacy trim toggle.
  ///
  /// In en, this message translates to:
  /// **'When off, the first and last 200 m are hidden from the public route.'**
  String get tour_publish_show_start_hint;

  /// Profile tab label for the user's hikes.
  ///
  /// In en, this message translates to:
  /// **'Hikes'**
  String get profile_tab_hikes;

  /// Profile tab label for the user's photos.
  ///
  /// In en, this message translates to:
  /// **'Photos'**
  String get profile_tab_photos;

  /// Profile tab label for the user's reviews.
  ///
  /// In en, this message translates to:
  /// **'Reviews'**
  String get profile_tab_reviews;

  /// Empty state message in the profile photos tab.
  ///
  /// In en, this message translates to:
  /// **'No public photos yet.'**
  String get profile_photos_empty;

  /// Empty state message in the profile reviews tab.
  ///
  /// In en, this message translates to:
  /// **'No reviews yet.'**
  String get profile_reviews_empty;

  /// Section header for notifications received today.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get notifications_group_today;

  /// Section header for notifications received this week.
  ///
  /// In en, this message translates to:
  /// **'This week'**
  String get notifications_group_week;

  /// Section header for older notifications.
  ///
  /// In en, this message translates to:
  /// **'Earlier'**
  String get notifications_group_earlier;

  /// Dialog title asking the user to enable Bluetooth.
  ///
  /// In en, this message translates to:
  /// **'Turn on Bluetooth?'**
  String get bluetooth_power_title;

  /// Explanation of why Bluetooth is needed for offline SOS and group visibility.
  ///
  /// In en, this message translates to:
  /// **'With Bluetooth on, you can send and receive SOS even with no signal, and your group sees you on the map.'**
  String get bluetooth_power_reason;

  /// Primary button label to turn on Bluetooth.
  ///
  /// In en, this message translates to:
  /// **'Turn on'**
  String get bluetooth_power_turn_on;

  /// Hint explaining how to turn on Bluetooth on iOS.
  ///
  /// In en, this message translates to:
  /// **'On iPhone you turn it on in Settings or Control Center.'**
  String get bluetooth_power_ios_hint;

  /// Secondary button label to never ask to turn on Bluetooth again.
  ///
  /// In en, this message translates to:
  /// **'Don\'t ask again'**
  String get bluetooth_power_never;

  /// Onboarding step progress indicator.
  ///
  /// In en, this message translates to:
  /// **'Step {current} of {total}'**
  String onboarding_step_progress(int current, int total);

  /// Button label to skip an onboarding step for later.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get onboarding_skip;

  /// Button label to continue to the next onboarding step.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get onboarding_continue;

  /// Button label to finish onboarding and open the map.
  ///
  /// In en, this message translates to:
  /// **'Open the map'**
  String get onboarding_start_exploring;

  /// Title for the onboarding email confirmation step.
  ///
  /// In en, this message translates to:
  /// **'Confirm your email'**
  String get onboarding_email_code_title;

  /// Body text for the onboarding email confirmation step.
  ///
  /// In en, this message translates to:
  /// **'Enter your email or continue with standard sign-in.'**
  String get onboarding_email_code_body;

  /// Title for the onboarding hiking pace step.
  ///
  /// In en, this message translates to:
  /// **'How fast do you usually climb?'**
  String get onboarding_pace_title;

  /// Subtitle for the onboarding hiking pace step.
  ///
  /// In en, this message translates to:
  /// **'We use your pace to estimate remaining trail time accurately.'**
  String get onboarding_pace_subtitle;

  /// Label for the relaxed hiking pace option.
  ///
  /// In en, this message translates to:
  /// **'Relaxed'**
  String get onboarding_pace_relaxed;

  /// Description for the relaxed hiking pace option.
  ///
  /// In en, this message translates to:
  /// **'Frequent breaks, easy pace'**
  String get onboarding_pace_relaxed_desc;

  /// Label for the moderate hiking pace option.
  ///
  /// In en, this message translates to:
  /// **'Moderate'**
  String get onboarding_pace_moderate;

  /// Description for the moderate hiking pace option.
  ///
  /// In en, this message translates to:
  /// **'Standard hiking pace'**
  String get onboarding_pace_moderate_desc;

  /// Label for the fast hiking pace option.
  ///
  /// In en, this message translates to:
  /// **'Fast'**
  String get onboarding_pace_fast;

  /// Description for the fast hiking pace option.
  ///
  /// In en, this message translates to:
  /// **'Steady climbs, short stops'**
  String get onboarding_pace_fast_desc;

  /// Title for the onboarding permissions step.
  ///
  /// In en, this message translates to:
  /// **'Permissions for trail & SOS'**
  String get onboarding_permissions_title;

  /// Reason for requesting location permission during onboarding.
  ///
  /// In en, this message translates to:
  /// **'Location shows where you are on the map and warns if you leave the trail.'**
  String get onboarding_permissions_location_reason;

  /// Reason for requesting notifications permission during onboarding.
  ///
  /// In en, this message translates to:
  /// **'Notifications alert you about sunset, hazards ahead, and SOS alerts.'**
  String get onboarding_permissions_notif_reason;

  /// Reason for requesting Bluetooth permission during onboarding.
  ///
  /// In en, this message translates to:
  /// **'Bluetooth sends and receives SOS with no signal and shows your group on the map.'**
  String get onboarding_permissions_bt_reason;

  /// Primary button label to grant permissions during onboarding.
  ///
  /// In en, this message translates to:
  /// **'Grant permissions'**
  String get onboarding_permissions_allow;

  /// Subtitle for the onboarding emergency contact step.
  ///
  /// In en, this message translates to:
  /// **'Stored locally on your phone. Call or send an SMS fast from the SOS screen.'**
  String get onboarding_emergency_subtitle;

  /// Button label to set up the emergency contact during onboarding.
  ///
  /// In en, this message translates to:
  /// **'Set up contact'**
  String get onboarding_emergency_setup;

  /// Subtitle for the onboarding offline map download step.
  ///
  /// In en, this message translates to:
  /// **'Signal often drops in the mountains. Here is the nearest massif:'**
  String get onboarding_offline_subtitle;

  /// Button label to open the offline maps manager from onboarding.
  ///
  /// In en, this message translates to:
  /// **'Open offline maps'**
  String get onboarding_offline_open_manager;

  /// Me tab row title for offline maps.
  ///
  /// In en, this message translates to:
  /// **'Offline maps'**
  String get me_offline_maps_row;

  /// Me tab row subtitle for offline maps.
  ///
  /// In en, this message translates to:
  /// **'Downloaded massifs and storage'**
  String get me_offline_maps_sub;

  /// Me tab row title for user tours.
  ///
  /// In en, this message translates to:
  /// **'My tours'**
  String get me_my_tours_row;

  /// Me tab row subtitle for user tours.
  ///
  /// In en, this message translates to:
  /// **'Recorded tracks and saved tours'**
  String get me_my_tours_sub;

  /// Me tab row title for settings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get me_settings_row;

  /// Me tab row subtitle for settings.
  ///
  /// In en, this message translates to:
  /// **'Account, notifications, appearance & data'**
  String get me_settings_sub;

  /// Summary label showing total offline map storage used.
  ///
  /// In en, this message translates to:
  /// **'Storage used: {used}'**
  String offline_storage_summary(String used);

  /// Empty state message when no offline maps are downloaded.
  ///
  /// In en, this message translates to:
  /// **'No offline maps downloaded yet'**
  String get offline_storage_empty;

  /// Label showing when an offline map was last updated.
  ///
  /// In en, this message translates to:
  /// **'Updated: {date}'**
  String offline_last_updated(String date);

  /// Title for the sun position scrubber sheet on the map.
  ///
  /// In en, this message translates to:
  /// **'Sun on the map'**
  String get sun_scrubber_title;

  /// Note explaining tilted 60-degree terrain with sun-aligned hillshade.
  ///
  /// In en, this message translates to:
  /// **'Tilted relief (60°) with hillshade following sun direction.'**
  String get sun_scrubber_tilted_note;

  /// Sunrise time label in the sun scrubber sheet.
  ///
  /// In en, this message translates to:
  /// **'Sunrise {time}'**
  String sun_scrubber_sunrise(String time);

  /// Sunset time label in the sun scrubber sheet.
  ///
  /// In en, this message translates to:
  /// **'Sunset {time}'**
  String sun_scrubber_sunset(String time);

  /// Sun azimuth angle in degrees.
  ///
  /// In en, this message translates to:
  /// **'Azimuth {deg}°'**
  String sun_scrubber_azimuth(int deg);

  /// Sun altitude angle in degrees.
  ///
  /// In en, this message translates to:
  /// **'Altitude {deg}°'**
  String sun_scrubber_altitude(int deg);

  /// Button label to reset the sun scrubber to the current time.
  ///
  /// In en, this message translates to:
  /// **'Now'**
  String get sun_scrubber_now;

  /// Title for the compass bottom sheet.
  ///
  /// In en, this message translates to:
  /// **'Compass'**
  String get compass_sheet_title;

  /// Compass heading formatted with degrees and cardinal direction.
  ///
  /// In en, this message translates to:
  /// **'{deg}° {cardinal}'**
  String compass_heading_label(int deg, String cardinal);

  /// Bearing toward a selected peak with name, degrees, and cardinal direction.
  ///
  /// In en, this message translates to:
  /// **'Bearing to {name}: {deg}° {cardinal}'**
  String compass_bearing_to_peak(String name, int deg, String cardinal);

  /// Guidance to turn left by a number of degrees to face the target.
  ///
  /// In en, this message translates to:
  /// **'Turn {deg}° left'**
  String compass_turn_left(int deg);

  /// Guidance to turn right by a number of degrees to face the target.
  ///
  /// In en, this message translates to:
  /// **'Turn {deg}° right'**
  String compass_turn_right(int deg);

  /// Status shown when the compass heading is aligned with the peak.
  ///
  /// In en, this message translates to:
  /// **'Aligned with peak'**
  String get compass_aligned;

  /// Message shown when the device lacks a compass sensor.
  ///
  /// In en, this message translates to:
  /// **'Compass sensor unavailable on this device.'**
  String get compass_no_sensor;

  /// Pluralized count of trails in a massif.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 trail} other{{count} trails}}'**
  String massif_trails_count(int count);

  /// Status label when the massif offline map is downloaded.
  ///
  /// In en, this message translates to:
  /// **'Massif map downloaded'**
  String get massif_offline_ready;

  /// Action label to download the massif map for offline use.
  ///
  /// In en, this message translates to:
  /// **'Download offline map'**
  String get massif_offline_download;

  /// Banner message when offline but the massif map is downloaded.
  ///
  /// In en, this message translates to:
  /// **'No signal · downloaded map works normally'**
  String get massif_no_signal_downloaded;

  /// Banner message when offline and the massif map is not downloaded.
  ///
  /// In en, this message translates to:
  /// **'No signal · download this massif when back online'**
  String get massif_no_signal_missing;

  /// Elevation of a mountain cabin in meters.
  ///
  /// In en, this message translates to:
  /// **'Elevation {ele} m'**
  String cabin_sheet_elevation(int ele);

  /// Distance from the user to the cabin.
  ///
  /// In en, this message translates to:
  /// **'{dist} away'**
  String cabin_sheet_distance(String dist);

  /// Action button to call the mountain cabin.
  ///
  /// In en, this message translates to:
  /// **'Call cabin'**
  String get cabin_sheet_phone;

  /// Action button to navigate to the mountain cabin.
  ///
  /// In en, this message translates to:
  /// **'Navigate here'**
  String get cabin_sheet_navigate;

  /// Action button to copy the cabin coordinates.
  ///
  /// In en, this message translates to:
  /// **'Copy coordinates'**
  String get cabin_sheet_copy_coords;

  /// Section title for today's hiking statistics in the journal.
  ///
  /// In en, this message translates to:
  /// **'Today\'s stats'**
  String get journal_today_title;

  /// Empty state when no hike has been recorded today.
  ///
  /// In en, this message translates to:
  /// **'No hike recorded today.'**
  String get journal_today_empty;

  /// Title for crowdsourced trail conditions section.
  ///
  /// In en, this message translates to:
  /// **'What hikers report'**
  String get crowd_conditions_title;

  /// Subtitle showing the 7-day window and count of hiker condition reports.
  ///
  /// In en, this message translates to:
  /// **'Last 7 days · {count} reports'**
  String crowd_conditions_subtitle(int count);

  /// Trail condition label for dry terrain.
  ///
  /// In en, this message translates to:
  /// **'Dry'**
  String get condition_label_dry;

  /// Trail condition label for windy conditions.
  ///
  /// In en, this message translates to:
  /// **'Wind'**
  String get condition_label_wind;

  /// Trail condition label for foggy conditions.
  ///
  /// In en, this message translates to:
  /// **'Fog'**
  String get condition_label_fog;

  /// Title for the trail segment detail sheet.
  ///
  /// In en, this message translates to:
  /// **'Trail segment'**
  String get segment_sheet_title;

  /// Kilometer range of a trail segment.
  ///
  /// In en, this message translates to:
  /// **'km {startKm} – {endKm}'**
  String segment_sheet_range(String startKm, String endKm);

  /// Average slope grade percentage of a trail segment.
  ///
  /// In en, this message translates to:
  /// **'Avg grade {pct}%'**
  String segment_sheet_grade(String pct);

  /// Title of the activity picker sheet shown before starting a recording.
  ///
  /// In en, this message translates to:
  /// **'What are you doing today?'**
  String get activity_picker_title;

  /// Subtitle explaining why the user picks an activity type.
  ///
  /// In en, this message translates to:
  /// **'Pick your activity so stats and track summary match your day.'**
  String get activity_picker_subtitle;

  /// Activity type label for hiking.
  ///
  /// In en, this message translates to:
  /// **'Hike'**
  String get activity_type_hike;

  /// Activity type label for ski touring.
  ///
  /// In en, this message translates to:
  /// **'Ski touring'**
  String get activity_type_ski_touring;

  /// Activity type label for resort skiing or snowboarding.
  ///
  /// In en, this message translates to:
  /// **'Resort ski'**
  String get activity_type_resort_ski;

  /// Activity type label for snowshoeing.
  ///
  /// In en, this message translates to:
  /// **'Snowshoe'**
  String get activity_type_snowshoe;

  /// Short description for the hiking activity type.
  ///
  /// In en, this message translates to:
  /// **'On foot, classic hiking stats'**
  String get activity_type_hike_desc;

  /// Short description for the ski touring activity type.
  ///
  /// In en, this message translates to:
  /// **'Skinning + descents, slopes over 30° highlighted'**
  String get activity_type_ski_touring_desc;

  /// Short description for the resort ski activity type.
  ///
  /// In en, this message translates to:
  /// **'Alpine skiing or snowboarding on piste'**
  String get activity_type_resort_ski_desc;

  /// Short description for the snowshoe activity type.
  ///
  /// In en, this message translates to:
  /// **'Winter hiking on snowshoes'**
  String get activity_type_snowshoe_desc;

  /// Section heading for live Google Places community photos on a trail.
  ///
  /// In en, this message translates to:
  /// **'Community photos'**
  String get googlePlacePhotosTitle;

  /// Attribution link opening the trail place on Google Maps.
  ///
  /// In en, this message translates to:
  /// **'View on Google Maps'**
  String get googlePlacePhotosViewOnMaps;

  /// Action link in the photo lightbox opening the photo or place in Google Maps.
  ///
  /// In en, this message translates to:
  /// **'Open in Google Maps'**
  String get googlePlacePhotosOpenInMaps;

  /// Tooltip for the close button in the Google Maps photo lightbox.
  ///
  /// In en, this message translates to:
  /// **'Close photo'**
  String get googlePlacePhotosCloseTooltip;

  /// Semantic accessibility label for a live Google Maps trail photo.
  ///
  /// In en, this message translates to:
  /// **'Google Maps photo'**
  String get googlePlacePhotosSemantics;

  /// Photo credit caption for an illustrative massif photo.
  ///
  /// In en, this message translates to:
  /// **'Illustrative photo · {massif} Mountains'**
  String photo_credit_illustrative(String massif);

  /// Photo credit caption for an illustrative photo without massif name.
  ///
  /// In en, this message translates to:
  /// **'Illustrative photo'**
  String get photo_credit_illustrative_generic;

  /// Attribution line for an Unsplash photo.
  ///
  /// In en, this message translates to:
  /// **'Photo: {author} on Unsplash'**
  String photo_credit_on_unsplash(String author);

  /// Attribution line for a Pexels photo.
  ///
  /// In en, this message translates to:
  /// **'Photo: {author} on Pexels'**
  String photo_credit_on_pexels(String author);

  /// Title of the photo credit details sheet.
  ///
  /// In en, this message translates to:
  /// **'Photo details'**
  String get photo_credit_details_title;

  /// Label for photo author in details sheet.
  ///
  /// In en, this message translates to:
  /// **'Author'**
  String get photo_credit_author_label;

  /// Label for photo license in details sheet.
  ///
  /// In en, this message translates to:
  /// **'License'**
  String get photo_credit_license_label;

  /// Label for photo source in details sheet.
  ///
  /// In en, this message translates to:
  /// **'Source'**
  String get photo_credit_source_label;

  /// Action button to open the photo source link.
  ///
  /// In en, this message translates to:
  /// **'Open source'**
  String get photo_credit_open_source;

  /// Section heading for trailhead start photo.
  ///
  /// In en, this message translates to:
  /// **'Trailhead'**
  String get start_photo_section_title;

  /// Attribution for a hiker-submitted trailhead photo with author and date.
  ///
  /// In en, this message translates to:
  /// **'Photo by {author} · {date}'**
  String start_photo_hiker_credit(String author, String date);

  /// Attribution for an anonymous hiker-submitted trailhead photo.
  ///
  /// In en, this message translates to:
  /// **'Photo by a hiker · {date}'**
  String start_photo_hiker_credit_anon(String date);

  /// Attribution for a Mapillary trailhead photo with creator and date.
  ///
  /// In en, this message translates to:
  /// **'Mapillary photo · {creator} · {date}'**
  String start_photo_mapillary_credit(String creator, String date);

  /// Attribution for a Mapillary trailhead photo with date only.
  ///
  /// In en, this message translates to:
  /// **'Mapillary photo · {date}'**
  String start_photo_mapillary_credit_short(String date);

  /// Action link to open trailhead photo on Mapillary.
  ///
  /// In en, this message translates to:
  /// **'Open on Mapillary'**
  String get start_photo_open_mapillary;

  /// Action button to report an inaccurate trailhead photo.
  ///
  /// In en, this message translates to:
  /// **'Report photo'**
  String get start_photo_report_action;

  /// Confirmation prompt before reporting a trailhead photo.
  ///
  /// In en, this message translates to:
  /// **'Does this photo not show the trailhead?'**
  String get start_photo_report_confirm;

  /// Feedback shown after submitting a trailhead photo report.
  ///
  /// In en, this message translates to:
  /// **'Thank you. Report submitted.'**
  String get start_photo_report_sent;

  /// Feedback shown if the user already reported this trailhead photo.
  ///
  /// In en, this message translates to:
  /// **'You already reported this photo.'**
  String get start_photo_report_already;

  /// Warning notice for unmarked trails advising offline map download.
  ///
  /// In en, this message translates to:
  /// **'Unmarked footpath. Make sure you download the map before leaving.'**
  String get unmarked_trail_notice;

  /// Prompt title asking hiker to capture a trailhead photo.
  ///
  /// In en, this message translates to:
  /// **'Take a photo at the trailhead?'**
  String get start_photo_prompt_title;

  /// Prompt body explaining why trailhead photos help and that GPS metadata is stripped.
  ///
  /// In en, this message translates to:
  /// **'Help hikers after you spot the trailhead easily. GPS metadata is stripped automatically.'**
  String get start_photo_prompt_body;

  /// Button label to take a trailhead photo.
  ///
  /// In en, this message translates to:
  /// **'Take photo'**
  String get start_photo_prompt_take;

  /// Button label to skip taking a trailhead photo.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get start_photo_prompt_skip;

  /// Button label to retake the trailhead photo.
  ///
  /// In en, this message translates to:
  /// **'Retake'**
  String get start_photo_prompt_retake;

  /// Button label to upload the trailhead photo and start navigation.
  ///
  /// In en, this message translates to:
  /// **'Send and start'**
  String get start_photo_prompt_send_start;

  /// Notice that the trailhead photo is queued for offline upload.
  ///
  /// In en, this message translates to:
  /// **'Thank you. The photo will upload once you have signal.'**
  String get start_photo_queued_offline;

  /// Confirmation toast after uploading a trailhead photo.
  ///
  /// In en, this message translates to:
  /// **'Thanks for adding the trailhead photo.'**
  String get start_photo_uploaded_thanks;

  /// Privacy note explaining EXIF and GPS metadata stripping.
  ///
  /// In en, this message translates to:
  /// **'EXIF and GPS metadata are stripped automatically before upload.'**
  String get start_photo_exif_note;

  /// Map layer toggle label for field photos.
  ///
  /// In en, this message translates to:
  /// **'Field photos'**
  String get layers_field_photos;

  /// Subtitle for the field photos map layer toggle.
  ///
  /// In en, this message translates to:
  /// **'Hiker photos and Mapillary coverage (close zoom)'**
  String get layers_field_photos_subtitle;

  /// Map legend label for stripe trail marking (ridge route).
  ///
  /// In en, this message translates to:
  /// **'Stripe (ridge)'**
  String get layers_legend_stripe;

  /// Map legend label for triangle trail marking (peak route).
  ///
  /// In en, this message translates to:
  /// **'Triangle (peak)'**
  String get layers_legend_triangle;

  /// Map legend label for cross trail marking (connector route).
  ///
  /// In en, this message translates to:
  /// **'Cross (connector)'**
  String get layers_legend_cross;

  /// Map legend label for dot trail marking (loop route).
  ///
  /// In en, this message translates to:
  /// **'Dot (loop)'**
  String get layers_legend_dot;

  /// Map legend label for elevation contour lines.
  ///
  /// In en, this message translates to:
  /// **'Contour lines'**
  String get layers_legend_contours;

  /// Map legend label for water source or spring.
  ///
  /// In en, this message translates to:
  /// **'Water source'**
  String get layers_legend_water;

  /// Bottom sheet title when tapping a tight map cluster to pick one of its trails.
  ///
  /// In en, this message translates to:
  /// **'Choose trail'**
  String get map_choose_trail;

  /// No description provided for @error_generic_friendly.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load data right now. Try again.'**
  String get error_generic_friendly;

  /// No description provided for @error_network_friendly.
  ///
  /// In en, this message translates to:
  /// **'Can\'t reach the server. Check your connection and try again.'**
  String get error_network_friendly;

  /// No description provided for @error_offline_maps_load_failed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load offline maps. Try again.'**
  String get error_offline_maps_load_failed;

  /// No description provided for @error_offline_maps_auth_required.
  ///
  /// In en, this message translates to:
  /// **'Sign in to browse and download offline maps.'**
  String get error_offline_maps_auth_required;

  /// No description provided for @error_retry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get error_retry;

  /// No description provided for @map_sheet_list_action.
  ///
  /// In en, this message translates to:
  /// **'List'**
  String get map_sheet_list_action;

  /// No description provided for @map_trails_in_area_count.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 trail in area} other{{count} trails in area}}'**
  String map_trails_in_area_count(int count);

  /// No description provided for @search_recent_heading.
  ///
  /// In en, this message translates to:
  /// **'Recent'**
  String get search_recent_heading;

  /// No description provided for @search_clear_short.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get search_clear_short;

  /// No description provided for @filters_title.
  ///
  /// In en, this message translates to:
  /// **'Filters'**
  String get filters_title;

  /// No description provided for @filters_any.
  ///
  /// In en, this message translates to:
  /// **'Any'**
  String get filters_any;

  /// No description provided for @filters_under_hours.
  ///
  /// In en, this message translates to:
  /// **'Under {hours} h'**
  String filters_under_hours(int hours);

  /// No description provided for @filters_up_to_distance.
  ///
  /// In en, this message translates to:
  /// **'Up to {distance}'**
  String filters_up_to_distance(String distance);

  /// No description provided for @filters_up_to_climb.
  ///
  /// In en, this message translates to:
  /// **'Up to {elevation} climb'**
  String filters_up_to_climb(String elevation);

  /// No description provided for @filters_type_title.
  ///
  /// In en, this message translates to:
  /// **'Route type'**
  String get filters_type_title;

  /// No description provided for @filters_type_all.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get filters_type_all;

  /// No description provided for @filters_starts_near_station.
  ///
  /// In en, this message translates to:
  /// **'Starts near a train station'**
  String get filters_starts_near_station;

  /// No description provided for @list_sort_recommended.
  ///
  /// In en, this message translates to:
  /// **'Recommended'**
  String get list_sort_recommended;

  /// No description provided for @layers_base_terrain.
  ///
  /// In en, this message translates to:
  /// **'Terrain'**
  String get layers_base_terrain;

  /// No description provided for @layers_section_on_map.
  ///
  /// In en, this message translates to:
  /// **'On the map'**
  String get layers_section_on_map;

  /// No description provided for @layers_other_maps.
  ///
  /// In en, this message translates to:
  /// **'Other maps'**
  String get layers_other_maps;

  /// No description provided for @layers_waymarks_short.
  ///
  /// In en, this message translates to:
  /// **'Waymarks'**
  String get layers_waymarks_short;

  /// No description provided for @layers_waymarks_subtitle.
  ///
  /// In en, this message translates to:
  /// **'Signs on rocks and trees'**
  String get layers_waymarks_subtitle;

  /// No description provided for @layers_salvamont_subtitle.
  ///
  /// In en, this message translates to:
  /// **'Mountain rescue bases and refuges'**
  String get layers_salvamont_subtitle;

  /// Search results section heading for mountain huts and refuges.
  ///
  /// In en, this message translates to:
  /// **'Mountain huts'**
  String get search_cabins_heading;

  /// Search results section heading for railway stations.
  ///
  /// In en, this message translates to:
  /// **'Train stations'**
  String get search_stations_heading;

  /// Type label in subtitle for massif search results.
  ///
  /// In en, this message translates to:
  /// **'Massif'**
  String get search_massif_type;

  /// No description provided for @trail_hero_photo_counter.
  ///
  /// In en, this message translates to:
  /// **'{total, plural, =1 {{current} / {total} photo} other {{current} / {total} photos}}'**
  String trail_hero_photo_counter(int current, int total);

  /// No description provided for @trail_elevation_profile_title.
  ///
  /// In en, this message translates to:
  /// **'Elevation profile'**
  String get trail_elevation_profile_title;

  /// No description provided for @trail_about_title.
  ///
  /// In en, this message translates to:
  /// **'About the trail'**
  String get trail_about_title;

  /// No description provided for @trail_technical_details_title.
  ///
  /// In en, this message translates to:
  /// **'Technical details'**
  String get trail_technical_details_title;

  /// No description provided for @trail_fact_train.
  ///
  /// In en, this message translates to:
  /// **'{station} station is {distance} from start'**
  String trail_fact_train(String station, String distance);

  /// No description provided for @trail_fact_train_near.
  ///
  /// In en, this message translates to:
  /// **'{station} station is near the start'**
  String trail_fact_train_near(String station);

  /// No description provided for @trail_fact_marking.
  ///
  /// In en, this message translates to:
  /// **'Marking: {marking}'**
  String trail_fact_marking(String marking);

  /// No description provided for @trail_fact_water_reported.
  ///
  /// In en, this message translates to:
  /// **'Water reported on trail'**
  String get trail_fact_water_reported;

  /// No description provided for @trail_fact_water_named.
  ///
  /// In en, this message translates to:
  /// **'Water on trail: {name}'**
  String trail_fact_water_named(String name);

  /// No description provided for @trail_reviews_be_first.
  ///
  /// In en, this message translates to:
  /// **'Be the first to write a review'**
  String get trail_reviews_be_first;

  /// No description provided for @trail_reviews_summary_from.
  ///
  /// In en, this message translates to:
  /// **'Summary from {count} reviews'**
  String trail_reviews_summary_from(int count);

  /// No description provided for @trail_weather_short_title.
  ///
  /// In en, this message translates to:
  /// **'Weather'**
  String get trail_weather_short_title;

  /// No description provided for @trail_weather_hourly_link.
  ///
  /// In en, this message translates to:
  /// **'Hourly'**
  String get trail_weather_hourly_link;

  /// No description provided for @trail_weather_today.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get trail_weather_today;

  /// No description provided for @trail_crowd_now_quiet.
  ///
  /// In en, this message translates to:
  /// **'Now: quiet'**
  String get trail_crowd_now_quiet;

  /// No description provided for @trail_crowd_now_busy.
  ///
  /// In en, this message translates to:
  /// **'Now: busy'**
  String get trail_crowd_now_busy;

  /// No description provided for @trail_menu_group.
  ///
  /// In en, this message translates to:
  /// **'Hike with a group'**
  String get trail_menu_group;

  /// No description provided for @trail_stat_distance_label.
  ///
  /// In en, this message translates to:
  /// **'Distance'**
  String get trail_stat_distance_label;

  /// No description provided for @trail_stat_climb_label.
  ///
  /// In en, this message translates to:
  /// **'Climb'**
  String get trail_stat_climb_label;

  /// No description provided for @trail_stat_time_label.
  ///
  /// In en, this message translates to:
  /// **'Time'**
  String get trail_stat_time_label;

  /// No description provided for @nav_ready_gps_good.
  ///
  /// In en, this message translates to:
  /// **'Good GPS'**
  String get nav_ready_gps_good;

  /// No description provided for @nav_ready_gps_weak.
  ///
  /// In en, this message translates to:
  /// **'Weak GPS'**
  String get nav_ready_gps_weak;

  /// No description provided for @nav_ready_stat_time.
  ///
  /// In en, this message translates to:
  /// **'time'**
  String get nav_ready_stat_time;

  /// No description provided for @nav_ready_stat_distance.
  ///
  /// In en, this message translates to:
  /// **'distance'**
  String get nav_ready_stat_distance;

  /// No description provided for @nav_ready_battery_hours.
  ///
  /// In en, this message translates to:
  /// **'Battery {percent}% · ~{hours} h left'**
  String nav_ready_battery_hours(int percent, int hours);

  /// No description provided for @nav_ready_permissions_hint.
  ///
  /// In en, this message translates to:
  /// **'Notifications and «Always» location keep guidance active while your screen is locked.'**
  String get nav_ready_permissions_hint;

  /// No description provided for @nav_ready_permissions_allow.
  ///
  /// In en, this message translates to:
  /// **'Enable'**
  String get nav_ready_permissions_allow;

  /// No description provided for @nav_remaining_short.
  ///
  /// In en, this message translates to:
  /// **'left'**
  String get nav_remaining_short;

  /// No description provided for @nav_to_summit.
  ///
  /// In en, this message translates to:
  /// **'to top'**
  String get nav_to_summit;

  /// No description provided for @nav_altitude.
  ///
  /// In en, this message translates to:
  /// **'altitude'**
  String get nav_altitude;

  /// No description provided for @nav_sunset_note_ok.
  ///
  /// In en, this message translates to:
  /// **'Sunset at {sunset}. Reach top at {arrival}, enough daylight to descend.'**
  String nav_sunset_note_ok(String sunset, String arrival);

  /// No description provided for @nav_sunset_note_tight.
  ///
  /// In en, this message translates to:
  /// **'Sunset at {sunset}. Reach top at {arrival}, hurry up.'**
  String nav_sunset_note_tight(String sunset, String arrival);

  /// No description provided for @nav_sunset_note_after_now.
  ///
  /// In en, this message translates to:
  /// **'The sun has set. You need a headlamp.'**
  String get nav_sunset_note_after_now;

  /// No description provided for @nav_sunset_note_after_eta.
  ///
  /// In en, this message translates to:
  /// **'Sunset at {sunset}. You arrive after sunset ({arrival}), consider turning back.'**
  String nav_sunset_note_after_eta(String sunset, String arrival);

  /// No description provided for @nav_status_gps_lost.
  ///
  /// In en, this message translates to:
  /// **'GPS lost'**
  String get nav_status_gps_lost;

  /// No description provided for @nav_status_calibrating.
  ///
  /// In en, this message translates to:
  /// **'Calibrating GPS ({count}/{total})'**
  String nav_status_calibrating(int count, int total);

  /// No description provided for @nav_status_sunset.
  ///
  /// In en, this message translates to:
  /// **'Sunset {sunset}'**
  String nav_status_sunset(String sunset);

  /// No description provided for @nav_status_sos.
  ///
  /// In en, this message translates to:
  /// **'SOS active'**
  String get nav_status_sos;

  /// No description provided for @nav_btn_pause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get nav_btn_pause;

  /// No description provided for @nav_btn_finish.
  ///
  /// In en, this message translates to:
  /// **'Finish'**
  String get nav_btn_finish;

  /// No description provided for @nav_pause_live_location_note.
  ///
  /// In en, this message translates to:
  /// **'Moving time is paused. Live location stays active.'**
  String get nav_pause_live_location_note;

  /// No description provided for @nav_sunset_in.
  ///
  /// In en, this message translates to:
  /// **'Sunset in {duration}.'**
  String nav_sunset_in(String duration);

  /// No description provided for @nav_sunset_passed.
  ///
  /// In en, this message translates to:
  /// **'The sun has set.'**
  String get nav_sunset_passed;

  /// No description provided for @nav_sunset_still_dark.
  ///
  /// In en, this message translates to:
  /// **'It\'s still dark.'**
  String get nav_sunset_still_dark;

  /// No description provided for @nav_sunset_descent_need.
  ///
  /// In en, this message translates to:
  /// **'You need {duration} to get down.'**
  String nav_sunset_descent_need(String duration);

  /// No description provided for @nav_sunset_advice_generic.
  ///
  /// In en, this message translates to:
  /// **'Turn back now or take the shortest descent.'**
  String get nav_sunset_advice_generic;

  /// No description provided for @nav_sunset_advice_via.
  ///
  /// In en, this message translates to:
  /// **'Turn back now or take the shortest descent, via {route}.'**
  String nav_sunset_advice_via(String route);

  /// No description provided for @nav_sunset_show_descent.
  ///
  /// In en, this message translates to:
  /// **'Show descent'**
  String get nav_sunset_show_descent;

  /// No description provided for @nav_sunset_have_headlamp.
  ///
  /// In en, this message translates to:
  /// **'I have a headlamp, continue'**
  String get nav_sunset_have_headlamp;

  /// No description provided for @nav_recording_speed_now.
  ///
  /// In en, this message translates to:
  /// **'speed now'**
  String get nav_recording_speed_now;

  /// No description provided for @nav_menu_to_dest.
  ///
  /// In en, this message translates to:
  /// **'To {dest} · {eta}'**
  String nav_menu_to_dest(String dest, String eta);

  /// No description provided for @nav_menu_now_alt.
  ///
  /// In en, this message translates to:
  /// **'now {alt}'**
  String nav_menu_now_alt(String alt);

  /// No description provided for @nav_menu_group.
  ///
  /// In en, this message translates to:
  /// **'Group'**
  String get nav_menu_group;

  /// No description provided for @nav_menu_group_count.
  ///
  /// In en, this message translates to:
  /// **'{count} on map'**
  String nav_menu_group_count(int count);

  /// No description provided for @nav_menu_live_on.
  ///
  /// In en, this message translates to:
  /// **'On'**
  String get nav_menu_live_on;

  /// No description provided for @nav_menu_live_off.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get nav_menu_live_off;

  /// No description provided for @nav_menu_alerts_summary.
  ///
  /// In en, this message translates to:
  /// **'Off-trail · Sunset'**
  String get nav_menu_alerts_summary;

  /// No description provided for @nav_menu_layers_3d.
  ///
  /// In en, this message translates to:
  /// **'Layers & 3D'**
  String get nav_menu_layers_3d;

  /// No description provided for @nav_menu_layers_3d_on.
  ///
  /// In en, this message translates to:
  /// **'3D on'**
  String get nav_menu_layers_3d_on;

  /// No description provided for @nav_menu_add_point_label.
  ///
  /// In en, this message translates to:
  /// **'Add a point'**
  String get nav_menu_add_point_label;

  /// No description provided for @nav_exit_confirm_primary.
  ///
  /// In en, this message translates to:
  /// **'Yes, I\'m done'**
  String get nav_exit_confirm_primary;

  /// No description provided for @nav_exit_give_up.
  ///
  /// In en, this message translates to:
  /// **'Discard hike'**
  String get nav_exit_give_up;

  /// No description provided for @nav_exit_give_up_title.
  ///
  /// In en, this message translates to:
  /// **'Discard hike?'**
  String get nav_exit_give_up_title;

  /// No description provided for @nav_exit_give_up_body.
  ///
  /// In en, this message translates to:
  /// **'Recorded track data so far will be deleted and cannot be recovered.'**
  String get nav_exit_give_up_body;

  /// No description provided for @nav_exit_give_up_confirm.
  ///
  /// In en, this message translates to:
  /// **'Yes, discard'**
  String get nav_exit_give_up_confirm;

  /// No description provided for @nav_exit_back.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get nav_exit_back;

  /// No description provided for @nav_exit_activity_type.
  ///
  /// In en, this message translates to:
  /// **'Activity type'**
  String get nav_exit_activity_type;

  /// No description provided for @nav_exit_continue_short.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get nav_exit_continue_short;

  /// Display name for guest hikers in the Eu header.
  ///
  /// In en, this message translates to:
  /// **'Guest'**
  String get me_guest_title;

  /// Signed-in hiker stats subtitle in the Eu header.
  ///
  /// In en, this message translates to:
  /// **'{hikes, plural, =0{0 hikes} one{1 hike} other{{hikes} hikes}} · {distance} · {peaks, plural, =0{0 peaks} one{1 peak} other{{peaks} peaks}}'**
  String me_stats_summary(int hikes, String distance, int peaks);

  /// Status label for a downloaded massif pack in the Eu offline maps card.
  ///
  /// In en, this message translates to:
  /// **'Ready'**
  String get me_offline_pack_ready;

  /// Status label for an actively downloading massif pack in the Eu offline maps card.
  ///
  /// In en, this message translates to:
  /// **'Downloading · {percent}%'**
  String me_offline_pack_downloading(int percent);

  /// CTA button in the Eu offline maps card to open offline regions.
  ///
  /// In en, this message translates to:
  /// **'Add a massif'**
  String get me_offline_add_massif;

  /// Saved trails count subtitle on the Saved photo tile in Eu.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{0 trails} one{1 trail} other{{count} trails}}'**
  String me_saved_count(int count);

  /// Latest hike subtitle on the My tours photo tile in Eu.
  ///
  /// In en, this message translates to:
  /// **'Latest: {name}'**
  String me_my_tours_latest(String name);

  /// Empty subtitle on the My tours photo tile in Eu.
  ///
  /// In en, this message translates to:
  /// **'No hikes yet'**
  String get me_my_tours_empty;

  /// Title of the group row on the Eu screen.
  ///
  /// In en, this message translates to:
  /// **'My group'**
  String get me_group_row;

  /// Subtitle of the group row on the Eu screen when no group is active.
  ///
  /// In en, this message translates to:
  /// **'Start or join a group'**
  String get me_group_empty;

  /// Subtitle of the group row on the Eu screen when companions are active.
  ///
  /// In en, this message translates to:
  /// **'{names} · {count, plural, one{1 on map} other{{count} on map}}'**
  String me_group_active(String names, int count);

  /// Subtitle of the group row on the Eu screen when only self is in the group.
  ///
  /// In en, this message translates to:
  /// **'Active group · {code}'**
  String me_group_solo(String code);

  /// Subtitle of the emergency contact row on the Eu screen when unset.
  ///
  /// In en, this message translates to:
  /// **'Add a contact'**
  String get me_emergency_add;

  /// Empty state heading when there are no nearby reels.
  ///
  /// In en, this message translates to:
  /// **'No one nearby yet'**
  String get community_reel_empty_nearby_title;

  /// CTA button in the nearby empty state to view national reels.
  ///
  /// In en, this message translates to:
  /// **'See whole country'**
  String get community_reel_see_whole_country;

  /// Short label under the share paper-plane icon on the reel action rail.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get community_reel_send_label;

  /// Header title in the post comments bottom sheet.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{0 comments} =1{1 comment} other{{count} comments}}'**
  String community_post_comments_count(int count);

  /// Reply link label on a post comment.
  ///
  /// In en, this message translates to:
  /// **'Reply'**
  String get community_comment_reply;

  /// Input hint when replying to a specific comment author.
  ///
  /// In en, this message translates to:
  /// **'Reply to {name}…'**
  String community_comment_reply_hint(String name);

  /// Input placeholder in the post comments composer.
  ///
  /// In en, this message translates to:
  /// **'Write a comment…'**
  String get community_comment_input_hint;

  /// Tooltip for the send button in the post comments composer.
  ///
  /// In en, this message translates to:
  /// **'Send comment'**
  String get community_comment_send_tooltip;

  /// Tooltip for liking a post comment.
  ///
  /// In en, this message translates to:
  /// **'Like comment'**
  String get community_comment_like_tooltip;

  /// No description provided for @splash_tagline.
  ///
  /// In en, this message translates to:
  /// **'Trails and safety in the Carpathians'**
  String get splash_tagline;

  /// No description provided for @login_title.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get login_title;

  /// No description provided for @login_subtitle.
  ///
  /// In en, this message translates to:
  /// **'Your hikes and lists are waiting.'**
  String get login_subtitle;

  /// No description provided for @login_cta.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get login_cta;

  /// No description provided for @login_no_account.
  ///
  /// In en, this message translates to:
  /// **'Don\'t have an account?'**
  String get login_no_account;

  /// No description provided for @login_create_one.
  ///
  /// In en, this message translates to:
  /// **'Create one'**
  String get login_create_one;

  /// No description provided for @onboarding_consent_title.
  ///
  /// In en, this message translates to:
  /// **'Before you begin'**
  String get onboarding_consent_title;

  /// No description provided for @onboarding_consent_terms.
  ///
  /// In en, this message translates to:
  /// **'Terms and conditions'**
  String get onboarding_consent_terms;

  /// No description provided for @onboarding_consent_privacy.
  ///
  /// In en, this message translates to:
  /// **'Privacy policy'**
  String get onboarding_consent_privacy;

  /// No description provided for @onboarding_consent_read_all.
  ///
  /// In en, this message translates to:
  /// **'Read all'**
  String get onboarding_consent_read_all;

  /// No description provided for @onboarding_consent_accept.
  ///
  /// In en, this message translates to:
  /// **'Accept and continue'**
  String get onboarding_consent_accept;

  /// No description provided for @onboarding_consent_decline.
  ///
  /// In en, this message translates to:
  /// **'Decline'**
  String get onboarding_consent_decline;

  /// No description provided for @onboarding_consent_guest_note.
  ///
  /// In en, this message translates to:
  /// **'You can use the map and SOS without an account.'**
  String get onboarding_consent_guest_note;

  /// No description provided for @onboarding_welcome_title.
  ///
  /// In en, this message translates to:
  /// **'The mountains, closer and safer.'**
  String get onboarding_welcome_title;

  /// No description provided for @onboarding_welcome_bullet_1.
  ///
  /// In en, this message translates to:
  /// **'Maps that work offline'**
  String get onboarding_welcome_bullet_1;

  /// No description provided for @onboarding_welcome_bullet_2.
  ///
  /// In en, this message translates to:
  /// **'SOS that works without network'**
  String get onboarding_welcome_bullet_2;

  /// No description provided for @onboarding_welcome_bullet_3.
  ///
  /// In en, this message translates to:
  /// **'Trails you can reach by train'**
  String get onboarding_welcome_bullet_3;

  /// No description provided for @onboarding_welcome_start.
  ///
  /// In en, this message translates to:
  /// **'Get started'**
  String get onboarding_welcome_start;

  /// No description provided for @onboarding_welcome_have_account.
  ///
  /// In en, this message translates to:
  /// **'I already have an account'**
  String get onboarding_welcome_have_account;

  /// Title for the onboarding account step.
  ///
  /// In en, this message translates to:
  /// **'Save your hikes and group'**
  String get onboarding_account_title;

  /// Subtitle for the onboarding account step.
  ///
  /// In en, this message translates to:
  /// **'Access them on any phone and see who is with you on the mountain.'**
  String get onboarding_account_subtitle;

  /// No description provided for @onboarding_account_email.
  ///
  /// In en, this message translates to:
  /// **'Continue with email'**
  String get onboarding_account_email;

  /// No description provided for @onboarding_account_later.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get onboarding_account_later;

  /// No description provided for @onboarding_pace_train_toggle.
  ///
  /// In en, this message translates to:
  /// **'I mostly travel by train'**
  String get onboarding_pace_train_toggle;

  /// No description provided for @onboarding_location_title.
  ///
  /// In en, this message translates to:
  /// **'So we can find you on the map and in case of SOS'**
  String get onboarding_location_title;

  /// No description provided for @onboarding_location_allow.
  ///
  /// In en, this message translates to:
  /// **'Allow location'**
  String get onboarding_location_allow;

  /// No description provided for @onboarding_location_later.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get onboarding_location_later;

  /// No description provided for @onboarding_notifications_title.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get onboarding_notifications_title;

  /// No description provided for @onboarding_notifications_subtitle.
  ///
  /// In en, this message translates to:
  /// **'We send weather alerts, trail warnings, and group messages.'**
  String get onboarding_notifications_subtitle;

  /// No description provided for @onboarding_notifications_allow.
  ///
  /// In en, this message translates to:
  /// **'Allow'**
  String get onboarding_notifications_allow;

  /// No description provided for @onboarding_notifications_later.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get onboarding_notifications_later;

  /// Title for the onboarding emergency contact step.
  ///
  /// In en, this message translates to:
  /// **'Who should we notify if you need help?'**
  String get onboarding_emergency_title;

  /// No description provided for @onboarding_emergency_pick.
  ///
  /// In en, this message translates to:
  /// **'Choose from contacts'**
  String get onboarding_emergency_pick;

  /// Title for the onboarding offline map download step.
  ///
  /// In en, this message translates to:
  /// **'Download the map of the mountain you\'re visiting'**
  String get onboarding_offline_title;

  /// No description provided for @onboarding_offline_wifi_note.
  ///
  /// In en, this message translates to:
  /// **'On Wi-Fi, it takes about a minute.'**
  String get onboarding_offline_wifi_note;

  /// Title for the final onboarding completion step.
  ///
  /// In en, this message translates to:
  /// **'You\'re all set'**
  String get onboarding_done_title;

  /// Subtitle for the final onboarding completion step.
  ///
  /// In en, this message translates to:
  /// **'You can change everything anytime in Me.'**
  String get onboarding_done_subtitle;

  /// No description provided for @onboarding_done_cta.
  ///
  /// In en, this message translates to:
  /// **'Go to map'**
  String get onboarding_done_cta;

  /// No description provided for @settings_replay_onboarding.
  ///
  /// In en, this message translates to:
  /// **'Replay introduction'**
  String get settings_replay_onboarding;

  /// No description provided for @reviews_all_title.
  ///
  /// In en, this message translates to:
  /// **'All reviews'**
  String get reviews_all_title;

  /// No description provided for @reviews_sort_newest.
  ///
  /// In en, this message translates to:
  /// **'Newest'**
  String get reviews_sort_newest;

  /// No description provided for @reviews_sort_helpful.
  ///
  /// In en, this message translates to:
  /// **'Most helpful'**
  String get reviews_sort_helpful;

  /// No description provided for @review_composer_title.
  ///
  /// In en, this message translates to:
  /// **'Review'**
  String get review_composer_title;

  /// No description provided for @review_composer_rating_q.
  ///
  /// In en, this message translates to:
  /// **'How was the hike?'**
  String get review_composer_rating_q;

  /// No description provided for @review_composer_rating_hint.
  ///
  /// In en, this message translates to:
  /// **'Tap a star'**
  String get review_composer_rating_hint;

  /// No description provided for @review_composer_conditions_q.
  ///
  /// In en, this message translates to:
  /// **'How was the trail?'**
  String get review_composer_conditions_q;

  /// No description provided for @review_composer_tip_hint.
  ///
  /// In en, this message translates to:
  /// **'What would you tell friends? E.g. how long it took, where you rested, if there was water.'**
  String get review_composer_tip_hint;

  /// No description provided for @review_composer_publish.
  ///
  /// In en, this message translates to:
  /// **'Publish'**
  String get review_composer_publish;

  /// No description provided for @gallery_filter_recent.
  ///
  /// In en, this message translates to:
  /// **'Recent'**
  String get gallery_filter_recent;

  /// No description provided for @gallery_filter_views.
  ///
  /// In en, this message translates to:
  /// **'Views'**
  String get gallery_filter_views;

  /// No description provided for @gallery_filter_winter.
  ///
  /// In en, this message translates to:
  /// **'Winter'**
  String get gallery_filter_winter;

  /// No description provided for @gallery_filter_trail.
  ///
  /// In en, this message translates to:
  /// **'Trail'**
  String get gallery_filter_trail;

  /// No description provided for @gallery_photos_count.
  ///
  /// In en, this message translates to:
  /// **'Photos · {count}'**
  String gallery_photos_count(int count);

  /// No description provided for @getting_there_title.
  ///
  /// In en, this message translates to:
  /// **'Getting there'**
  String get getting_there_title;

  /// No description provided for @getting_there_by_train.
  ///
  /// In en, this message translates to:
  /// **'By train'**
  String get getting_there_by_train;

  /// No description provided for @getting_there_by_car.
  ///
  /// In en, this message translates to:
  /// **'By car'**
  String get getting_there_by_car;

  /// No description provided for @getting_there_cfr_note.
  ///
  /// In en, this message translates to:
  /// **'Times follow CFR schedule. Check before leaving.'**
  String get getting_there_cfr_note;

  /// No description provided for @getting_there_open_maps.
  ///
  /// In en, this message translates to:
  /// **'Open in Maps'**
  String get getting_there_open_maps;

  /// No description provided for @getting_there_see_all.
  ///
  /// In en, this message translates to:
  /// **'See how to get there'**
  String get getting_there_see_all;

  /// No description provided for @offline_sheet_title.
  ///
  /// In en, this message translates to:
  /// **'Download trail'**
  String get offline_sheet_title;

  /// No description provided for @offline_sheet_subtitle.
  ///
  /// In en, this message translates to:
  /// **'The map works high up too, with no signal.'**
  String get offline_sheet_subtitle;

  /// No description provided for @offline_sheet_radius.
  ///
  /// In en, this message translates to:
  /// **'Trail + 2 km around · {mb} MB'**
  String offline_sheet_radius(int mb);

  /// No description provided for @offline_sheet_downloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading... {pct}%'**
  String offline_sheet_downloading(int pct);

  /// No description provided for @offline_sheet_mb_progress.
  ///
  /// In en, this message translates to:
  /// **'{done} of {total} MB'**
  String offline_sheet_mb_progress(int done, int total);

  /// No description provided for @offline_sheet_mobile_data.
  ///
  /// In en, this message translates to:
  /// **'Works on mobile data too'**
  String get offline_sheet_mobile_data;

  /// No description provided for @offline_sheet_wifi_only.
  ///
  /// In en, this message translates to:
  /// **'Wi-Fi only'**
  String get offline_sheet_wifi_only;

  /// No description provided for @offline_sheet_wifi_wait.
  ///
  /// In en, this message translates to:
  /// **'Wait until on Wi-Fi'**
  String get offline_sheet_wifi_wait;

  /// No description provided for @offline_sheet_stop.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get offline_sheet_stop;

  /// No description provided for @offline_sheet_continue_bg.
  ///
  /// In en, this message translates to:
  /// **'Continue in background'**
  String get offline_sheet_continue_bg;

  /// No description provided for @before_go_progress.
  ///
  /// In en, this message translates to:
  /// **'{done} of {total}'**
  String before_go_progress(int done, int total);

  /// No description provided for @before_go_auto_pill.
  ///
  /// In en, this message translates to:
  /// **'auto'**
  String get before_go_auto_pill;

  /// No description provided for @before_go_water.
  ///
  /// In en, this message translates to:
  /// **'Water 2 litres'**
  String get before_go_water;

  /// No description provided for @before_go_flashlight.
  ///
  /// In en, this message translates to:
  /// **'Flashlight'**
  String get before_go_flashlight;

  /// No description provided for @before_go_battery.
  ///
  /// In en, this message translates to:
  /// **'Battery over 70%'**
  String get before_go_battery;

  /// No description provided for @before_go_map_downloaded.
  ///
  /// In en, this message translates to:
  /// **'Map downloaded'**
  String get before_go_map_downloaded;

  /// No description provided for @before_go_wind_jacket.
  ///
  /// In en, this message translates to:
  /// **'Wind jacket'**
  String get before_go_wind_jacket;

  /// No description provided for @before_go_share_route.
  ///
  /// In en, this message translates to:
  /// **'Share route with someone'**
  String get before_go_share_route;

  /// No description provided for @before_go_note.
  ///
  /// In en, this message translates to:
  /// **'You can start even without all checks.'**
  String get before_go_note;

  /// No description provided for @before_go_start_cta.
  ///
  /// In en, this message translates to:
  /// **'Start trail'**
  String get before_go_start_cta;

  /// Header title of the group hike bottom sheet.
  ///
  /// In en, this message translates to:
  /// **'Hike with group'**
  String get group_sheet_title;

  /// No description provided for @group_sheet_subtitle.
  ///
  /// In en, this message translates to:
  /// **'See each other on the map'**
  String get group_sheet_subtitle;

  /// No description provided for @group_sheet_code_label.
  ///
  /// In en, this message translates to:
  /// **'Group code'**
  String get group_sheet_code_label;

  /// No description provided for @group_sheet_scan_hint.
  ///
  /// In en, this message translates to:
  /// **'Friends scan or enter the code in hiiko'**
  String get group_sheet_scan_hint;

  /// No description provided for @group_sheet_whatsapp.
  ///
  /// In en, this message translates to:
  /// **'Send on WhatsApp'**
  String get group_sheet_whatsapp;

  /// No description provided for @group_sheet_copy_link.
  ///
  /// In en, this message translates to:
  /// **'Copy link'**
  String get group_sheet_copy_link;

  /// No description provided for @group_sheet_members_count.
  ///
  /// In en, this message translates to:
  /// **'In group · {count}'**
  String group_sheet_members_count(int count);

  /// No description provided for @group_sheet_start_cta.
  ///
  /// In en, this message translates to:
  /// **'Let\'s go'**
  String get group_sheet_start_cta;

  /// No description provided for @my_tours_title.
  ///
  /// In en, this message translates to:
  /// **'My tours'**
  String get my_tours_title;

  /// No description provided for @my_tours_period_week.
  ///
  /// In en, this message translates to:
  /// **'Week'**
  String get my_tours_period_week;

  /// No description provided for @my_tours_period_month.
  ///
  /// In en, this message translates to:
  /// **'Month'**
  String get my_tours_period_month;

  /// No description provided for @my_tours_period_year.
  ///
  /// In en, this message translates to:
  /// **'Year'**
  String get my_tours_period_year;

  /// No description provided for @my_tours_stat_distance.
  ///
  /// In en, this message translates to:
  /// **'distance'**
  String get my_tours_stat_distance;

  /// No description provided for @my_tours_stat_ascent.
  ///
  /// In en, this message translates to:
  /// **'ascent'**
  String get my_tours_stat_ascent;

  /// No description provided for @my_tours_stat_time.
  ///
  /// In en, this message translates to:
  /// **'on trail'**
  String get my_tours_stat_time;

  /// No description provided for @my_tours_km_per_month.
  ///
  /// In en, this message translates to:
  /// **'Kilometers per month'**
  String get my_tours_km_per_month;

  /// No description provided for @my_tours_count_in_year.
  ///
  /// In en, this message translates to:
  /// **'{count} tours in {year}'**
  String my_tours_count_in_year(int count, int year);

  /// No description provided for @my_tours_peaks_title.
  ///
  /// In en, this message translates to:
  /// **'My peaks'**
  String get my_tours_peaks_title;

  /// No description provided for @my_tours_see_list.
  ///
  /// In en, this message translates to:
  /// **'See list'**
  String get my_tours_see_list;

  /// No description provided for @my_tours_peaks_empty.
  ///
  /// In en, this message translates to:
  /// **'No peaks recorded yet.'**
  String get my_tours_peaks_empty;

  /// No description provided for @my_tours_empty.
  ///
  /// In en, this message translates to:
  /// **'Recorded or imported tours appear here.'**
  String get my_tours_empty;

  /// No description provided for @settings_section_on_mountain.
  ///
  /// In en, this message translates to:
  /// **'On the mountain'**
  String get settings_section_on_mountain;

  /// No description provided for @settings_section_safety.
  ///
  /// In en, this message translates to:
  /// **'Safety'**
  String get settings_section_safety;

  /// No description provided for @settings_section_help.
  ///
  /// In en, this message translates to:
  /// **'Help'**
  String get settings_section_help;

  /// No description provided for @offline_catalog_error_retry.
  ///
  /// In en, this message translates to:
  /// **'Can\'t load the map list right now. Try again when you have signal.'**
  String get offline_catalog_error_retry;

  /// No description provided for @emergency_contact_sms_intro.
  ///
  /// In en, this message translates to:
  /// **'When you press SOS, we prepare an SMS with your location for them. You send it with one tap.'**
  String get emergency_contact_sms_intro;

  /// No description provided for @emergency_contact_primary_badge.
  ///
  /// In en, this message translates to:
  /// **'primary'**
  String get emergency_contact_primary_badge;

  /// No description provided for @emergency_contact_add.
  ///
  /// In en, this message translates to:
  /// **'Add a contact'**
  String get emergency_contact_add;

  /// No description provided for @emergency_contact_what_they_receive.
  ///
  /// In en, this message translates to:
  /// **'What they receive'**
  String get emergency_contact_what_they_receive;

  /// No description provided for @emergency_contact_sms_prepared.
  ///
  /// In en, this message translates to:
  /// **'Prepared SMS · sent from your number'**
  String get emergency_contact_sms_prepared;

  /// No description provided for @emergency_contact_return_time_toggle.
  ///
  /// In en, this message translates to:
  /// **'Also send my planned return time'**
  String get emergency_contact_return_time_toggle;

  /// No description provided for @emergency_contact_return_time_sub.
  ///
  /// In en, this message translates to:
  /// **'Taken from the tour you started.'**
  String get emergency_contact_return_time_sub;

  /// No description provided for @alert_still_there.
  ///
  /// In en, this message translates to:
  /// **'Still there'**
  String get alert_still_there;

  /// No description provided for @alert_gone.
  ///
  /// In en, this message translates to:
  /// **'Gone'**
  String get alert_gone;

  /// No description provided for @alert_thanks_helped.
  ///
  /// In en, this message translates to:
  /// **'Thanks! You helped {count} hikers behind you.'**
  String alert_thanks_helped(int count);

  /// No description provided for @alert_report_question.
  ///
  /// In en, this message translates to:
  /// **'What did you see?'**
  String get alert_report_question;

  /// No description provided for @alert_report_subtitle.
  ///
  /// In en, this message translates to:
  /// **'You help those coming behind you.'**
  String get alert_report_subtitle;

  /// No description provided for @alert_report_detail_hint.
  ///
  /// In en, this message translates to:
  /// **'Add a detail (optional)'**
  String get alert_report_detail_hint;

  /// No description provided for @alert_report_submit.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get alert_report_submit;

  /// No description provided for @alert_report_offline_note.
  ///
  /// In en, this message translates to:
  /// **'Sends even without signal, once you\'re back online.'**
  String get alert_report_offline_note;

  /// No description provided for @alert_ttl_stays.
  ///
  /// In en, this message translates to:
  /// **'Stays'**
  String get alert_ttl_stays;

  /// No description provided for @alert_on_trail_count.
  ///
  /// In en, this message translates to:
  /// **'{count} alerts on trail'**
  String alert_on_trail_count(int count);

  /// No description provided for @alert_hikers_now.
  ///
  /// In en, this message translates to:
  /// **'{count} hikers on trail now'**
  String alert_hikers_now(int count);

  /// No description provided for @alert_last_30_min.
  ///
  /// In en, this message translates to:
  /// **'last 30 min'**
  String get alert_last_30_min;

  /// No description provided for @alert_now_on_trail_title.
  ///
  /// In en, this message translates to:
  /// **'Now on trail'**
  String get alert_now_on_trail_title;

  /// No description provided for @alert_hikers_half_hour.
  ///
  /// In en, this message translates to:
  /// **'hikers\nin the last half hour'**
  String get alert_hikers_half_hour;

  /// No description provided for @alert_now_pill.
  ///
  /// In en, this message translates to:
  /// **'now'**
  String get alert_now_pill;

  /// No description provided for @alert_when_busy.
  ///
  /// In en, this message translates to:
  /// **'When it\'s busy'**
  String get alert_when_busy;

  /// No description provided for @alert_today.
  ///
  /// In en, this message translates to:
  /// **'today'**
  String get alert_today;

  /// No description provided for @alert_active_title.
  ///
  /// In en, this message translates to:
  /// **'Active alerts'**
  String get alert_active_title;

  /// No description provided for @alert_useful_points.
  ///
  /// In en, this message translates to:
  /// **'Useful points'**
  String get alert_useful_points;

  /// No description provided for @alert_report_something.
  ///
  /// In en, this message translates to:
  /// **'Report something'**
  String get alert_report_something;

  /// No description provided for @alert_ridge_wind_body.
  ///
  /// In en, this message translates to:
  /// **'Gusts of {kmh} km/h after {hour}:00. You are {minutes} min from the ridge.'**
  String alert_ridge_wind_body(int kmh, int hour, int minutes);

  /// No description provided for @alert_ridge_avoid.
  ///
  /// In en, this message translates to:
  /// **'Avoid the ridge'**
  String get alert_ridge_avoid;

  /// No description provided for @alert_ridge_understood.
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get alert_ridge_understood;

  /// No description provided for @alert_freezing_chip.
  ///
  /// In en, this message translates to:
  /// **'Ice on trail · bring crampons'**
  String get alert_freezing_chip;

  /// No description provided for @alert_preview_title.
  ///
  /// In en, this message translates to:
  /// **'H01–H05 Alerts Preview'**
  String get alert_preview_title;

  /// No description provided for @emergency_contact_title.
  ///
  /// In en, this message translates to:
  /// **'Emergency contact'**
  String get emergency_contact_title;

  /// No description provided for @vf45_journal_title.
  ///
  /// In en, this message translates to:
  /// **'Journal'**
  String get vf45_journal_title;

  /// No description provided for @vf45_journal_upcoming.
  ///
  /// In en, this message translates to:
  /// **'Upcoming'**
  String get vf45_journal_upcoming;

  /// No description provided for @vf45_journal_season.
  ///
  /// In en, this message translates to:
  /// **'{year} Season'**
  String vf45_journal_season(int year);

  /// No description provided for @vf45_journal_days.
  ///
  /// In en, this message translates to:
  /// **'days'**
  String get vf45_journal_days;

  /// No description provided for @vf45_journal_on_mountain.
  ///
  /// In en, this message translates to:
  /// **'on mountain'**
  String get vf45_journal_on_mountain;

  /// No description provided for @vf45_journal_walked.
  ///
  /// In en, this message translates to:
  /// **'walked'**
  String get vf45_journal_walked;

  /// No description provided for @vf45_journal_ascent.
  ///
  /// In en, this message translates to:
  /// **'ascent'**
  String get vf45_journal_ascent;

  /// No description provided for @vf45_journal_peaks.
  ///
  /// In en, this message translates to:
  /// **'peaks'**
  String get vf45_journal_peaks;

  /// No description provided for @vf45_journal_in_days.
  ///
  /// In en, this message translates to:
  /// **'in {days} days'**
  String vf45_journal_in_days(int days);

  /// No description provided for @vf45_journal_summary_line.
  ///
  /// In en, this message translates to:
  /// **'↑ {gain} climbed · {days} days on mountain'**
  String vf45_journal_summary_line(String gain, int days);

  /// No description provided for @vf45_nearby_friends_title.
  ///
  /// In en, this message translates to:
  /// **'Nearby friends'**
  String get vf45_nearby_friends_title;

  /// No description provided for @vf45_nearby_friends_count.
  ///
  /// In en, this message translates to:
  /// **'{count} friends on the mountain, near you'**
  String vf45_nearby_friends_count(int count);

  /// No description provided for @vf45_nearby_show_me.
  ///
  /// In en, this message translates to:
  /// **'Show me to nearby friends'**
  String get vf45_nearby_show_me;

  /// No description provided for @vf45_nearby_show_me_sub.
  ///
  /// In en, this message translates to:
  /// **'Only friends who are also on the mountain can see you.'**
  String get vf45_nearby_show_me_sub;

  /// No description provided for @vf45_nearby_watch_record.
  ///
  /// In en, this message translates to:
  /// **'Start recording from watch'**
  String get vf45_nearby_watch_record;

  /// No description provided for @vf45_official_map_title.
  ///
  /// In en, this message translates to:
  /// **'Official map'**
  String get vf45_official_map_title;

  /// No description provided for @vf45_official_map_pinch_hint.
  ///
  /// In en, this message translates to:
  /// **'Pinch with two fingers to zoom'**
  String get vf45_official_map_pinch_hint;

  /// No description provided for @vf45_official_map_caption.
  ///
  /// In en, this message translates to:
  /// **'Salvamont Bucegi Map, 2025 edition'**
  String get vf45_official_map_caption;

  /// No description provided for @vf45_official_map_offline_note.
  ///
  /// In en, this message translates to:
  /// **'Works offline · you are on Valea Cerbului'**
  String get vf45_official_map_offline_note;

  /// No description provided for @vf45_official_map_red_stripe.
  ///
  /// In en, this message translates to:
  /// **'Red stripe'**
  String get vf45_official_map_red_stripe;

  /// No description provided for @vf45_official_map_blue_cross.
  ///
  /// In en, this message translates to:
  /// **'Blue cross'**
  String get vf45_official_map_blue_cross;

  /// No description provided for @vf45_official_map_yellow_triangle.
  ///
  /// In en, this message translates to:
  /// **'Yellow triangle'**
  String get vf45_official_map_yellow_triangle;

  /// No description provided for @vf45_companions_title.
  ///
  /// In en, this message translates to:
  /// **'Who you climbed with'**
  String get vf45_companions_title;

  /// No description provided for @vf45_companions_tag.
  ///
  /// In en, this message translates to:
  /// **'Tag'**
  String get vf45_companions_tag;

  /// No description provided for @vf45_companions_invite.
  ///
  /// In en, this message translates to:
  /// **'Invite'**
  String get vf45_companions_invite;

  /// No description provided for @vf45_companions_how_did.
  ///
  /// In en, this message translates to:
  /// **'How you did'**
  String get vf45_companions_how_did;

  /// No description provided for @vf45_companions_this_month.
  ///
  /// In en, this message translates to:
  /// **'this month'**
  String get vf45_companions_this_month;

  /// No description provided for @vf45_companions_tab_ascent.
  ///
  /// In en, this message translates to:
  /// **'Ascent'**
  String get vf45_companions_tab_ascent;

  /// No description provided for @vf45_companions_tab_time.
  ///
  /// In en, this message translates to:
  /// **'Time'**
  String get vf45_companions_tab_time;

  /// No description provided for @vf45_companions_tab_peaks.
  ///
  /// In en, this message translates to:
  /// **'Peaks'**
  String get vf45_companions_tab_peaks;

  /// No description provided for @vf45_companions_compare.
  ///
  /// In en, this message translates to:
  /// **'Compare hikes'**
  String get vf45_companions_compare;

  /// No description provided for @vf45_companions_done.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get vf45_companions_done;

  /// No description provided for @vf45_snow_day_title.
  ///
  /// In en, this message translates to:
  /// **'Day on snow'**
  String get vf45_snow_day_title;

  /// No description provided for @vf45_snow_day_descents.
  ///
  /// In en, this message translates to:
  /// **'runs'**
  String get vf45_snow_day_descents;

  /// No description provided for @vf45_snow_day_max_speed.
  ///
  /// In en, this message translates to:
  /// **'max speed'**
  String get vf45_snow_day_max_speed;

  /// No description provided for @vf45_snow_day_time.
  ///
  /// In en, this message translates to:
  /// **'time'**
  String get vf45_snow_day_time;

  /// No description provided for @vf45_snow_day_segments.
  ///
  /// In en, this message translates to:
  /// **'Day segments'**
  String get vf45_snow_day_segments;

  /// No description provided for @vf45_snow_day_tap_hint.
  ///
  /// In en, this message translates to:
  /// **'tap ⋯ to fix'**
  String get vf45_snow_day_tap_hint;

  /// No description provided for @vf45_snow_day_split_here.
  ///
  /// In en, this message translates to:
  /// **'Split here'**
  String get vf45_snow_day_split_here;

  /// No description provided for @vf45_snow_day_is_ascent.
  ///
  /// In en, this message translates to:
  /// **'It\'s ascent'**
  String get vf45_snow_day_is_ascent;

  /// No description provided for @vf45_snow_day_is_descent.
  ///
  /// In en, this message translates to:
  /// **'It\'s descent'**
  String get vf45_snow_day_is_descent;

  /// No description provided for @vf45_snow_day_delete_segment.
  ///
  /// In en, this message translates to:
  /// **'Delete segment'**
  String get vf45_snow_day_delete_segment;

  /// No description provided for @vf45_snow_day_save.
  ///
  /// In en, this message translates to:
  /// **'Save day'**
  String get vf45_snow_day_save;

  /// No description provided for @vf45_slopes_subtitle.
  ///
  /// In en, this message translates to:
  /// **'Postăvarul ski slopes'**
  String get vf45_slopes_subtitle;

  /// No description provided for @vf45_slopes_green.
  ///
  /// In en, this message translates to:
  /// **'green'**
  String get vf45_slopes_green;

  /// No description provided for @vf45_slopes_blue.
  ///
  /// In en, this message translates to:
  /// **'blue'**
  String get vf45_slopes_blue;

  /// No description provided for @vf45_slopes_red.
  ///
  /// In en, this message translates to:
  /// **'red'**
  String get vf45_slopes_red;

  /// No description provided for @vf45_slopes_black.
  ///
  /// In en, this message translates to:
  /// **'black'**
  String get vf45_slopes_black;

  /// No description provided for @vf45_slopes_lifts.
  ///
  /// In en, this message translates to:
  /// **'gondola, ski lift'**
  String get vf45_slopes_lifts;

  /// No description provided for @vf45_slopes_no_live.
  ///
  /// In en, this message translates to:
  /// **'map data, no live status'**
  String get vf45_slopes_no_live;

  /// No description provided for @vf45_slopes_length.
  ///
  /// In en, this message translates to:
  /// **'length'**
  String get vf45_slopes_length;

  /// No description provided for @vf45_slopes_drop.
  ///
  /// In en, this message translates to:
  /// **'vertical drop'**
  String get vf45_slopes_drop;

  /// No description provided for @vf45_slopes_start.
  ///
  /// In en, this message translates to:
  /// **'start'**
  String get vf45_slopes_start;

  /// No description provided for @vf45_slopes_open_note.
  ///
  /// In en, this message translates to:
  /// **'We don\'t know if it\'s open today. Ask at the resort.'**
  String get vf45_slopes_open_note;

  /// No description provided for @vf45_slopes_navigate.
  ///
  /// In en, this message translates to:
  /// **'Navigate to start'**
  String get vf45_slopes_navigate;

  /// No description provided for @getting_there_parking_prefix.
  ///
  /// In en, this message translates to:
  /// **'Parking'**
  String get getting_there_parking_prefix;

  /// No description provided for @settings_language_and_units.
  ///
  /// In en, this message translates to:
  /// **'Language and units'**
  String get settings_language_and_units;

  /// No description provided for @emergency_primary_sos_label.
  ///
  /// In en, this message translates to:
  /// **'First contact · notified on SOS'**
  String get emergency_primary_sos_label;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) => <String>[
    'ca',
    'cs',
    'de',
    'en',
    'es',
    'eu',
    'fr',
    'hu',
    'it',
    'nl',
    'no',
    'pl',
    'pt',
    'ro',
    'ru',
    'zh',
  ].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'ca':
      return AppLocalizationsCa();
    case 'cs':
      return AppLocalizationsCs();
    case 'de':
      return AppLocalizationsDe();
    case 'en':
      return AppLocalizationsEn();
    case 'es':
      return AppLocalizationsEs();
    case 'eu':
      return AppLocalizationsEu();
    case 'fr':
      return AppLocalizationsFr();
    case 'hu':
      return AppLocalizationsHu();
    case 'it':
      return AppLocalizationsIt();
    case 'nl':
      return AppLocalizationsNl();
    case 'no':
      return AppLocalizationsNo();
    case 'pl':
      return AppLocalizationsPl();
    case 'pt':
      return AppLocalizationsPt();
    case 'ro':
      return AppLocalizationsRo();
    case 'ru':
      return AppLocalizationsRu();
    case 'zh':
      return AppLocalizationsZh();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
