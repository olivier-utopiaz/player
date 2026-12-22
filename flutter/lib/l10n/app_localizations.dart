import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_fr.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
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

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
    delegate,
    ...GlobalMaterialLocalizations.delegates,
  ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('fr')
  ];

  /// No description provided for @alarmToday.
  ///
  /// In fr, this message translates to:
  /// **'aujourd\'hui à {time}'**
  String alarmToday(Object time);

  /// No description provided for @alarmTomorrow.
  ///
  /// In fr, this message translates to:
  /// **'demain à {time}'**
  String alarmTomorrow(Object time);

  /// No description provided for @alarmWeekday.
  ///
  /// In fr, this message translates to:
  /// **'{day} à {time}'**
  String alarmWeekday(Object day, Object time);

  /// No description provided for @alarm.
  ///
  /// In fr, this message translates to:
  /// **'Réveil'**
  String get alarm;

  /// No description provided for @musicAlarm.
  ///
  /// In fr, this message translates to:
  /// **'Réveil en musique'**
  String get musicAlarm;

  /// No description provided for @nextAlarm.
  ///
  /// In fr, this message translates to:
  /// **'Prochain réveil {when}'**
  String nextAlarm(Object when);

  /// No description provided for @repeat.
  ///
  /// In fr, this message translates to:
  /// **'Répéter'**
  String get repeat;

  /// No description provided for @alarmNoDay.
  ///
  /// In fr, this message translates to:
  /// **'Aucun jour choisi : le réveil sonnera une seule fois.'**
  String get alarmNoDay;

  /// No description provided for @radio.
  ///
  /// In fr, this message translates to:
  /// **'Radio'**
  String get radio;

  /// No description provided for @gradualVolume.
  ///
  /// In fr, this message translates to:
  /// **'Volume progressif'**
  String get gradualVolume;

  /// No description provided for @alarmHelp.
  ///
  /// In fr, this message translates to:
  /// **'Laisse Player ouvert (ou en arrière‑plan) pour qu\'il puisse sonner, et branche ton appareil la nuit. Le volume du réveil suit celui de ton appareil : vérifie‑le avant de dormir.'**
  String get alarmHelp;

  /// No description provided for @albums.
  ///
  /// In fr, this message translates to:
  /// **'Albums'**
  String get albums;

  /// No description provided for @addMusicFolder.
  ///
  /// In fr, this message translates to:
  /// **'Ajoute ton dossier de musique'**
  String get addMusicFolder;

  /// No description provided for @addMusicFolderHelpWindows.
  ///
  /// In fr, this message translates to:
  /// **'Choisis le dossier où sont rangés tes albums, par style, artiste puis album : sur l\'ordinateur, sur un disque, ou un dossier synchronisé par OneDrive, Google Drive, iCloud ou Dropbox. Ton Nextcloud peut aussi être lu en direct, sans rien télécharger.'**
  String get addMusicFolderHelpWindows;

  /// No description provided for @addMusicFolderHelpLinux.
  ///
  /// In fr, this message translates to:
  /// **'Choisis le dossier où sont rangés tes albums, par style, artiste puis album : sur l\'ordinateur, sur un disque, ou un dossier synchronisé (client Nextcloud, rclone, Insync…). Ton Nextcloud peut aussi être lu en direct, sans rien télécharger.'**
  String get addMusicFolderHelpLinux;

  /// No description provided for @addMusicFolderHelpAndroid.
  ///
  /// In fr, this message translates to:
  /// **'Choisis le dossier du téléphone ou de la carte SD où sont rangés tes albums, par style, artiste puis album. Ton Nextcloud peut aussi être lu en direct, sans rien télécharger.'**
  String get addMusicFolderHelpAndroid;

  /// No description provided for @otherCloudsQuestion.
  ///
  /// In fr, this message translates to:
  /// **'Et OneDrive, Google Drive… ?'**
  String get otherCloudsQuestion;

  /// No description provided for @chooseFolder.
  ///
  /// In fr, this message translates to:
  /// **'Choisir un dossier'**
  String get chooseFolder;

  /// No description provided for @connectNextcloud.
  ///
  /// In fr, this message translates to:
  /// **'Connecter Nextcloud'**
  String get connectNextcloud;

  /// No description provided for @addFolder.
  ///
  /// In fr, this message translates to:
  /// **'Ajouter un dossier'**
  String get addFolder;

  /// No description provided for @addNextcloud.
  ///
  /// In fr, this message translates to:
  /// **'Ajouter Nextcloud'**
  String get addNextcloud;

  /// No description provided for @musicSources.
  ///
  /// In fr, this message translates to:
  /// **'Sources de musique'**
  String get musicSources;

  /// No description provided for @musicSourcesSubtitle.
  ///
  /// In fr, this message translates to:
  /// **'Dossiers, Nextcloud, Bandcamp ou Subsonic, autres clouds'**
  String get musicSourcesSubtitle;

  /// No description provided for @musicSourcesHelp.
  ///
  /// In fr, this message translates to:
  /// **'Tout ce que Player lit dans l\'onglet Albums. Ajoute autant de sources que tu veux.'**
  String get musicSourcesHelp;

  /// No description provided for @sourcesPhoneFolders.
  ///
  /// In fr, this message translates to:
  /// **'Dossiers du téléphone'**
  String get sourcesPhoneFolders;

  /// No description provided for @sourcesComputerFolders.
  ///
  /// In fr, this message translates to:
  /// **'Dossiers de l\'ordinateur'**
  String get sourcesComputerFolders;

  /// No description provided for @sourcesNoFolder.
  ///
  /// In fr, this message translates to:
  /// **'Aucun dossier pour l\'instant.'**
  String get sourcesNoFolder;

  /// No description provided for @sourcesNextcloud.
  ///
  /// In fr, this message translates to:
  /// **'Nextcloud, lu en direct'**
  String get sourcesNextcloud;

  /// No description provided for @sourcesNoNextcloud.
  ///
  /// In fr, this message translates to:
  /// **'Pas encore connecté. Player lit tes albums sur ton Nextcloud sans les télécharger.'**
  String get sourcesNoNextcloud;

  /// No description provided for @sourcesOtherClouds.
  ///
  /// In fr, this message translates to:
  /// **'OneDrive, Google Drive et les autres'**
  String get sourcesOtherClouds;

  /// No description provided for @cloudHelpWindows.
  ///
  /// In fr, this message translates to:
  /// **'Installe l\'application de ton service sur l\'ordinateur (OneDrive, Google Drive pour ordinateur, iCloud pour Windows, Dropbox, kDrive…) : elle crée un dossier synchronisé. Choisis ensuite ce dossier avec « Ajouter un dossier ». Garde ta musique disponible hors connexion pour qu\'elle démarre sans attendre.'**
  String get cloudHelpWindows;

  /// No description provided for @cloudHelpLinux.
  ///
  /// In fr, this message translates to:
  /// **'OneDrive et Google Drive n\'ont pas d\'application officielle pour Linux. Synchronise ta musique dans un dossier avec un outil comme rclone ou Insync, puis choisis ce dossier avec « Ajouter un dossier ». Pour Nextcloud, le plus simple est de le connecter directement ci-dessus.'**
  String get cloudHelpLinux;

  /// No description provided for @cloudHelpAndroid.
  ///
  /// In fr, this message translates to:
  /// **'Sur Android, Player ne peut ouvrir que les dossiers du téléphone ou de la carte SD. Les applis Google Drive et OneDrive ne créent pas de dossier sur le téléphone : copie d\'abord ta musique dans le téléphone, ou synchronise-la avec une appli comme FolderSync ou Autosync, puis choisis ce dossier avec « Ajouter un dossier ». Pour Nextcloud, pas besoin : connecte-le directement ci-dessus.'**
  String get cloudHelpAndroid;

  /// No description provided for @emptyFolder.
  ///
  /// In fr, this message translates to:
  /// **'Ce dossier ne contient ni morceaux ni sous-dossiers.'**
  String get emptyFolder;

  /// No description provided for @changeCover.
  ///
  /// In fr, this message translates to:
  /// **'Changer la pochette'**
  String get changeCover;

  /// No description provided for @trackCount.
  ///
  /// In fr, this message translates to:
  /// **'{count, plural, one{{count} titre} other{{count} titres}}'**
  String trackCount(int count);

  /// No description provided for @listenedFor.
  ///
  /// In fr, this message translates to:
  /// **'Écouté {time}'**
  String listenedFor(Object time);

  /// No description provided for @nowPlaying.
  ///
  /// In fr, this message translates to:
  /// **'En cours'**
  String get nowPlaying;

  /// No description provided for @play.
  ///
  /// In fr, this message translates to:
  /// **'Lecture'**
  String get play;

  /// No description provided for @shuffle.
  ///
  /// In fr, this message translates to:
  /// **'Aléatoire'**
  String get shuffle;

  /// No description provided for @listAnd.
  ///
  /// In fr, this message translates to:
  /// **'{first} et {last}'**
  String listAnd(Object first, Object last);

  /// No description provided for @lossless.
  ///
  /// In fr, this message translates to:
  /// **' · sans perte'**
  String get lossless;

  /// No description provided for @remove.
  ///
  /// In fr, this message translates to:
  /// **'Retirer'**
  String get remove;

  /// No description provided for @removeFolderHelp.
  ///
  /// In fr, this message translates to:
  /// **'Retirer un dossier ne supprime aucun fichier : Player arrête simplement de le lire.'**
  String get removeFolderHelp;

  /// No description provided for @removeFolder.
  ///
  /// In fr, this message translates to:
  /// **'Retirer un dossier…'**
  String get removeFolder;

  /// No description provided for @removeFolderQuestion.
  ///
  /// In fr, this message translates to:
  /// **'Retirer « {name} » ?'**
  String removeFolderQuestion(String name);

  /// No description provided for @chapters.
  ///
  /// In fr, this message translates to:
  /// **'Chapitres'**
  String get chapters;

  /// No description provided for @chapterN.
  ///
  /// In fr, this message translates to:
  /// **'Chapitre {number}'**
  String chapterN(Object number);

  /// No description provided for @musicPermissionDenied.
  ///
  /// In fr, this message translates to:
  /// **'Player n\'a pas l\'autorisation de lire ta musique. Autorise‑la dans les réglages d\'Android.'**
  String get musicPermissionDenied;

  /// No description provided for @chooseMusicFolder.
  ///
  /// In fr, this message translates to:
  /// **'Choisis ton dossier de musique'**
  String get chooseMusicFolder;

  /// No description provided for @radios.
  ///
  /// In fr, this message translates to:
  /// **'Radios'**
  String get radios;

  /// No description provided for @podcasts.
  ///
  /// In fr, this message translates to:
  /// **'Podcasts'**
  String get podcasts;

  /// No description provided for @forYou.
  ///
  /// In fr, this message translates to:
  /// **'Mes écoutes'**
  String get forYou;

  /// No description provided for @settings.
  ///
  /// In fr, this message translates to:
  /// **'Réglages'**
  String get settings;

  /// No description provided for @recordings.
  ///
  /// In fr, this message translates to:
  /// **'Enregistrements'**
  String get recordings;

  /// No description provided for @recordingInProgress.
  ///
  /// In fr, this message translates to:
  /// **'Enregistrement en cours'**
  String get recordingInProgress;

  /// No description provided for @recordOrSchedule.
  ///
  /// In fr, this message translates to:
  /// **'Enregistre ou programme une émission'**
  String get recordOrSchedule;

  /// No description provided for @showCount.
  ///
  /// In fr, this message translates to:
  /// **'{count, plural, one{{count} émission} other{{count} émissions}}'**
  String showCount(int count);

  /// No description provided for @heardOnRadio.
  ///
  /// In fr, this message translates to:
  /// **'Entendu à la radio'**
  String get heardOnRadio;

  /// No description provided for @heardOnRadioHelp.
  ///
  /// In fr, this message translates to:
  /// **'Les morceaux qui passent sur tes radios s\'inscrivent ici, avec l\'heure et la station. Un geste suffit pour les retrouver dans Spotify ou Apple Music.'**
  String get heardOnRadioHelp;

  /// No description provided for @followedArtists.
  ///
  /// In fr, this message translates to:
  /// **'Artistes suivis'**
  String get followedArtists;

  /// No description provided for @manage.
  ///
  /// In fr, this message translates to:
  /// **'Gérer'**
  String get manage;

  /// No description provided for @followedArtistsHelp.
  ///
  /// In fr, this message translates to:
  /// **'Touche un titre du journal puis « Suivre l\'artiste » : Player te prévient quand il passe sur une de tes radios favorites de Radio France (FIP, Inter, Mouv\'…), tant que l\'app est ouverte.'**
  String get followedArtistsHelp;

  /// No description provided for @seeAll.
  ///
  /// In fr, this message translates to:
  /// **'Tout voir'**
  String get seeAll;

  /// No description provided for @yourYear.
  ///
  /// In fr, this message translates to:
  /// **'TON ANNÉE {year}'**
  String yourYear(Object year);

  /// No description provided for @yourTurn.
  ///
  /// In fr, this message translates to:
  /// **'À toi de jouer'**
  String get yourTurn;

  /// No description provided for @listeningTimeHere.
  ///
  /// In fr, this message translates to:
  /// **'Ton temps d\'écoute s\'affichera ici.'**
  String get listeningTimeHere;

  /// No description provided for @listeningOverDays.
  ///
  /// In fr, this message translates to:
  /// **'{count, plural, one{d\'écoute, sur {count} jour} other{d\'écoute, sur {count} jours}}'**
  String listeningOverDays(int count);

  /// No description provided for @openInSpotify.
  ///
  /// In fr, this message translates to:
  /// **'Ouvrir dans Spotify'**
  String get openInSpotify;

  /// No description provided for @openInAppleMusic.
  ///
  /// In fr, this message translates to:
  /// **'Ouvrir dans Apple Music'**
  String get openInAppleMusic;

  /// No description provided for @unfollowArtist.
  ///
  /// In fr, this message translates to:
  /// **'Ne plus suivre {artist}'**
  String unfollowArtist(Object artist);

  /// No description provided for @followArtist.
  ///
  /// In fr, this message translates to:
  /// **'Suivre {artist}'**
  String followArtist(Object artist);

  /// No description provided for @listenTo.
  ///
  /// In fr, this message translates to:
  /// **'Écouter {name}'**
  String listenTo(Object name);

  /// No description provided for @copy.
  ///
  /// In fr, this message translates to:
  /// **'Copier'**
  String get copy;

  /// No description provided for @heardOnShare.
  ///
  /// In fr, this message translates to:
  /// **'« {title} » de {artist}, entendu sur {station}'**
  String heardOnShare(Object title, Object artist, Object station);

  /// No description provided for @removeFromLog.
  ///
  /// In fr, this message translates to:
  /// **'Retirer du journal'**
  String get removeFromLog;

  /// No description provided for @today.
  ///
  /// In fr, this message translates to:
  /// **'Aujourd\'hui'**
  String get today;

  /// No description provided for @yesterday.
  ///
  /// In fr, this message translates to:
  /// **'Hier'**
  String get yesterday;

  /// No description provided for @log.
  ///
  /// In fr, this message translates to:
  /// **'Journal'**
  String get log;

  /// No description provided for @clearLogQuestion.
  ///
  /// In fr, this message translates to:
  /// **'Effacer tout le journal ?'**
  String get clearLogQuestion;

  /// No description provided for @cancel.
  ///
  /// In fr, this message translates to:
  /// **'Annuler'**
  String get cancel;

  /// No description provided for @clear.
  ///
  /// In fr, this message translates to:
  /// **'Effacer'**
  String get clear;

  /// No description provided for @clearLog.
  ///
  /// In fr, this message translates to:
  /// **'Effacer le journal'**
  String get clearLog;

  /// No description provided for @searchLogHint.
  ///
  /// In fr, this message translates to:
  /// **'Artiste, titre ou radio'**
  String get searchLogHint;

  /// No description provided for @emptyLog.
  ///
  /// In fr, this message translates to:
  /// **'Journal vide'**
  String get emptyLog;

  /// No description provided for @emptyLogHelp.
  ///
  /// In fr, this message translates to:
  /// **'Écoute une radio : ses morceaux s\'inscriront ici.'**
  String get emptyLogHelp;

  /// No description provided for @notHeardYet.
  ///
  /// In fr, this message translates to:
  /// **'Pas encore entendu'**
  String get notHeardYet;

  /// No description provided for @playCount.
  ///
  /// In fr, this message translates to:
  /// **'{count, plural, one{{count} passage} other{{count} passages}}'**
  String playCount(int count);

  /// No description provided for @unfollow.
  ///
  /// In fr, this message translates to:
  /// **'Ne plus suivre'**
  String get unfollow;

  /// No description provided for @followWatchHelp.
  ///
  /// In fr, this message translates to:
  /// **'Player surveille tes radios favorites de Radio France toutes les 90 secondes, tant qu\'il est ouvert. Pour les autres radios, l\'artiste est repéré quand tu les écoutes.'**
  String get followWatchHelp;

  /// No description provided for @yourListening.
  ///
  /// In fr, this message translates to:
  /// **'Ton écoute'**
  String get yourListening;

  /// No description provided for @artists.
  ///
  /// In fr, this message translates to:
  /// **'Artistes'**
  String get artists;

  /// No description provided for @statsPrivate.
  ///
  /// In fr, this message translates to:
  /// **'Ces chiffres restent sur ton appareil : Player ne les envoie nulle part.'**
  String get statsPrivate;

  /// No description provided for @morningAlbumCard.
  ///
  /// In fr, this message translates to:
  /// **'☀️ Album du matin · prépare ton post Threads'**
  String get morningAlbumCard;

  /// No description provided for @morningIntroDefault.
  ///
  /// In fr, this message translates to:
  /// **'Bonjour, bonjour les amis Threads ☀️'**
  String get morningIntroDefault;

  /// No description provided for @morningAlbumLine.
  ///
  /// In fr, this message translates to:
  /// **'L\'album de ce matin : « {title} » de {artist}{year}.'**
  String morningAlbumLine(Object title, Object artist, Object year);

  /// No description provided for @yourMorningGreeting.
  ///
  /// In fr, this message translates to:
  /// **'Ta formule du matin'**
  String get yourMorningGreeting;

  /// No description provided for @save.
  ///
  /// In fr, this message translates to:
  /// **'Enregistrer'**
  String get save;

  /// No description provided for @morningAlbum.
  ///
  /// In fr, this message translates to:
  /// **'Album du matin'**
  String get morningAlbum;

  /// No description provided for @editGreeting.
  ///
  /// In fr, this message translates to:
  /// **'Modifier la formule d\'accueil'**
  String get editGreeting;

  /// No description provided for @morningAlbumPoster.
  ///
  /// In fr, this message translates to:
  /// **'☀️  ALBUM DU MATIN'**
  String get morningAlbumPoster;

  /// No description provided for @yourPost.
  ///
  /// In fr, this message translates to:
  /// **'Ton post'**
  String get yourPost;

  /// No description provided for @characterCount.
  ///
  /// In fr, this message translates to:
  /// **'{count} / 500 caractères'**
  String characterCount(Object count);

  /// No description provided for @postOnThreads.
  ///
  /// In fr, this message translates to:
  /// **'Publier sur Threads'**
  String get postOnThreads;

  /// No description provided for @textCopied.
  ///
  /// In fr, this message translates to:
  /// **'Texte copié.'**
  String get textCopied;

  /// No description provided for @copyText.
  ///
  /// In fr, this message translates to:
  /// **'Copier le texte'**
  String get copyText;

  /// No description provided for @postHelp.
  ///
  /// In fr, this message translates to:
  /// **'« Publier » ouvre Threads avec le texte prêt.'**
  String get postHelp;

  /// No description provided for @episodeToday.
  ///
  /// In fr, this message translates to:
  /// **'AUJOURD\'HUI'**
  String get episodeToday;

  /// No description provided for @episodeYesterday.
  ///
  /// In fr, this message translates to:
  /// **'HIER'**
  String get episodeYesterday;

  /// No description provided for @episodeDaysAgo.
  ///
  /// In fr, this message translates to:
  /// **'IL Y A {count} JOURS'**
  String episodeDaysAgo(int count);

  /// No description provided for @episode.
  ///
  /// In fr, this message translates to:
  /// **'Épisode'**
  String get episode;

  /// No description provided for @creditTrack.
  ///
  /// In fr, this message translates to:
  /// **'Titre {number}'**
  String creditTrack(Object number);

  /// No description provided for @creditTrackCount.
  ///
  /// In fr, this message translates to:
  /// **'{count} titres'**
  String creditTrackCount(int count);

  /// No description provided for @creditTracks.
  ///
  /// In fr, this message translates to:
  /// **'Titres {list} et {last}'**
  String creditTracks(Object list, Object last);

  /// No description provided for @creditGroupProduction.
  ///
  /// In fr, this message translates to:
  /// **'Production'**
  String get creditGroupProduction;

  /// No description provided for @creditGroupWriting.
  ///
  /// In fr, this message translates to:
  /// **'Écriture'**
  String get creditGroupWriting;

  /// No description provided for @creditGroupMusicians.
  ///
  /// In fr, this message translates to:
  /// **'Musiciens'**
  String get creditGroupMusicians;

  /// No description provided for @creditGroupSound.
  ///
  /// In fr, this message translates to:
  /// **'Son'**
  String get creditGroupSound;

  /// No description provided for @creditGroupArtwork.
  ///
  /// In fr, this message translates to:
  /// **'Pochette'**
  String get creditGroupArtwork;

  /// No description provided for @creditAssistant.
  ///
  /// In fr, this message translates to:
  /// **'Assistant {role}'**
  String creditAssistant(Object role);

  /// No description provided for @creditCo.
  ///
  /// In fr, this message translates to:
  /// **'Co‑{role}'**
  String creditCo(Object role);

  /// No description provided for @creditProduction.
  ///
  /// In fr, this message translates to:
  /// **'Production'**
  String get creditProduction;

  /// No description provided for @creditExecutiveProduction.
  ///
  /// In fr, this message translates to:
  /// **'Production exécutive'**
  String get creditExecutiveProduction;

  /// No description provided for @creditEngineer.
  ///
  /// In fr, this message translates to:
  /// **'Ingénieur du son'**
  String get creditEngineer;

  /// No description provided for @creditRecording.
  ///
  /// In fr, this message translates to:
  /// **'Enregistrement'**
  String get creditRecording;

  /// No description provided for @creditMix.
  ///
  /// In fr, this message translates to:
  /// **'Mixage'**
  String get creditMix;

  /// No description provided for @creditMastering.
  ///
  /// In fr, this message translates to:
  /// **'Mastering'**
  String get creditMastering;

  /// No description provided for @creditAudio.
  ///
  /// In fr, this message translates to:
  /// **'Ingénieur audio'**
  String get creditAudio;

  /// No description provided for @creditProgramming.
  ///
  /// In fr, this message translates to:
  /// **'Programmation'**
  String get creditProgramming;

  /// No description provided for @creditInstruments.
  ///
  /// In fr, this message translates to:
  /// **'Instruments'**
  String get creditInstruments;

  /// No description provided for @creditVocals.
  ///
  /// In fr, this message translates to:
  /// **'Voix'**
  String get creditVocals;

  /// No description provided for @creditPerformer.
  ///
  /// In fr, this message translates to:
  /// **'Interprète'**
  String get creditPerformer;

  /// No description provided for @creditOrchestra.
  ///
  /// In fr, this message translates to:
  /// **'Orchestre'**
  String get creditOrchestra;

  /// No description provided for @creditConductor.
  ///
  /// In fr, this message translates to:
  /// **'Direction'**
  String get creditConductor;

  /// No description provided for @creditComposer.
  ///
  /// In fr, this message translates to:
  /// **'Composition'**
  String get creditComposer;

  /// No description provided for @creditLyricist.
  ///
  /// In fr, this message translates to:
  /// **'Paroles'**
  String get creditLyricist;

  /// No description provided for @creditWriter.
  ///
  /// In fr, this message translates to:
  /// **'Écriture'**
  String get creditWriter;

  /// No description provided for @creditArranger.
  ///
  /// In fr, this message translates to:
  /// **'Arrangements'**
  String get creditArranger;

  /// No description provided for @creditOrchestrator.
  ///
  /// In fr, this message translates to:
  /// **'Orchestration'**
  String get creditOrchestrator;

  /// No description provided for @creditArtDirection.
  ///
  /// In fr, this message translates to:
  /// **'Direction artistique'**
  String get creditArtDirection;

  /// No description provided for @creditDesign.
  ///
  /// In fr, this message translates to:
  /// **'Design'**
  String get creditDesign;

  /// No description provided for @creditPhotography.
  ///
  /// In fr, this message translates to:
  /// **'Photographie'**
  String get creditPhotography;

  /// No description provided for @creditIllustration.
  ///
  /// In fr, this message translates to:
  /// **'Illustration'**
  String get creditIllustration;

  /// No description provided for @credits.
  ///
  /// In fr, this message translates to:
  /// **'Crédits'**
  String get credits;

  /// No description provided for @searchingCredits.
  ///
  /// In fr, this message translates to:
  /// **'Recherche de la date de sortie et des crédits…'**
  String get searchingCredits;

  /// No description provided for @release.
  ///
  /// In fr, this message translates to:
  /// **'Sortie'**
  String get release;

  /// No description provided for @label.
  ///
  /// In fr, this message translates to:
  /// **'Label'**
  String get label;

  /// No description provided for @albumNotFoundMb.
  ///
  /// In fr, this message translates to:
  /// **'Album introuvable dans MusicBrainz. Vérifie le nom du dossier (Artiste › Album).'**
  String get albumNotFoundMb;

  /// No description provided for @noCreditsYet.
  ///
  /// In fr, this message translates to:
  /// **'Pas encore de crédits détaillés pour cet album dans MusicBrainz. La base est collaborative : tu peux les y ajouter.'**
  String get noCreditsYet;

  /// No description provided for @seeAllCredits.
  ///
  /// In fr, this message translates to:
  /// **'Voir les {count} crédits'**
  String seeAllCredits(int count);

  /// No description provided for @seeOnMusicBrainz.
  ///
  /// In fr, this message translates to:
  /// **'Voir sur MusicBrainz'**
  String get seeOnMusicBrainz;

  /// No description provided for @coverSaveFailed.
  ///
  /// In fr, this message translates to:
  /// **'Impossible d\'enregistrer cette pochette. Vérifie ta connexion.'**
  String get coverSaveFailed;

  /// No description provided for @chooseCover.
  ///
  /// In fr, this message translates to:
  /// **'Choisir la pochette'**
  String get chooseCover;

  /// No description provided for @artistAndAlbum.
  ///
  /// In fr, this message translates to:
  /// **'Artiste et album'**
  String get artistAndAlbum;

  /// No description provided for @saveInAlbumFolder.
  ///
  /// In fr, this message translates to:
  /// **'Enregistrer dans le dossier de l\'album'**
  String get saveInAlbumFolder;

  /// No description provided for @saveInAlbumFolderHelp.
  ///
  /// In fr, this message translates to:
  /// **'Ajoute cover.jpg : tes autres lecteurs en profitent.'**
  String get saveInAlbumFolderHelp;

  /// No description provided for @noCoverFound.
  ///
  /// In fr, this message translates to:
  /// **'Aucune pochette trouvée. Essaie une autre recherche.'**
  String get noCoverFound;

  /// No description provided for @imageUnusable.
  ///
  /// In fr, this message translates to:
  /// **'Cette image n\'a pas pu être utilisée. Choisis un JPEG ou un PNG.'**
  String get imageUnusable;

  /// No description provided for @coverChosenForPlayer.
  ///
  /// In fr, this message translates to:
  /// **'Pochette choisie pour Player'**
  String get coverChosenForPlayer;

  /// No description provided for @coverFromFeed.
  ///
  /// In fr, this message translates to:
  /// **'Pochette du flux RSS'**
  String get coverFromFeed;

  /// No description provided for @podcastName.
  ///
  /// In fr, this message translates to:
  /// **'Nom du podcast'**
  String get podcastName;

  /// No description provided for @imageFromDevice.
  ///
  /// In fr, this message translates to:
  /// **'Image de l\'appareil'**
  String get imageFromDevice;

  /// No description provided for @imageFromFeed.
  ///
  /// In fr, this message translates to:
  /// **'Image du flux'**
  String get imageFromFeed;

  /// No description provided for @noImageFound.
  ///
  /// In fr, this message translates to:
  /// **'Aucune image trouvée. Essaie une autre recherche.'**
  String get noImageFound;

  /// No description provided for @ncNoServer.
  ///
  /// In fr, this message translates to:
  /// **'Aucun serveur Nextcloud ne répond à cette adresse. Vérifie‑la (par exemple cloud.exemple.fr).'**
  String get ncNoServer;

  /// No description provided for @ncTimeout.
  ///
  /// In fr, this message translates to:
  /// **'La connexion n\'a pas été validée à temps. Recommence.'**
  String get ncTimeout;

  /// No description provided for @ncValidate.
  ///
  /// In fr, this message translates to:
  /// **'Valide la connexion dans ton navigateur'**
  String get ncValidate;

  /// No description provided for @ncValidateHelp.
  ///
  /// In fr, this message translates to:
  /// **'Connecte‑toi à Nextcloud, touche « Autoriser l\'accès », puis reviens dans Player.'**
  String get ncValidateHelp;

  /// No description provided for @ncTitle.
  ///
  /// In fr, this message translates to:
  /// **'Écoute ta musique en direct'**
  String get ncTitle;

  /// No description provided for @ncHelp.
  ///
  /// In fr, this message translates to:
  /// **'Player lit tes albums sur ton Nextcloud sans les télécharger avant. Tu te connectes dans ton navigateur : Player ne voit jamais ton mot de passe.'**
  String get ncHelp;

  /// No description provided for @ncServerHint.
  ///
  /// In fr, this message translates to:
  /// **'cloud.exemple.fr'**
  String get ncServerHint;

  /// No description provided for @continueButton.
  ///
  /// In fr, this message translates to:
  /// **'Continuer'**
  String get continueButton;

  /// No description provided for @chooseNamed.
  ///
  /// In fr, this message translates to:
  /// **'Choisir « {name} »'**
  String chooseNamed(Object name);

  /// No description provided for @ncFolderHelp.
  ///
  /// In fr, this message translates to:
  /// **'Le dossier qui contient tes styles, artistes ou albums'**
  String get ncFolderHelp;

  /// No description provided for @open.
  ///
  /// In fr, this message translates to:
  /// **'Ouvrir'**
  String get open;

  /// No description provided for @alertsChannel.
  ///
  /// In fr, this message translates to:
  /// **'Alertes'**
  String get alertsChannel;

  /// No description provided for @alertsChannelHelp.
  ///
  /// In fr, this message translates to:
  /// **'Artistes suivis, nouveaux épisodes, enregistrements'**
  String get alertsChannelHelp;

  /// No description provided for @artistOnStation.
  ///
  /// In fr, this message translates to:
  /// **'{artist} passe sur {station}'**
  String artistOnStation(Object artist, Object station);

  /// No description provided for @artistOnStationBody.
  ///
  /// In fr, this message translates to:
  /// **'« {title} ». Touche pour écouter.'**
  String artistOnStationBody(Object title);

  /// No description provided for @playback.
  ///
  /// In fr, this message translates to:
  /// **'Lecture'**
  String get playback;

  /// No description provided for @chooseSomething.
  ///
  /// In fr, this message translates to:
  /// **'Choisis une radio, un album ou un podcast pour commencer.'**
  String get chooseSomething;

  /// No description provided for @minimizeEsc.
  ///
  /// In fr, this message translates to:
  /// **'Réduire (Échap)'**
  String get minimizeEsc;

  /// No description provided for @removeFromFavorites.
  ///
  /// In fr, this message translates to:
  /// **'Retirer des favoris'**
  String get removeFromFavorites;

  /// No description provided for @addToFavorites.
  ///
  /// In fr, this message translates to:
  /// **'Ajouter aux favoris'**
  String get addToFavorites;

  /// No description provided for @moreOptions.
  ///
  /// In fr, this message translates to:
  /// **'Plus d\'options'**
  String get moreOptions;

  /// No description provided for @addToMyRadios.
  ///
  /// In fr, this message translates to:
  /// **'Ajouter à mes radios'**
  String get addToMyRadios;

  /// No description provided for @episodeNotes.
  ///
  /// In fr, this message translates to:
  /// **'Notes de l\'épisode'**
  String get episodeNotes;

  /// No description provided for @markAsPlayed.
  ///
  /// In fr, this message translates to:
  /// **'Marquer comme écouté'**
  String get markAsPlayed;

  /// No description provided for @morningAlbumMenu.
  ///
  /// In fr, this message translates to:
  /// **'☀️ Album du matin'**
  String get morningAlbumMenu;

  /// No description provided for @stopRecording.
  ///
  /// In fr, this message translates to:
  /// **'Arrêter l\'enregistrement'**
  String get stopRecording;

  /// No description provided for @recordOneHour.
  ///
  /// In fr, this message translates to:
  /// **'Enregistrer 1 heure'**
  String get recordOneHour;

  /// No description provided for @record.
  ///
  /// In fr, this message translates to:
  /// **'Enregistrer'**
  String get record;

  /// No description provided for @back15.
  ///
  /// In fr, this message translates to:
  /// **'Reculer de 15 secondes'**
  String get back15;

  /// No description provided for @previous.
  ///
  /// In fr, this message translates to:
  /// **'Précédent'**
  String get previous;

  /// No description provided for @pause.
  ///
  /// In fr, this message translates to:
  /// **'Pause'**
  String get pause;

  /// No description provided for @listen.
  ///
  /// In fr, this message translates to:
  /// **'Écouter'**
  String get listen;

  /// No description provided for @forward30.
  ///
  /// In fr, this message translates to:
  /// **'Avancer de 30 secondes'**
  String get forward30;

  /// No description provided for @next.
  ///
  /// In fr, this message translates to:
  /// **'Suivant'**
  String get next;

  /// No description provided for @speedAndEffects.
  ///
  /// In fr, this message translates to:
  /// **'Vitesse et effets'**
  String get speedAndEffects;

  /// No description provided for @speed.
  ///
  /// In fr, this message translates to:
  /// **'Vitesse'**
  String get speed;

  /// No description provided for @sleepTimer.
  ///
  /// In fr, this message translates to:
  /// **'Minuteur'**
  String get sleepTimer;

  /// No description provided for @upNext.
  ///
  /// In fr, this message translates to:
  /// **'À suivre'**
  String get upNext;

  /// No description provided for @skipSilence.
  ///
  /// In fr, this message translates to:
  /// **'Raccourcir les silences'**
  String get skipSilence;

  /// No description provided for @voiceBoost.
  ///
  /// In fr, this message translates to:
  /// **'Voix renforcée'**
  String get voiceBoost;

  /// No description provided for @turnOffTimer.
  ///
  /// In fr, this message translates to:
  /// **'Désactiver le minuteur'**
  String get turnOffTimer;

  /// No description provided for @endOfEpisode.
  ///
  /// In fr, this message translates to:
  /// **'À la fin de l\'épisode'**
  String get endOfEpisode;

  /// No description provided for @endOfTrack.
  ///
  /// In fr, this message translates to:
  /// **'À la fin du morceau'**
  String get endOfTrack;

  /// No description provided for @inMinutes.
  ///
  /// In fr, this message translates to:
  /// **'Dans {count} minutes'**
  String inMinutes(int count);

  /// No description provided for @timerEnd.
  ///
  /// In fr, this message translates to:
  /// **'Fin'**
  String get timerEnd;

  /// No description provided for @recBadge.
  ///
  /// In fr, this message translates to:
  /// **'ENR'**
  String get recBadge;

  /// No description provided for @liveBadge.
  ///
  /// In fr, this message translates to:
  /// **'EN DIRECT'**
  String get liveBadge;

  /// No description provided for @chapter.
  ///
  /// In fr, this message translates to:
  /// **'Chapitre'**
  String get chapter;

  /// No description provided for @downloadFailed.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de télécharger {title}.'**
  String downloadFailed(Object title);

  /// No description provided for @liveRadio.
  ///
  /// In fr, this message translates to:
  /// **'Radio en direct'**
  String get liveRadio;

  /// No description provided for @notResponding.
  ///
  /// In fr, this message translates to:
  /// **'{name} ne répond pas pour le moment.'**
  String notResponding(Object name);

  /// No description provided for @importedPodcasts.
  ///
  /// In fr, this message translates to:
  /// **'{count, plural, =0{Aucun nouveau podcast dans ce fichier.} one{{count} podcast importé.} other{{count} podcasts importés.}}'**
  String importedPodcasts(int count);

  /// No description provided for @importOpml.
  ///
  /// In fr, this message translates to:
  /// **'Importer un fichier OPML'**
  String get importOpml;

  /// No description provided for @searchPodcast.
  ///
  /// In fr, this message translates to:
  /// **'Chercher un podcast'**
  String get searchPodcast;

  /// No description provided for @noPodcastsYet.
  ///
  /// In fr, this message translates to:
  /// **'Aucun podcast pour l\'instant'**
  String get noPodcastsYet;

  /// No description provided for @noPodcastsHelp.
  ///
  /// In fr, this message translates to:
  /// **'Cherche un podcast dans l\'annuaire d\'Apple Podcasts, ou importe tes abonnements depuis Player Mac ou une autre app (fichier .opml).'**
  String get noPodcastsHelp;

  /// No description provided for @resume.
  ///
  /// In fr, this message translates to:
  /// **'Reprendre'**
  String get resume;

  /// No description provided for @myPodcasts.
  ///
  /// In fr, this message translates to:
  /// **'Mes podcasts'**
  String get myPodcasts;

  /// No description provided for @newEpisodes.
  ///
  /// In fr, this message translates to:
  /// **'Nouveaux épisodes'**
  String get newEpisodes;

  /// No description provided for @upToDate.
  ///
  /// In fr, this message translates to:
  /// **'Tu es à jour : aucun nouvel épisode à écouter.'**
  String get upToDate;

  /// No description provided for @timeLeft.
  ///
  /// In fr, this message translates to:
  /// **'{time} restantes'**
  String timeLeft(Object time);

  /// No description provided for @played.
  ///
  /// In fr, this message translates to:
  /// **'Écouté'**
  String get played;

  /// No description provided for @options.
  ///
  /// In fr, this message translates to:
  /// **'Options'**
  String get options;

  /// No description provided for @downloadOffline.
  ///
  /// In fr, this message translates to:
  /// **'Télécharger pour écouter hors ligne'**
  String get downloadOffline;

  /// No description provided for @removeFromDevice.
  ///
  /// In fr, this message translates to:
  /// **'Retirer de l\'appareil'**
  String get removeFromDevice;

  /// No description provided for @markAsUnplayed.
  ///
  /// In fr, this message translates to:
  /// **'Marquer comme non écouté'**
  String get markAsUnplayed;

  /// No description provided for @theme.
  ///
  /// In fr, this message translates to:
  /// **'Thématique'**
  String get theme;

  /// No description provided for @newTheme.
  ///
  /// In fr, this message translates to:
  /// **'Nouvelle thématique'**
  String get newTheme;

  /// No description provided for @feedTheme.
  ///
  /// In fr, this message translates to:
  /// **'Revenir à la thématique du flux'**
  String get feedTheme;

  /// No description provided for @podcastNotFound.
  ///
  /// In fr, this message translates to:
  /// **'Podcast introuvable.'**
  String get podcastNotFound;

  /// No description provided for @unsubscribeQuestion.
  ///
  /// In fr, this message translates to:
  /// **'Se désabonner de {title} ?'**
  String unsubscribeQuestion(Object title);

  /// No description provided for @unsubscribe.
  ///
  /// In fr, this message translates to:
  /// **'Se désabonner'**
  String get unsubscribe;

  /// No description provided for @autoDownloadNew.
  ///
  /// In fr, this message translates to:
  /// **'Télécharger les nouveaux épisodes'**
  String get autoDownloadNew;

  /// No description provided for @alertNewEpisodes.
  ///
  /// In fr, this message translates to:
  /// **'M\'avertir des nouveaux épisodes'**
  String get alertNewEpisodes;

  /// No description provided for @changeTheme.
  ///
  /// In fr, this message translates to:
  /// **'Changer de thématique'**
  String get changeTheme;

  /// No description provided for @markAllPlayed.
  ///
  /// In fr, this message translates to:
  /// **'Tout marquer comme écouté'**
  String get markAllPlayed;

  /// No description provided for @playLatest.
  ///
  /// In fr, this message translates to:
  /// **'Écouter le dernier épisode'**
  String get playLatest;

  /// No description provided for @all.
  ///
  /// In fr, this message translates to:
  /// **'Tous'**
  String get all;

  /// No description provided for @unplayed.
  ///
  /// In fr, this message translates to:
  /// **'Non écoutés'**
  String get unplayed;

  /// No description provided for @allPlayed.
  ///
  /// In fr, this message translates to:
  /// **'Tous les épisodes sont écoutés.'**
  String get allPlayed;

  /// No description provided for @podcastSearchHint.
  ///
  /// In fr, this message translates to:
  /// **'Podcast, émission, auteur'**
  String get podcastSearchHint;

  /// No description provided for @subscribed.
  ///
  /// In fr, this message translates to:
  /// **'Abonné'**
  String get subscribed;

  /// No description provided for @subscribe.
  ///
  /// In fr, this message translates to:
  /// **'S\'abonner'**
  String get subscribe;

  /// No description provided for @importedRadios.
  ///
  /// In fr, this message translates to:
  /// **'{count, plural, =0{Aucune nouvelle radio dans ce fichier.} one{{count} radio importée.} other{{count} radios importées.}}'**
  String importedRadios(int count);

  /// No description provided for @showAsList.
  ///
  /// In fr, this message translates to:
  /// **'Afficher en liste'**
  String get showAsList;

  /// No description provided for @showAsGrid.
  ///
  /// In fr, this message translates to:
  /// **'Afficher en grille'**
  String get showAsGrid;

  /// No description provided for @importPlaylist.
  ///
  /// In fr, this message translates to:
  /// **'Importer une playlist'**
  String get importPlaylist;

  /// No description provided for @addRadio.
  ///
  /// In fr, this message translates to:
  /// **'Ajouter une radio'**
  String get addRadio;

  /// No description provided for @noRadiosYet.
  ///
  /// In fr, this message translates to:
  /// **'Aucune radio pour l\'instant'**
  String get noRadiosYet;

  /// No description provided for @noRadiosHelp.
  ///
  /// In fr, this message translates to:
  /// **'Cherche parmi plus de 50 000 radios dans l\'onglet Rechercher, importe la playlist de Player Mac ou de VLC (.xspf, .m3u), ou ajoute une webradio avec son adresse.'**
  String get noRadiosHelp;

  /// No description provided for @filterRadios.
  ///
  /// In fr, this message translates to:
  /// **'Filtrer mes radios'**
  String get filterRadios;

  /// No description provided for @favorites.
  ///
  /// In fr, this message translates to:
  /// **'Favoris'**
  String get favorites;

  /// No description provided for @organize.
  ///
  /// In fr, this message translates to:
  /// **'Organiser'**
  String get organize;

  /// No description provided for @myFavorites.
  ///
  /// In fr, this message translates to:
  /// **'Mes favoris'**
  String get myFavorites;

  /// No description provided for @noFavorites.
  ///
  /// In fr, this message translates to:
  /// **'Aucun favori'**
  String get noFavorites;

  /// No description provided for @noFavoritesHelp.
  ///
  /// In fr, this message translates to:
  /// **'Touche l\'étoile dans le grand lecteur, ou garde le doigt sur une radio.'**
  String get noFavoritesHelp;

  /// No description provided for @favoritesOrderHelp.
  ///
  /// In fr, this message translates to:
  /// **'Glisse une radio pour changer l\'ordre. La première est celle proposée par défaut au réveil.'**
  String get favoritesOrderHelp;

  /// No description provided for @edit.
  ///
  /// In fr, this message translates to:
  /// **'Modifier'**
  String get edit;

  /// No description provided for @delete.
  ///
  /// In fr, this message translates to:
  /// **'Supprimer'**
  String get delete;

  /// No description provided for @newRadio.
  ///
  /// In fr, this message translates to:
  /// **'Nouvelle radio'**
  String get newRadio;

  /// No description provided for @name.
  ///
  /// In fr, this message translates to:
  /// **'Nom'**
  String get name;

  /// No description provided for @streamAddress.
  ///
  /// In fr, this message translates to:
  /// **'Adresse du flux (https://…)'**
  String get streamAddress;

  /// No description provided for @categoryHint.
  ///
  /// In fr, this message translates to:
  /// **'Catégorie (ex. FIP, Hip-Hop, Angleterre)'**
  String get categoryHint;

  /// No description provided for @styleOptional.
  ///
  /// In fr, this message translates to:
  /// **'Style (facultatif)'**
  String get styleOptional;

  /// No description provided for @logoOptional.
  ///
  /// In fr, this message translates to:
  /// **'Adresse du logo (facultatif)'**
  String get logoOptional;

  /// No description provided for @logoHelp.
  ///
  /// In fr, this message translates to:
  /// **'Sans logo, Player affiche les initiales de la radio.'**
  String get logoHelp;

  /// No description provided for @ideaClassical.
  ///
  /// In fr, this message translates to:
  /// **'Classique'**
  String get ideaClassical;

  /// No description provided for @search.
  ///
  /// In fr, this message translates to:
  /// **'Rechercher'**
  String get search;

  /// No description provided for @radioSearchHint.
  ///
  /// In fr, this message translates to:
  /// **'Nom, ville ou style'**
  String get radioSearchHint;

  /// No description provided for @noRadioFound.
  ///
  /// In fr, this message translates to:
  /// **'Aucune radio trouvée.'**
  String get noRadioFound;

  /// No description provided for @radioBrowserHelp.
  ///
  /// In fr, this message translates to:
  /// **'Plus de 50 000 radios du monde entier, grâce à l\'annuaire libre radio-browser.info.'**
  String get radioBrowserHelp;

  /// No description provided for @alreadyInMyRadios.
  ///
  /// In fr, this message translates to:
  /// **'Déjà dans mes radios'**
  String get alreadyInMyRadios;

  /// No description provided for @recording.
  ///
  /// In fr, this message translates to:
  /// **'Enregistrement'**
  String get recording;

  /// No description provided for @alreadyRecording.
  ///
  /// In fr, this message translates to:
  /// **'Un enregistrement est déjà en cours.'**
  String get alreadyRecording;

  /// No description provided for @hlsNotSupported.
  ///
  /// In fr, this message translates to:
  /// **'{name} diffuse par petits morceaux (HLS) : Player ne sait pas encore l\'enregistrer.'**
  String hlsNotSupported(Object name);

  /// No description provided for @recordingStoppedNoResponse.
  ///
  /// In fr, this message translates to:
  /// **'L\'enregistrement s\'est arrêté : la radio ne répond plus.'**
  String get recordingStoppedNoResponse;

  /// No description provided for @recordingStopped.
  ///
  /// In fr, this message translates to:
  /// **'L\'enregistrement s\'est arrêté.'**
  String get recordingStopped;

  /// No description provided for @recordingOf.
  ///
  /// In fr, this message translates to:
  /// **'Enregistrement de {name}'**
  String recordingOf(Object name);

  /// No description provided for @recordingStartsNow.
  ///
  /// In fr, this message translates to:
  /// **'Il commence maintenant, pour {count} minutes.'**
  String recordingStartsNow(int count);

  /// No description provided for @scheduleRecording.
  ///
  /// In fr, this message translates to:
  /// **'Programmer un enregistrement'**
  String get scheduleRecording;

  /// No description provided for @noRecordings.
  ///
  /// In fr, this message translates to:
  /// **'Aucun enregistrement'**
  String get noRecordings;

  /// No description provided for @noRecordingsHelp.
  ///
  /// In fr, this message translates to:
  /// **'Enregistre une émission pendant que tu l\'écoutes (menu du grand lecteur), ou programme‑la comme un magnétoscope.'**
  String get noRecordingsHelp;

  /// No description provided for @schedule.
  ///
  /// In fr, this message translates to:
  /// **'Programmer'**
  String get schedule;

  /// No description provided for @megabytes.
  ///
  /// In fr, this message translates to:
  /// **'{size} Mo'**
  String megabytes(Object size);

  /// No description provided for @stop.
  ///
  /// In fr, this message translates to:
  /// **'Arrêter'**
  String get stop;

  /// No description provided for @scheduled.
  ///
  /// In fr, this message translates to:
  /// **'Programmés'**
  String get scheduled;

  /// No description provided for @recorded.
  ///
  /// In fr, this message translates to:
  /// **'Enregistrées'**
  String get recorded;

  /// No description provided for @recordingsHelp.
  ///
  /// In fr, this message translates to:
  /// **'Les fichiers sont dans le dossier de Player, sous « Enregistrements ». Pour un enregistrement programmé, laisse Player ouvert.'**
  String get recordingsHelp;

  /// No description provided for @duration.
  ///
  /// In fr, this message translates to:
  /// **'Durée'**
  String get duration;

  /// No description provided for @period7Days.
  ///
  /// In fr, this message translates to:
  /// **'7 jours'**
  String get period7Days;

  /// No description provided for @periodThisMonth.
  ///
  /// In fr, this message translates to:
  /// **'Ce mois'**
  String get periodThisMonth;

  /// No description provided for @periodThisYear.
  ///
  /// In fr, this message translates to:
  /// **'Cette année'**
  String get periodThisYear;

  /// No description provided for @newEpisode.
  ///
  /// In fr, this message translates to:
  /// **'Nouvel épisode : {title}'**
  String newEpisode(Object title);

  /// No description provided for @connecting.
  ///
  /// In fr, this message translates to:
  /// **'Connexion…'**
  String get connecting;

  /// No description provided for @retry.
  ///
  /// In fr, this message translates to:
  /// **'Réessayer'**
  String get retry;

  /// No description provided for @fullPlayer.
  ///
  /// In fr, this message translates to:
  /// **'Grand lecteur'**
  String get fullPlayer;

  /// No description provided for @language.
  ///
  /// In fr, this message translates to:
  /// **'Langue'**
  String get language;

  /// No description provided for @playerLanguage.
  ///
  /// In fr, this message translates to:
  /// **'Langue de Player'**
  String get playerLanguage;

  /// No description provided for @systemLanguage.
  ///
  /// In fr, this message translates to:
  /// **'Langue du système'**
  String get systemLanguage;

  /// No description provided for @alarmAndTimer.
  ///
  /// In fr, this message translates to:
  /// **'Réveil et minuteur'**
  String get alarmAndTimer;

  /// No description provided for @off.
  ///
  /// In fr, this message translates to:
  /// **'Désactivé'**
  String get off;

  /// No description provided for @sleepTimerHelp.
  ///
  /// In fr, this message translates to:
  /// **'Le minuteur (lune) se règle depuis le grand lecteur : il arrête la lecture au bout de quelques minutes ou à la fin de l\'épisode, avec un fondu.'**
  String get sleepTimerHelp;

  /// No description provided for @newEpisodesHelp.
  ///
  /// In fr, this message translates to:
  /// **'Une alerte quand un podcast suivi publie un épisode'**
  String get newEpisodesHelp;

  /// No description provided for @keptPerPodcast.
  ///
  /// In fr, this message translates to:
  /// **'{count, plural, one{{count} épisode gardé par podcast} other{{count} épisodes gardés par podcast}}'**
  String keptPerPodcast(int count);

  /// No description provided for @forAutoDownload.
  ///
  /// In fr, this message translates to:
  /// **'Pour le téléchargement automatique'**
  String get forAutoDownload;

  /// No description provided for @offlineListening.
  ///
  /// In fr, this message translates to:
  /// **'Écoute hors ligne'**
  String get offlineListening;

  /// No description provided for @megabytesUsed.
  ///
  /// In fr, this message translates to:
  /// **'{size} Mo utilisés'**
  String megabytesUsed(Object size);

  /// No description provided for @deleteAll.
  ///
  /// In fr, this message translates to:
  /// **'Tout supprimer'**
  String get deleteAll;

  /// No description provided for @autoDownloadHelp.
  ///
  /// In fr, this message translates to:
  /// **'Le téléchargement automatique s\'active podcast par podcast, depuis son menu. Les épisodes écoutés sont retirés de l\'appareil. Les nouveautés sont vérifiées quand Player est ouvert.'**
  String get autoDownloadHelp;

  /// No description provided for @resetListening.
  ///
  /// In fr, this message translates to:
  /// **'Remettre à zéro mon temps d\'écoute'**
  String get resetListening;

  /// No description provided for @resetListeningQuestion.
  ///
  /// In fr, this message translates to:
  /// **'Remettre ton temps d\'écoute à zéro ?'**
  String get resetListeningQuestion;

  /// No description provided for @reset.
  ///
  /// In fr, this message translates to:
  /// **'Remettre à zéro'**
  String get reset;

  /// No description provided for @myRadiosAndPodcasts.
  ///
  /// In fr, this message translates to:
  /// **'Mes radios et mes podcasts'**
  String get myRadiosAndPodcasts;

  /// No description provided for @importRadioPlaylist.
  ///
  /// In fr, this message translates to:
  /// **'Importer une playlist de radios'**
  String get importRadioPlaylist;

  /// No description provided for @playlistFormats.
  ///
  /// In fr, this message translates to:
  /// **'.xspf (Player Mac, VLC), .m3u'**
  String get playlistFormats;

  /// No description provided for @radiosImportedCount.
  ///
  /// In fr, this message translates to:
  /// **'{count, plural, one{{count} radio importée.} other{{count} radios importées.}}'**
  String radiosImportedCount(int count);

  /// No description provided for @playerFolder.
  ///
  /// In fr, this message translates to:
  /// **'Dossier de Player'**
  String get playerFolder;

  /// No description provided for @playerFolderHelp.
  ///
  /// In fr, this message translates to:
  /// **'Tes radios (radios.xspf) et tes podcasts (podcasts.opml) sont enregistrés dans ce dossier, au même format que Player Mac et VLC.'**
  String get playerFolderHelp;

  /// No description provided for @githubProject.
  ///
  /// In fr, this message translates to:
  /// **'Le projet sur GitHub'**
  String get githubProject;

  /// No description provided for @reportBug.
  ///
  /// In fr, this message translates to:
  /// **'Signaler un bug'**
  String get reportBug;

  /// No description provided for @shareIdea.
  ///
  /// In fr, this message translates to:
  /// **'Partager une idée sur Discord'**
  String get shareIdea;

  /// No description provided for @version.
  ///
  /// In fr, this message translates to:
  /// **'Version'**
  String get version;

  /// No description provided for @versionBeta.
  ///
  /// In fr, this message translates to:
  /// **'{version} · {os}'**
  String versionBeta(String version, Object os);

  /// No description provided for @aboutPlayer.
  ///
  /// In fr, this message translates to:
  /// **'Player est un logiciel libre sous licence GNU GPL v3, créé par Olivier avec Claude (Anthropic). Ni compte, ni publicité, ni pistage : ton journal et ton temps d\'écoute restent sur ton appareil.'**
  String get aboutPlayer;

  /// No description provided for @copyrightTitle.
  ///
  /// In fr, this message translates to:
  /// **'Droits d\'auteur et utilisation'**
  String get copyrightTitle;

  /// No description provided for @copyrightNoContent.
  ///
  /// In fr, this message translates to:
  /// **'Player est un lecteur audio. Il ne diffuse, n\'héberge et ne redistribue aucun contenu : les radios et les podcasts sont lus directement depuis les flux publics mis en ligne par leurs éditeurs, et les albums lus sont ceux que tu possèdes déjà, sur ton appareil ou sur tes propres serveurs.'**
  String get copyrightNoContent;

  /// No description provided for @copyrightOwnFiles.
  ///
  /// In fr, this message translates to:
  /// **'Tu es seul responsable des fichiers que tu écoutes avec Player et de leur origine. L\'éditeur de Player n\'a aucun moyen de vérifier ces fichiers et ne peut être tenu responsable de la lecture de contenus obtenus de manière illicite, comme des albums piratés.'**
  String get copyrightOwnFiles;

  /// No description provided for @copyrightRights.
  ///
  /// In fr, this message translates to:
  /// **'Les droits d\'auteur et droits voisins liés aux programmes écoutés relèvent de leurs éditeurs : ce sont les stations de radio et les créateurs de podcasts qui gèrent les autorisations nécessaires à leur diffusion (pour la musique, notamment auprès de la SACEM). Les noms, logos et marques des stations et des podcasts appartiennent à leurs titulaires respectifs et sont affichés uniquement pour identifier les sources ; leur présence dans Player n\'implique aucun partenariat officiel.'**
  String get copyrightRights;

  /// No description provided for @copyrightNoBypass.
  ///
  /// In fr, this message translates to:
  /// **'Player ne contourne aucune protection technique ni restriction géographique : si une source n\'est pas disponible dans ton pays ou demande une autorisation, elle reste inaccessible.'**
  String get copyrightNoBypass;

  /// No description provided for @copyrightRecording.
  ///
  /// In fr, this message translates to:
  /// **'La fonction d\'enregistrement de la radio est destinée à un usage strictement personnel, dans le cadre de l\'exception de copie privée prévue par le Code de la propriété intellectuelle (article L.122-5), à partir d\'une source licite. Les enregistrements ne doivent être ni partagés, ni mis en ligne, ni diffusés publiquement.'**
  String get copyrightRecording;

  /// No description provided for @copyrightPrivacy.
  ///
  /// In fr, this message translates to:
  /// **'Player ne collecte aucune donnée personnelle : pas de compte, pas de publicité, pas de pistage. Tes écoutes restent sur ton appareil.'**
  String get copyrightPrivacy;

  /// No description provided for @dataRadios.
  ///
  /// In fr, this message translates to:
  /// **'Radios'**
  String get dataRadios;

  /// No description provided for @dataMyAdditions.
  ///
  /// In fr, this message translates to:
  /// **'Mes ajouts'**
  String get dataMyAdditions;

  /// No description provided for @dataImported.
  ///
  /// In fr, this message translates to:
  /// **'Importées'**
  String get dataImported;

  /// No description provided for @dataOthers.
  ///
  /// In fr, this message translates to:
  /// **'Autres'**
  String get dataOthers;

  /// No description provided for @themeArts.
  ///
  /// In fr, this message translates to:
  /// **'Arts'**
  String get themeArts;

  /// No description provided for @themeBusiness.
  ///
  /// In fr, this message translates to:
  /// **'Économie'**
  String get themeBusiness;

  /// No description provided for @themeComedy.
  ///
  /// In fr, this message translates to:
  /// **'Humour'**
  String get themeComedy;

  /// No description provided for @themeEducation.
  ///
  /// In fr, this message translates to:
  /// **'Éducation'**
  String get themeEducation;

  /// No description provided for @themeFiction.
  ///
  /// In fr, this message translates to:
  /// **'Fiction'**
  String get themeFiction;

  /// No description provided for @themeGovernment.
  ///
  /// In fr, this message translates to:
  /// **'Politique'**
  String get themeGovernment;

  /// No description provided for @themeHealth.
  ///
  /// In fr, this message translates to:
  /// **'Santé et forme'**
  String get themeHealth;

  /// No description provided for @themeHistory.
  ///
  /// In fr, this message translates to:
  /// **'Histoire'**
  String get themeHistory;

  /// No description provided for @themeKids.
  ///
  /// In fr, this message translates to:
  /// **'Enfants et famille'**
  String get themeKids;

  /// No description provided for @themeLeisure.
  ///
  /// In fr, this message translates to:
  /// **'Loisirs'**
  String get themeLeisure;

  /// No description provided for @themeMusic.
  ///
  /// In fr, this message translates to:
  /// **'Musique'**
  String get themeMusic;

  /// No description provided for @themeNews.
  ///
  /// In fr, this message translates to:
  /// **'Actualités'**
  String get themeNews;

  /// No description provided for @themeReligion.
  ///
  /// In fr, this message translates to:
  /// **'Religion et spiritualité'**
  String get themeReligion;

  /// No description provided for @themeScience.
  ///
  /// In fr, this message translates to:
  /// **'Sciences'**
  String get themeScience;

  /// No description provided for @themeSociety.
  ///
  /// In fr, this message translates to:
  /// **'Société et culture'**
  String get themeSociety;

  /// No description provided for @themeCulture.
  ///
  /// In fr, this message translates to:
  /// **'Culture'**
  String get themeCulture;

  /// No description provided for @themeSports.
  ///
  /// In fr, this message translates to:
  /// **'Sport'**
  String get themeSports;

  /// No description provided for @themeTechnology.
  ///
  /// In fr, this message translates to:
  /// **'Tech'**
  String get themeTechnology;

  /// No description provided for @themeTrueCrime.
  ///
  /// In fr, this message translates to:
  /// **'Faits divers'**
  String get themeTrueCrime;

  /// No description provided for @themeTvFilm.
  ///
  /// In fr, this message translates to:
  /// **'Cinéma et séries'**
  String get themeTvFilm;

  /// No description provided for @themeVideoGames.
  ///
  /// In fr, this message translates to:
  /// **'Jeux vidéo'**
  String get themeVideoGames;

  /// No description provided for @bandcampOrSubsonic.
  ///
  /// In fr, this message translates to:
  /// **'Bandcamp ou Subsonic'**
  String get bandcampOrSubsonic;

  /// No description provided for @eqFlat.
  ///
  /// In fr, this message translates to:
  /// **'Neutre'**
  String get eqFlat;

  /// No description provided for @eqVoice.
  ///
  /// In fr, this message translates to:
  /// **'Voix (podcasts, radio parlée)'**
  String get eqVoice;

  /// No description provided for @eqClassical.
  ///
  /// In fr, this message translates to:
  /// **'Classique'**
  String get eqClassical;

  /// No description provided for @eqElectro.
  ///
  /// In fr, this message translates to:
  /// **'Électro'**
  String get eqElectro;

  /// No description provided for @eqBass.
  ///
  /// In fr, this message translates to:
  /// **'Graves renforcés'**
  String get eqBass;

  /// No description provided for @eqSoft.
  ///
  /// In fr, this message translates to:
  /// **'Aigus adoucis'**
  String get eqSoft;

  /// No description provided for @eqSmall.
  ///
  /// In fr, this message translates to:
  /// **'Petites enceintes'**
  String get eqSmall;

  /// No description provided for @eqNight.
  ///
  /// In fr, this message translates to:
  /// **'Écoute à faible volume'**
  String get eqNight;

  /// No description provided for @equalizer.
  ///
  /// In fr, this message translates to:
  /// **'Égaliseur'**
  String get equalizer;

  /// No description provided for @eqNotOnWindows.
  ///
  /// In fr, this message translates to:
  /// **'L\'égaliseur n\'est pas encore disponible sous Windows : il marche sur Android et Linux.'**
  String get eqNotOnWindows;

  /// No description provided for @eqPreset.
  ///
  /// In fr, this message translates to:
  /// **'Préréglage'**
  String get eqPreset;

  /// No description provided for @eqCustom.
  ///
  /// In fr, this message translates to:
  /// **'Personnalisé'**
  String get eqCustom;

  /// No description provided for @eqSimple.
  ///
  /// In fr, this message translates to:
  /// **'Simple'**
  String get eqSimple;

  /// No description provided for @eqTenBands.
  ///
  /// In fr, this message translates to:
  /// **'10 bandes'**
  String get eqTenBands;

  /// No description provided for @eqAndroidHelp.
  ///
  /// In fr, this message translates to:
  /// **'Player règle l\'égaliseur d\'Android, qui a souvent 5 bandes : les 10 curseurs y sont répartis au plus près. '**
  String get eqAndroidHelp;

  /// No description provided for @eqVolumeHelp.
  ///
  /// In fr, this message translates to:
  /// **'Le volume baisse un peu quand des bandes sont remontées, pour que le son ne sature pas.'**
  String get eqVolumeHelp;

  /// No description provided for @eqBassBand.
  ///
  /// In fr, this message translates to:
  /// **'Graves'**
  String get eqBassBand;

  /// No description provided for @eqMids.
  ///
  /// In fr, this message translates to:
  /// **'Médiums'**
  String get eqMids;

  /// No description provided for @eqTreble.
  ///
  /// In fr, this message translates to:
  /// **'Aigus'**
  String get eqTreble;

  /// No description provided for @lyricsFromFile.
  ///
  /// In fr, this message translates to:
  /// **'Paroles : fichier .lrc'**
  String get lyricsFromFile;

  /// No description provided for @lyricsFromLrclib.
  ///
  /// In fr, this message translates to:
  /// **'Paroles : LRCLIB'**
  String get lyricsFromLrclib;

  /// No description provided for @noLyrics.
  ///
  /// In fr, this message translates to:
  /// **'Pas de paroles trouvées pour ce morceau.'**
  String get noLyrics;

  /// No description provided for @noLyricsHelp.
  ///
  /// In fr, this message translates to:
  /// **'Réessaie plus tard : de nouvelles paroles sont ajoutées régulièrement.'**
  String get noLyricsHelp;

  /// No description provided for @noLyricsOfflineHelp.
  ///
  /// In fr, this message translates to:
  /// **'Active la recherche des paroles sur Internet dans les réglages, ou ajoute un fichier .lrc du même nom à côté du morceau.'**
  String get noLyricsOfflineHelp;

  /// No description provided for @instrumental.
  ///
  /// In fr, this message translates to:
  /// **'Morceau instrumental'**
  String get instrumental;

  /// No description provided for @goTo.
  ///
  /// In fr, this message translates to:
  /// **'Aller à {time}'**
  String goTo(Object time);

  /// No description provided for @subsonicBadLogin.
  ///
  /// In fr, this message translates to:
  /// **'{server} refuse l\'identifiant ou le mot de passe.'**
  String subsonicBadLogin(Object server);

  /// No description provided for @subsonicUnreachable.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de joindre {server}. Vérifie l\'adresse et ta connexion.'**
  String subsonicUnreachable(Object server);

  /// No description provided for @subsonicUnsupported.
  ///
  /// In fr, this message translates to:
  /// **'{server} ne connaît pas cette fonction.'**
  String subsonicUnsupported(Object server);

  /// No description provided for @subsonicServer.
  ///
  /// In fr, this message translates to:
  /// **'Serveur Subsonic'**
  String get subsonicServer;

  /// No description provided for @invalidServer.
  ///
  /// In fr, this message translates to:
  /// **'Adresse du serveur invalide.'**
  String get invalidServer;

  /// No description provided for @unknownError.
  ///
  /// In fr, this message translates to:
  /// **'erreur inconnue'**
  String get unknownError;

  /// No description provided for @untitled.
  ///
  /// In fr, this message translates to:
  /// **'Sans titre'**
  String get untitled;

  /// No description provided for @fillAllFields.
  ///
  /// In fr, this message translates to:
  /// **'Remplis tous les champs.'**
  String get fillAllFields;

  /// No description provided for @bandcampAndSubsonic.
  ///
  /// In fr, this message translates to:
  /// **'Bandcamp et Subsonic'**
  String get bandcampAndSubsonic;

  /// No description provided for @listenToCollection.
  ///
  /// In fr, this message translates to:
  /// **'Écoute ta collection'**
  String get listenToCollection;

  /// No description provided for @subsonicIntro.
  ///
  /// In fr, this message translates to:
  /// **'Les albums achetés sur Bandcamp, ou ceux de ton serveur Navidrome, Gonic ou autre serveur Subsonic.'**
  String get subsonicIntro;

  /// No description provided for @otherServer.
  ///
  /// In fr, this message translates to:
  /// **'Autre serveur'**
  String get otherServer;

  /// No description provided for @bandcampHelp.
  ///
  /// In fr, this message translates to:
  /// **'Crée un identifiant et un mot de passe Subsonic dans les réglages de ton compte Bandcamp (onglet Fan), puis recopie‑les ici. Ce ne sont pas ceux de ton compte Bandcamp.'**
  String get bandcampHelp;

  /// No description provided for @openBandcampSettings.
  ///
  /// In fr, this message translates to:
  /// **'Ouvrir les réglages Bandcamp'**
  String get openBandcampSettings;

  /// No description provided for @serverAddress.
  ///
  /// In fr, this message translates to:
  /// **'Adresse du serveur'**
  String get serverAddress;

  /// No description provided for @login.
  ///
  /// In fr, this message translates to:
  /// **'Identifiant'**
  String get login;

  /// No description provided for @password.
  ///
  /// In fr, this message translates to:
  /// **'Mot de passe'**
  String get password;

  /// No description provided for @showPassword.
  ///
  /// In fr, this message translates to:
  /// **'Afficher le mot de passe'**
  String get showPassword;

  /// No description provided for @hidePassword.
  ///
  /// In fr, this message translates to:
  /// **'Masquer le mot de passe'**
  String get hidePassword;

  /// No description provided for @signIn.
  ///
  /// In fr, this message translates to:
  /// **'Se connecter'**
  String get signIn;

  /// No description provided for @passwordStoredHelp.
  ///
  /// In fr, this message translates to:
  /// **'Le mot de passe est rangé dans le coffre de ton appareil. Player ne l\'envoie qu\'à ce serveur.'**
  String get passwordStoredHelp;

  /// No description provided for @refresh.
  ///
  /// In fr, this message translates to:
  /// **'Actualiser'**
  String get refresh;

  /// No description provided for @editConnection.
  ///
  /// In fr, this message translates to:
  /// **'Modifier la connexion'**
  String get editConnection;

  /// No description provided for @signOut.
  ///
  /// In fr, this message translates to:
  /// **'Se déconnecter'**
  String get signOut;

  /// No description provided for @notConnectedYet.
  ///
  /// In fr, this message translates to:
  /// **'Pas encore connecté'**
  String get notConnectedYet;

  /// No description provided for @connectSubsonicHelp.
  ///
  /// In fr, this message translates to:
  /// **'Connecte ton compte Bandcamp ou ton serveur Subsonic pour écouter ta collection.'**
  String get connectSubsonicHelp;

  /// No description provided for @connectionFailed.
  ///
  /// In fr, this message translates to:
  /// **'Connexion impossible'**
  String get connectionFailed;

  /// No description provided for @albumsCount.
  ///
  /// In fr, this message translates to:
  /// **'Albums ({count})'**
  String albumsCount(int count);

  /// No description provided for @playlistsCount.
  ///
  /// In fr, this message translates to:
  /// **'Playlists ({count})'**
  String playlistsCount(int count);

  /// No description provided for @sort.
  ///
  /// In fr, this message translates to:
  /// **'Trier'**
  String get sort;

  /// No description provided for @byArtist.
  ///
  /// In fr, this message translates to:
  /// **'Par artiste'**
  String get byArtist;

  /// No description provided for @byTitle.
  ///
  /// In fr, this message translates to:
  /// **'Par titre'**
  String get byTitle;

  /// No description provided for @newest.
  ///
  /// In fr, this message translates to:
  /// **'Les plus récents'**
  String get newest;

  /// No description provided for @filterAlbumArtist.
  ///
  /// In fr, this message translates to:
  /// **'Filtrer par album ou artiste'**
  String get filterAlbumArtist;

  /// No description provided for @noAlbumsInCollection.
  ///
  /// In fr, this message translates to:
  /// **'Aucun album dans ta collection.'**
  String get noAlbumsInCollection;

  /// No description provided for @noAlbumMatches.
  ///
  /// In fr, this message translates to:
  /// **'Aucun album ne correspond.'**
  String get noAlbumMatches;

  /// No description provided for @noPlaylists.
  ///
  /// In fr, this message translates to:
  /// **'Aucune playlist.'**
  String get noPlaylists;

  /// No description provided for @cantLoadTracks.
  ///
  /// In fr, this message translates to:
  /// **'Impossible de lire les morceaux pour le moment.'**
  String get cantLoadTracks;

  /// No description provided for @showCover.
  ///
  /// In fr, this message translates to:
  /// **'Afficher la pochette'**
  String get showCover;

  /// No description provided for @showLyrics.
  ///
  /// In fr, this message translates to:
  /// **'Afficher les paroles'**
  String get showLyrics;

  /// No description provided for @lyrics.
  ///
  /// In fr, this message translates to:
  /// **'Paroles'**
  String get lyrics;

  /// No description provided for @soundAndLyrics.
  ///
  /// In fr, this message translates to:
  /// **'Son et paroles'**
  String get soundAndLyrics;

  /// No description provided for @notOnWindowsYet.
  ///
  /// In fr, this message translates to:
  /// **'Pas encore disponible sous Windows'**
  String get notOnWindowsYet;

  /// No description provided for @lyricsOnline.
  ///
  /// In fr, this message translates to:
  /// **'Chercher les paroles sur internet (LRCLIB)'**
  String get lyricsOnline;

  /// No description provided for @lyricsOnlineHelp.
  ///
  /// In fr, this message translates to:
  /// **'Seuls l\'artiste, l\'album, le titre et la durée du morceau sont envoyés'**
  String get lyricsOnlineHelp;

  /// No description provided for @lyricsHelp.
  ///
  /// In fr, this message translates to:
  /// **'Les paroles s\'affichent dans le grand lecteur, bouton Paroles. Un fichier .lrc du même nom posé à côté du morceau passe toujours en premier.'**
  String get lyricsHelp;

  /// No description provided for @notConnected.
  ///
  /// In fr, this message translates to:
  /// **'Non connecté'**
  String get notConnected;

  /// No description provided for @skinRetro.
  ///
  /// In fr, this message translates to:
  /// **'Rétro 2000'**
  String get skinRetro;

  /// No description provided for @skinHifi.
  ///
  /// In fr, this message translates to:
  /// **'Hi-fi 80'**
  String get skinHifi;

  /// No description provided for @skinCassette.
  ///
  /// In fr, this message translates to:
  /// **'Cassette'**
  String get skinCassette;

  /// No description provided for @skinVinyl.
  ///
  /// In fr, this message translates to:
  /// **'Vinyle'**
  String get skinVinyl;

  /// No description provided for @skinNeon.
  ///
  /// In fr, this message translates to:
  /// **'Néon'**
  String get skinNeon;

  /// No description provided for @skinPocket.
  ///
  /// In fr, this message translates to:
  /// **'Baladeur'**
  String get skinPocket;

  /// No description provided for @skinStandardHelp.
  ///
  /// In fr, this message translates to:
  /// **'Le style d\'origine, aux couleurs de la pochette'**
  String get skinStandardHelp;

  /// No description provided for @skinRetroHelp.
  ///
  /// In fr, this message translates to:
  /// **'Afficheur vert, comme les lecteurs MP3 des années 2000'**
  String get skinRetroHelp;

  /// No description provided for @skinHifiHelp.
  ///
  /// In fr, this message translates to:
  /// **'Façade alu et afficheur bleu'**
  String get skinHifiHelp;

  /// No description provided for @skinCassetteHelp.
  ///
  /// In fr, this message translates to:
  /// **'Une cassette des années 80 dont les bobines tournent pendant l\'écoute'**
  String get skinCassetteHelp;

  /// No description provided for @skinVinylHelp.
  ///
  /// In fr, this message translates to:
  /// **'Une platine DJ en métal : le disque tourne et le bras se pose dessus'**
  String get skinVinylHelp;

  /// No description provided for @skinNeonHelp.
  ///
  /// In fr, this message translates to:
  /// **'Sombre, rose et bleu électrique'**
  String get skinNeonHelp;

  /// No description provided for @skinPocketHelp.
  ///
  /// In fr, this message translates to:
  /// **'Un baladeur en métal argenté : écran couleur et molette qui fonctionne vraiment'**
  String get skinPocketHelp;

  /// No description provided for @pocketWheel.
  ///
  /// In fr, this message translates to:
  /// **'Molette : tourner pour le volume'**
  String get pocketWheel;

  /// No description provided for @pocketMenu.
  ///
  /// In fr, this message translates to:
  /// **'MENU'**
  String get pocketMenu;

  /// No description provided for @volume.
  ///
  /// In fr, this message translates to:
  /// **'Volume'**
  String get volume;

  /// No description provided for @accentColor.
  ///
  /// In fr, this message translates to:
  /// **'Couleur d\'accent'**
  String get accentColor;

  /// No description provided for @accentColorHelp.
  ///
  /// In fr, this message translates to:
  /// **'La couleur des boutons, des curseurs et de ce qui est sélectionné. « Thème » reprend celle du thème du lecteur.'**
  String get accentColorHelp;

  /// No description provided for @accentTheme.
  ///
  /// In fr, this message translates to:
  /// **'Thème'**
  String get accentTheme;

  /// No description provided for @accentRed.
  ///
  /// In fr, this message translates to:
  /// **'Rouge'**
  String get accentRed;

  /// No description provided for @accentCyan.
  ///
  /// In fr, this message translates to:
  /// **'Cyan'**
  String get accentCyan;

  /// No description provided for @accentBlue.
  ///
  /// In fr, this message translates to:
  /// **'Bleu'**
  String get accentBlue;

  /// No description provided for @accentGreen.
  ///
  /// In fr, this message translates to:
  /// **'Vert'**
  String get accentGreen;

  /// No description provided for @accentViolet.
  ///
  /// In fr, this message translates to:
  /// **'Violet'**
  String get accentViolet;

  /// No description provided for @accentAmber.
  ///
  /// In fr, this message translates to:
  /// **'Ambre'**
  String get accentAmber;

  /// No description provided for @windowEffect.
  ///
  /// In fr, this message translates to:
  /// **'Transparence de la fenêtre'**
  String get windowEffect;

  /// No description provided for @windowEffectHelp.
  ///
  /// In fr, this message translates to:
  /// **'Mica sous Windows 11, acrylique sous Windows 10. Désactive-la si l\'affichage te gêne ou scintille.'**
  String get windowEffectHelp;

  /// No description provided for @supportOnKofi.
  ///
  /// In fr, this message translates to:
  /// **'Soutenir Player sur Ko-fi'**
  String get supportOnKofi;

  /// No description provided for @supportOnKofiSubtitle.
  ///
  /// In fr, this message translates to:
  /// **'Player est gratuit, sans publicité, et le restera.'**
  String get supportOnKofiSubtitle;

  /// No description provided for @supportHelp.
  ///
  /// In fr, this message translates to:
  /// **'Player est développé avec l\'aide de Claude, une IA d\'Anthropic. Ça fait gagner du temps, mais ça ne rend pas le projet gratuit à faire vivre : l\'IA, les comptes développeur des boutiques et le matériel de test ont un coût bien réel. Si Player te rend service, un café sur Ko-fi aide à le faire avancer. C\'est entièrement libre et ne débloque rien : toutes les fonctions restent ouvertes à tout le monde.'**
  String get supportHelp;

  /// No description provided for @appearance.
  ///
  /// In fr, this message translates to:
  /// **'Apparence'**
  String get appearance;

  /// No description provided for @appearanceAuto.
  ///
  /// In fr, this message translates to:
  /// **'Automatique'**
  String get appearanceAuto;

  /// No description provided for @appearanceLight.
  ///
  /// In fr, this message translates to:
  /// **'Clair'**
  String get appearanceLight;

  /// No description provided for @appearanceDark.
  ///
  /// In fr, this message translates to:
  /// **'Sombre'**
  String get appearanceDark;

  /// No description provided for @themes.
  ///
  /// In fr, this message translates to:
  /// **'Thèmes'**
  String get themes;

  /// No description provided for @playerTheme.
  ///
  /// In fr, this message translates to:
  /// **'Thème du lecteur'**
  String get playerTheme;

  /// No description provided for @playerThemeHelp.
  ///
  /// In fr, this message translates to:
  /// **'Le thème habille le grand lecteur et donne sa couleur à toute l\'app.'**
  String get playerThemeHelp;

  /// No description provided for @addDefaultSelection.
  ///
  /// In fr, this message translates to:
  /// **'Ajouter la sélection Player'**
  String get addDefaultSelection;

  /// No description provided for @addDefaultSelectionHelp.
  ///
  /// In fr, this message translates to:
  /// **'Les radios et podcasts proposés au premier lancement : ajoute ceux qui manquent, sans rien retirer'**
  String get addDefaultSelectionHelp;

  /// No description provided for @defaultSelectionAdded.
  ///
  /// In fr, this message translates to:
  /// **'Ajouté : {radios, plural, =0{aucune radio} =1{1 radio} other{{radios} radios}}, {podcasts, plural, =0{aucun podcast} =1{1 podcast} other{{podcasts} podcasts}}'**
  String defaultSelectionAdded(int radios, int podcasts);

  /// No description provided for @searchRadioOnWeb.
  ///
  /// In fr, this message translates to:
  /// **'Chercher une radio sur le web'**
  String get searchRadioOnWeb;

  /// No description provided for @searchOnWebFor.
  ///
  /// In fr, this message translates to:
  /// **'Chercher « {query} » sur le web'**
  String searchOnWebFor(String query);

  /// No description provided for @changeLogo.
  ///
  /// In fr, this message translates to:
  /// **'Changer le logo'**
  String get changeLogo;

  /// No description provided for @radioName.
  ///
  /// In fr, this message translates to:
  /// **'Nom de la radio'**
  String get radioName;

  /// No description provided for @removeLogo.
  ///
  /// In fr, this message translates to:
  /// **'Retirer le logo'**
  String get removeLogo;

  /// No description provided for @searchLogoOnWeb.
  ///
  /// In fr, this message translates to:
  /// **'Chercher un logo sur le web'**
  String get searchLogoOnWeb;

  /// No description provided for @welcomeStep.
  ///
  /// In fr, this message translates to:
  /// **'Étape {current} sur {total}'**
  String welcomeStep(int current, int total);

  /// No description provided for @back.
  ///
  /// In fr, this message translates to:
  /// **'Retour'**
  String get back;

  /// No description provided for @skip.
  ///
  /// In fr, this message translates to:
  /// **'Passer'**
  String get skip;

  /// No description provided for @getStarted.
  ///
  /// In fr, this message translates to:
  /// **'Commencer'**
  String get getStarted;

  /// No description provided for @welcomeTitle.
  ///
  /// In fr, this message translates to:
  /// **'Bienvenue dans Player'**
  String get welcomeTitle;

  /// No description provided for @welcomeSubtitle.
  ///
  /// In fr, this message translates to:
  /// **'Tes radios, tes albums et tes podcasts, dans une seule app.'**
  String get welcomeSubtitle;

  /// No description provided for @welcomeRadiosTitle.
  ///
  /// In fr, this message translates to:
  /// **'Des radios du monde entier'**
  String get welcomeRadiosTitle;

  /// No description provided for @welcomeRadiosText.
  ///
  /// In fr, this message translates to:
  /// **'Plus de 50 000 stations à chercher par nom, ville ou style, avec le titre en cours et sa pochette.'**
  String get welcomeRadiosText;

  /// No description provided for @welcomeAlbumsTitle.
  ///
  /// In fr, this message translates to:
  /// **'Tes albums, où qu\'ils soient'**
  String get welcomeAlbumsTitle;

  /// No description provided for @welcomeAlbumsText.
  ///
  /// In fr, this message translates to:
  /// **'Sur cet appareil, un disque, Nextcloud, Bandcamp ou ton serveur Subsonic, avec la qualité du son affichée.'**
  String get welcomeAlbumsText;

  /// No description provided for @welcomeArtistsTitle.
  ///
  /// In fr, this message translates to:
  /// **'Soutiens les artistes'**
  String get welcomeArtistsTitle;

  /// No description provided for @welcomeArtistsText.
  ///
  /// In fr, this message translates to:
  /// **'Player lit ta musique, mais rien ne remplace un vrai soutien : achète leurs albums, en CD, en vinyle ou en téléchargement, et va les voir en concert.'**
  String get welcomeArtistsText;

  /// No description provided for @welcomePodcastsTitle.
  ///
  /// In fr, this message translates to:
  /// **'Tes podcasts'**
  String get welcomePodcastsTitle;

  /// No description provided for @welcomePodcastsText.
  ///
  /// In fr, this message translates to:
  /// **'Abonne-toi depuis l\'annuaire Apple Podcasts. Player se souvient où tu t\'es arrêté.'**
  String get welcomePodcastsText;

  /// No description provided for @welcomeMoreTitle.
  ///
  /// In fr, this message translates to:
  /// **'Et tout le reste'**
  String get welcomeMoreTitle;

  /// No description provided for @welcomeMoreTextDesktop.
  ///
  /// In fr, this message translates to:
  /// **'Thèmes, égaliseur, paroles, mini lecteur toujours au premier plan, réveil en musique, enregistrement des radios et pochettes à choisir sur internet ou sur ton disque.'**
  String get welcomeMoreTextDesktop;

  /// No description provided for @welcomeMoreTextAndroid.
  ///
  /// In fr, this message translates to:
  /// **'Thèmes, égaliseur, paroles, réveil en musique, écoute hors ligne et pochettes à choisir sur internet ou dans ton téléphone.'**
  String get welcomeMoreTextAndroid;

  /// No description provided for @welcomeSelection.
  ///
  /// In fr, this message translates to:
  /// **'Une sélection de radios et de podcasts t\'attend pour commencer : garde, change ou supprime ce que tu veux.'**
  String get welcomeSelection;

  /// No description provided for @welcomeAsksTitle.
  ///
  /// In fr, this message translates to:
  /// **'Ce que Player te demandera, et pourquoi'**
  String get welcomeAsksTitle;

  /// No description provided for @welcomeAsksText.
  ///
  /// In fr, this message translates to:
  /// **'Player ne demande un accès qu\'au moment où il en a besoin. Tu peux tout refuser : seule la fonction concernée sera indisponible.'**
  String get welcomeAsksText;

  /// No description provided for @welcomeFoldersTitle.
  ///
  /// In fr, this message translates to:
  /// **'Dossiers de musique'**
  String get welcomeFoldersTitle;

  /// No description provided for @welcomeFoldersText.
  ///
  /// In fr, this message translates to:
  /// **'Player ne lit que les dossiers que tu choisis, jamais le reste de ton appareil.'**
  String get welcomeFoldersText;

  /// No description provided for @welcomeNotificationsTitle.
  ///
  /// In fr, this message translates to:
  /// **'Notifications'**
  String get welcomeNotificationsTitle;

  /// No description provided for @welcomeNotificationsText.
  ///
  /// In fr, this message translates to:
  /// **'Pour la lecture en arrière-plan, le réveil et les nouveaux épisodes.'**
  String get welcomeNotificationsText;

  /// No description provided for @welcomePasswordsTitle.
  ///
  /// In fr, this message translates to:
  /// **'Comptes'**
  String get welcomePasswordsTitle;

  /// No description provided for @welcomePasswordsText.
  ///
  /// In fr, this message translates to:
  /// **'Si tu connectes Nextcloud ou un serveur Subsonic, l\'accès est rangé, chiffré, dans le coffre-fort du système.'**
  String get welcomePasswordsText;

  /// No description provided for @welcomeNoTracking.
  ///
  /// In fr, this message translates to:
  /// **'Ni compte, ni publicité, ni statistiques. Player ne contacte internet que pour ce que tu écoutes et pour tes recherches de radios (radio-browser.info), de podcasts, de pochettes (Apple, Deezer, MusicBrainz) et de paroles.'**
  String get welcomeNoTracking;

  /// No description provided for @welcomeStartTitle.
  ///
  /// In fr, this message translates to:
  /// **'Par où commencer ?'**
  String get welcomeStartTitle;

  /// No description provided for @welcomeStartText.
  ///
  /// In fr, this message translates to:
  /// **'Tout reste possible plus tard, depuis chaque onglet et les Réglages.'**
  String get welcomeStartText;

  /// No description provided for @welcomeSearchRadio.
  ///
  /// In fr, this message translates to:
  /// **'Chercher une radio'**
  String get welcomeSearchRadio;

  /// No description provided for @welcomeSearchRadioText.
  ///
  /// In fr, this message translates to:
  /// **'Dans l\'annuaire mondial'**
  String get welcomeSearchRadioText;

  /// No description provided for @welcomeAddMusic.
  ///
  /// In fr, this message translates to:
  /// **'Ajouter ma musique'**
  String get welcomeAddMusic;

  /// No description provided for @welcomeAddMusicTextDesktop.
  ///
  /// In fr, this message translates to:
  /// **'Un dossier de l\'ordinateur, d\'un disque ou synchronisé'**
  String get welcomeAddMusicTextDesktop;

  /// No description provided for @welcomeAddMusicTextAndroid.
  ///
  /// In fr, this message translates to:
  /// **'Un dossier du téléphone ou de la carte SD'**
  String get welcomeAddMusicTextAndroid;

  /// No description provided for @welcomeNextcloudText.
  ///
  /// In fr, this message translates to:
  /// **'Lue en direct, sans rien télécharger'**
  String get welcomeNextcloudText;

  /// No description provided for @welcomeOtherClouds.
  ///
  /// In fr, this message translates to:
  /// **'OneDrive, Google Drive…'**
  String get welcomeOtherClouds;

  /// No description provided for @welcomeOtherCloudsText.
  ///
  /// In fr, this message translates to:
  /// **'Comment écouter ta musique qui s\'y trouve'**
  String get welcomeOtherCloudsText;

  /// No description provided for @welcomeSubsonicText.
  ///
  /// In fr, this message translates to:
  /// **'Ta collection ou ton serveur'**
  String get welcomeSubsonicText;

  /// No description provided for @welcomePodcastText.
  ///
  /// In fr, this message translates to:
  /// **'Dans l\'annuaire Apple Podcasts'**
  String get welcomePodcastText;

  /// No description provided for @seeWelcomeAgain.
  ///
  /// In fr, this message translates to:
  /// **'Revoir l\'accueil'**
  String get seeWelcomeAgain;

  /// No description provided for @hiResBadge.
  ///
  /// In fr, this message translates to:
  /// **'Hi-Res sans perte'**
  String get hiResBadge;

  /// No description provided for @losslessBadge.
  ///
  /// In fr, this message translates to:
  /// **'Sans perte'**
  String get losslessBadge;

  /// No description provided for @soundQuality.
  ///
  /// In fr, this message translates to:
  /// **'Qualité du son : {quality}'**
  String soundQuality(String quality);

  /// No description provided for @miniPlayer.
  ///
  /// In fr, this message translates to:
  /// **'Mini lecteur'**
  String get miniPlayer;

  /// No description provided for @miniPlayerShortcut.
  ///
  /// In fr, this message translates to:
  /// **'Mini lecteur (Ctrl+Maj+M)'**
  String get miniPlayerShortcut;

  /// No description provided for @miniPlayerHelp.
  ///
  /// In fr, this message translates to:
  /// **'Une petite fenêtre avec la pochette et les boutons de lecture. Ctrl+Maj+M pour y aller et revenir.'**
  String get miniPlayerHelp;

  /// No description provided for @alwaysOnTop.
  ///
  /// In fr, this message translates to:
  /// **'Toujours au premier plan'**
  String get alwaysOnTop;

  /// No description provided for @alwaysOnTopHelp.
  ///
  /// In fr, this message translates to:
  /// **'Le mini lecteur reste au-dessus des autres fenêtres.'**
  String get alwaysOnTopHelp;

  /// No description provided for @backToBigWindow.
  ///
  /// In fr, this message translates to:
  /// **'Revenir à la grande fenêtre (Échap)'**
  String get backToBigWindow;

  /// No description provided for @recordCrate.
  ///
  /// In fr, this message translates to:
  /// **'Bac à vinyles'**
  String get recordCrate;

  /// No description provided for @showAsRecords.
  ///
  /// In fr, this message translates to:
  /// **'Afficher dans le bac à vinyles'**
  String get showAsRecords;

  /// No description provided for @records.
  ///
  /// In fr, this message translates to:
  /// **'Vinyles'**
  String get records;

  /// No description provided for @grid.
  ///
  /// In fr, this message translates to:
  /// **'Grille'**
  String get grid;

  /// No description provided for @recordCrateHint.
  ///
  /// In fr, this message translates to:
  /// **'poser le disque sur la platine'**
  String get recordCrateHint;

  /// No description provided for @recordCrateHelp.
  ///
  /// In fr, this message translates to:
  /// **'Comment utiliser le bac à vinyles'**
  String get recordCrateHelp;

  /// No description provided for @recordPosition.
  ///
  /// In fr, this message translates to:
  /// **'{position} sur {count}'**
  String recordPosition(int position, int count);

  /// No description provided for @seeTracks.
  ///
  /// In fr, this message translates to:
  /// **'Voir les morceaux'**
  String get seeTracks;

  /// No description provided for @tracksUnavailable.
  ///
  /// In fr, this message translates to:
  /// **'Morceaux indisponibles'**
  String get tracksUnavailable;

  /// No description provided for @tracksUnavailableHelp.
  ///
  /// In fr, this message translates to:
  /// **'Player n\'a pas pu lire les morceaux de cet album. Vérifie ta connexion, puis réessaie.'**
  String get tracksUnavailableHelp;

  /// No description provided for @lookingForAlbums.
  ///
  /// In fr, this message translates to:
  /// **'Recherche de tes albums…'**
  String get lookingForAlbums;

  /// No description provided for @noAlbumsInFolders.
  ///
  /// In fr, this message translates to:
  /// **'Aucun album trouvé dans tes dossiers.'**
  String get noAlbumsInFolders;

  /// No description provided for @newRecordCrate.
  ///
  /// In fr, this message translates to:
  /// **'Nouveau : le bac à vinyles'**
  String get newRecordCrate;

  /// No description provided for @newRecordCrateText.
  ///
  /// In fr, this message translates to:
  /// **'Feuillette tes albums comme chez un disquaire.'**
  String get newRecordCrateText;

  /// No description provided for @yourRecordCrate.
  ///
  /// In fr, this message translates to:
  /// **'Ton bac à vinyles'**
  String get yourRecordCrate;

  /// No description provided for @crateFlip.
  ///
  /// In fr, this message translates to:
  /// **'Feuillette'**
  String get crateFlip;

  /// No description provided for @crateFlipText.
  ///
  /// In fr, this message translates to:
  /// **'Glisse un doigt de haut en bas sur les pochettes, ou de bas en haut.'**
  String get crateFlipText;

  /// No description provided for @crateJump.
  ///
  /// In fr, this message translates to:
  /// **'Saute à un artiste'**
  String get crateJump;

  /// No description provided for @crateJumpText.
  ///
  /// In fr, this message translates to:
  /// **'Fais glisser ton doigt sur les lettres, à droite.'**
  String get crateJumpText;

  /// No description provided for @cratePlay.
  ///
  /// In fr, this message translates to:
  /// **'Écoute un disque'**
  String get cratePlay;

  /// No description provided for @cratePlayText.
  ///
  /// In fr, this message translates to:
  /// **'Touche la pochette de devant : le disque se pose sur la platine.'**
  String get cratePlayText;

  /// No description provided for @cratePick.
  ///
  /// In fr, this message translates to:
  /// **'Choisis un morceau'**
  String get cratePick;

  /// No description provided for @cratePickText.
  ///
  /// In fr, this message translates to:
  /// **'Touche la liste, à côté du titre de l\'album.'**
  String get cratePickText;

  /// No description provided for @crateBack.
  ///
  /// In fr, this message translates to:
  /// **'Reviens à la grille'**
  String get crateBack;

  /// No description provided for @crateBackText.
  ///
  /// In fr, this message translates to:
  /// **'Touche « Grille », en haut à droite.'**
  String get crateBackText;

  /// No description provided for @crateStart.
  ///
  /// In fr, this message translates to:
  /// **'Commencer'**
  String get crateStart;

  /// No description provided for @close.
  ///
  /// In fr, this message translates to:
  /// **'Fermer'**
  String get close;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'fr'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'fr':
      return AppLocalizationsFr();
  }

  throw FlutterError(
      'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
      'an issue with the localizations generation tool. Please file an issue '
      'on GitHub with a reproducible sample app and the gen-l10n configuration '
      'that was used.');
}
