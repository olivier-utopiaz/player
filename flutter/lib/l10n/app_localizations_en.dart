// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String alarmToday(Object time) {
    return 'today at $time';
  }

  @override
  String alarmTomorrow(Object time) {
    return 'tomorrow at $time';
  }

  @override
  String alarmWeekday(Object day, Object time) {
    return '$day at $time';
  }

  @override
  String get alarm => 'Alarm';

  @override
  String get musicAlarm => 'Music alarm';

  @override
  String nextAlarm(Object when) {
    return 'Next alarm $when';
  }

  @override
  String get repeat => 'Repeat';

  @override
  String get alarmNoDay => 'No day selected: the alarm will ring only once.';

  @override
  String get radio => 'Radio';

  @override
  String get gradualVolume => 'Gradual volume';

  @override
  String get alarmHelp =>
      'Leave Player open (or in the background) so it can ring, and keep your device plugged in overnight. The alarm volume follows your device\'s volume: check it before going to sleep.';

  @override
  String get albums => 'Albums';

  @override
  String get addMusicFolder => 'Add your music folder';

  @override
  String get addMusicFolderHelpWindows =>
      'Choose the folder where your albums are stored, by genre, artist, then album: on the computer, on a drive, or a folder synced by OneDrive, Google Drive, iCloud or Dropbox. Your Nextcloud can also be streamed directly, without downloading anything.';

  @override
  String get addMusicFolderHelpLinux =>
      'Choose the folder where your albums are stored, by genre, artist, then album: on the computer, on a drive, or a synced folder (Nextcloud client, rclone, Insync…). Your Nextcloud can also be streamed directly, without downloading anything.';

  @override
  String get addMusicFolderHelpAndroid =>
      'Choose the folder on the phone or SD card where your albums are stored, by genre, artist, then album. Your Nextcloud can also be streamed directly, without downloading anything.';

  @override
  String get otherCloudsQuestion => 'What about OneDrive, Google Drive…?';

  @override
  String get chooseFolder => 'Choose a folder';

  @override
  String get connectNextcloud => 'Connect Nextcloud';

  @override
  String get addFolder => 'Add a folder';

  @override
  String get addNextcloud => 'Add Nextcloud';

  @override
  String get musicSources => 'Music sources';

  @override
  String get musicSourcesSubtitle =>
      'Folders, Nextcloud, Bandcamp or Subsonic, other clouds';

  @override
  String get musicSourcesHelp =>
      'Everything Player reads in the Albums tab. Add as many sources as you like.';

  @override
  String get sourcesPhoneFolders => 'Folders on the phone';

  @override
  String get sourcesComputerFolders => 'Folders on the computer';

  @override
  String get sourcesNoFolder => 'No folder yet.';

  @override
  String get sourcesNextcloud => 'Nextcloud, streamed directly';

  @override
  String get sourcesNoNextcloud =>
      'Not connected yet. Player plays your albums from your Nextcloud without downloading them.';

  @override
  String get sourcesOtherClouds => 'OneDrive, Google Drive and others';

  @override
  String get cloudHelpWindows =>
      'Install your service\'s app on the computer (OneDrive, Google Drive for desktop, iCloud for Windows, Dropbox, kDrive…): it creates a synced folder. Then choose that folder with “Add a folder”. Keep your music available offline so it starts without waiting.';

  @override
  String get cloudHelpLinux =>
      'OneDrive and Google Drive have no official Linux app. Sync your music to a folder with a tool such as rclone or Insync, then choose that folder with “Add a folder”. For Nextcloud, the simplest is to connect it directly above.';

  @override
  String get cloudHelpAndroid =>
      'On Android, Player can only open folders on the phone or SD card. The Google Drive and OneDrive apps don\'t create a folder on the phone: first copy your music to the phone, or sync it with an app such as FolderSync or Autosync, then choose that folder with “Add a folder”. For Nextcloud, no need: connect it directly above.';

  @override
  String get emptyFolder => 'This folder contains no tracks or subfolders.';

  @override
  String get changeCover => 'Change cover';

  @override
  String trackCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tracks',
      one: '$count track',
    );
    return '$_temp0';
  }

  @override
  String listenedFor(Object time) {
    return 'Listened $time';
  }

  @override
  String get nowPlaying => 'Now playing';

  @override
  String get play => 'Play';

  @override
  String get shuffle => 'Shuffle';

  @override
  String listAnd(Object first, Object last) {
    return '$first and $last';
  }

  @override
  String get lossless => ' · lossless';

  @override
  String get remove => 'Remove';

  @override
  String get removeFolderHelp =>
      'Removing a folder does not delete any files: Player simply stops reading it.';

  @override
  String get removeFolder => 'Remove a folder…';

  @override
  String removeFolderQuestion(String name) {
    return 'Remove “$name”?';
  }

  @override
  String get chapters => 'Chapters';

  @override
  String chapterN(Object number) {
    return 'Chapter $number';
  }

  @override
  String get musicPermissionDenied =>
      'Player isn\'t allowed to read your music. Allow it in Android settings.';

  @override
  String get chooseMusicFolder => 'Choose your music folder';

  @override
  String get radios => 'Radios';

  @override
  String get podcasts => 'Podcasts';

  @override
  String get forYou => 'My listening';

  @override
  String get settings => 'Settings';

  @override
  String get recordings => 'Recordings';

  @override
  String get recordingInProgress => 'Recording in progress';

  @override
  String get recordOrSchedule => 'Record or schedule a show';

  @override
  String showCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count shows',
      one: '$count show',
    );
    return '$_temp0';
  }

  @override
  String get heardOnRadio => 'Heard on the radio';

  @override
  String get heardOnRadioHelp =>
      'Tracks played on your radios are logged here, with the time and the station. One gesture is enough to find them in Spotify or Apple Music.';

  @override
  String get followedArtists => 'Followed artists';

  @override
  String get manage => 'Manage';

  @override
  String get followedArtistsHelp =>
      'Tap a track in the log, then “Follow the artist”: Player lets you know when they play on one of your favorite Radio France stations (FIP, Inter, Mouv\'…), as long as the app is open.';

  @override
  String get seeAll => 'See all';

  @override
  String yourYear(Object year) {
    return 'YOUR YEAR $year';
  }

  @override
  String get yourTurn => 'Your turn to play';

  @override
  String get listeningTimeHere => 'Your listening time will show up here.';

  @override
  String listeningOverDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'of listening, over $count days',
      one: 'of listening, over $count day',
    );
    return '$_temp0';
  }

  @override
  String get openInSpotify => 'Open in Spotify';

  @override
  String get openInAppleMusic => 'Open in Apple Music';

  @override
  String unfollowArtist(Object artist) {
    return 'Unfollow $artist';
  }

  @override
  String followArtist(Object artist) {
    return 'Follow $artist';
  }

  @override
  String listenTo(Object name) {
    return 'Listen to $name';
  }

  @override
  String get copy => 'Copy';

  @override
  String heardOnShare(Object title, Object artist, Object station) {
    return '“$title” by $artist, heard on $station';
  }

  @override
  String get removeFromLog => 'Remove from log';

  @override
  String get today => 'Today';

  @override
  String get yesterday => 'Yesterday';

  @override
  String get log => 'Log';

  @override
  String get clearLogQuestion => 'Clear the whole log?';

  @override
  String get cancel => 'Cancel';

  @override
  String get clear => 'Clear';

  @override
  String get clearLog => 'Clear log';

  @override
  String get searchLogHint => 'Artist, title or radio';

  @override
  String get emptyLog => 'Empty log';

  @override
  String get emptyLogHelp =>
      'Listen to a radio: its tracks will be logged here.';

  @override
  String get notHeardYet => 'Not heard yet';

  @override
  String playCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count plays',
      one: '$count play',
    );
    return '$_temp0';
  }

  @override
  String get unfollow => 'Unfollow';

  @override
  String get followWatchHelp =>
      'Player checks your favorite Radio France stations every 90 seconds, as long as it\'s open. For other radios, the artist is spotted while you listen to them.';

  @override
  String get yourListening => 'Your listening';

  @override
  String get artists => 'Artists';

  @override
  String get statsPrivate =>
      'These numbers stay on your device: Player doesn\'t send them anywhere.';

  @override
  String get morningAlbumCard => '☀️ Morning album · prepare your Threads post';

  @override
  String get morningIntroDefault => 'Good morning, Threads friends ☀️';

  @override
  String morningAlbumLine(Object title, Object artist, Object year) {
    return 'This morning\'s album: “$title” by $artist$year.';
  }

  @override
  String get yourMorningGreeting => 'Your morning greeting';

  @override
  String get save => 'Save';

  @override
  String get morningAlbum => 'Morning album';

  @override
  String get editGreeting => 'Edit the greeting';

  @override
  String get morningAlbumPoster => '☀️  MORNING ALBUM';

  @override
  String get yourPost => 'Your post';

  @override
  String characterCount(Object count) {
    return '$count / 500 characters';
  }

  @override
  String get postOnThreads => 'Post on Threads';

  @override
  String get textCopied => 'Text copied.';

  @override
  String get copyText => 'Copy text';

  @override
  String get postHelp => '“Post” opens Threads with the text ready.';

  @override
  String get episodeToday => 'TODAY';

  @override
  String get episodeYesterday => 'YESTERDAY';

  @override
  String episodeDaysAgo(int count) {
    return '$count DAYS AGO';
  }

  @override
  String get episode => 'Episode';

  @override
  String creditTrack(Object number) {
    return 'Track $number';
  }

  @override
  String creditTrackCount(int count) {
    return '$count tracks';
  }

  @override
  String creditTracks(Object list, Object last) {
    return 'Tracks $list and $last';
  }

  @override
  String get creditGroupProduction => 'Production';

  @override
  String get creditGroupWriting => 'Writing';

  @override
  String get creditGroupMusicians => 'Musicians';

  @override
  String get creditGroupSound => 'Sound';

  @override
  String get creditGroupArtwork => 'Artwork';

  @override
  String creditAssistant(Object role) {
    return 'Assistant $role';
  }

  @override
  String creditCo(Object role) {
    return 'Co-$role';
  }

  @override
  String get creditProduction => 'Production';

  @override
  String get creditExecutiveProduction => 'Executive production';

  @override
  String get creditEngineer => 'Sound engineer';

  @override
  String get creditRecording => 'Recording';

  @override
  String get creditMix => 'Mixing';

  @override
  String get creditMastering => 'Mastering';

  @override
  String get creditAudio => 'Audio engineer';

  @override
  String get creditProgramming => 'Programming';

  @override
  String get creditInstruments => 'Instruments';

  @override
  String get creditVocals => 'Vocals';

  @override
  String get creditPerformer => 'Performer';

  @override
  String get creditOrchestra => 'Orchestra';

  @override
  String get creditConductor => 'Conductor';

  @override
  String get creditComposer => 'Composer';

  @override
  String get creditLyricist => 'Lyricist';

  @override
  String get creditWriter => 'Writer';

  @override
  String get creditArranger => 'Arranger';

  @override
  String get creditOrchestrator => 'Orchestrator';

  @override
  String get creditArtDirection => 'Art direction';

  @override
  String get creditDesign => 'Design';

  @override
  String get creditPhotography => 'Photography';

  @override
  String get creditIllustration => 'Illustration';

  @override
  String get credits => 'Credits';

  @override
  String get searchingCredits => 'Looking up the release date and credits…';

  @override
  String get release => 'Release';

  @override
  String get label => 'Label';

  @override
  String get albumNotFoundMb =>
      'Album not found in MusicBrainz. Check the folder name (Artist › Album).';

  @override
  String get noCreditsYet =>
      'No detailed credits for this album in MusicBrainz yet. The database is collaborative: you can add them there.';

  @override
  String seeAllCredits(int count) {
    return 'See all $count credits';
  }

  @override
  String get seeOnMusicBrainz => 'See on MusicBrainz';

  @override
  String get coverSaveFailed =>
      'Couldn\'t save this cover. Check your connection.';

  @override
  String get chooseCover => 'Choose cover';

  @override
  String get artistAndAlbum => 'Artist and album';

  @override
  String get saveInAlbumFolder => 'Save in the album folder';

  @override
  String get saveInAlbumFolderHelp =>
      'Adds cover.jpg: your other players benefit too.';

  @override
  String get noCoverFound => 'No cover found. Try another search.';

  @override
  String get imageUnusable =>
      'This image couldn\'t be used. Choose a JPEG or PNG.';

  @override
  String get coverChosenForPlayer => 'Cover chosen for Player';

  @override
  String get coverFromFeed => 'Cover from the RSS feed';

  @override
  String get podcastName => 'Podcast name';

  @override
  String get imageFromDevice => 'Image from device';

  @override
  String get imageFromFeed => 'Image from feed';

  @override
  String get noImageFound => 'No image found. Try another search.';

  @override
  String get ncNoServer =>
      'No Nextcloud server responds at this address. Check it (for example cloud.example.com).';

  @override
  String get ncTimeout => 'The connection wasn\'t approved in time. Try again.';

  @override
  String get ncValidate => 'Approve the connection in your browser';

  @override
  String get ncValidateHelp =>
      'Sign in to Nextcloud, tap “Grant access”, then come back to Player.';

  @override
  String get ncTitle => 'Stream your music';

  @override
  String get ncHelp =>
      'Player plays your albums from your Nextcloud without downloading them first. You sign in through your browser: Player never sees your password.';

  @override
  String get ncServerHint => 'cloud.example.com';

  @override
  String get continueButton => 'Continue';

  @override
  String chooseNamed(Object name) {
    return 'Choose “$name”';
  }

  @override
  String get ncFolderHelp =>
      'The folder that contains your genres, artists or albums';

  @override
  String get open => 'Open';

  @override
  String get alertsChannel => 'Alerts';

  @override
  String get alertsChannelHelp => 'Followed artists, new episodes, recordings';

  @override
  String artistOnStation(Object artist, Object station) {
    return '$artist is playing on $station';
  }

  @override
  String artistOnStationBody(Object title) {
    return '“$title”. Tap to listen.';
  }

  @override
  String get playback => 'Playback';

  @override
  String get chooseSomething =>
      'Choose a radio, an album or a podcast to get started.';

  @override
  String get minimizeEsc => 'Minimize (Esc)';

  @override
  String get removeFromFavorites => 'Remove from favorites';

  @override
  String get addToFavorites => 'Add to favorites';

  @override
  String get moreOptions => 'More options';

  @override
  String get addToMyRadios => 'Add to my radios';

  @override
  String get episodeNotes => 'Episode notes';

  @override
  String get markAsPlayed => 'Mark as played';

  @override
  String get morningAlbumMenu => '☀️ Morning album';

  @override
  String get stopRecording => 'Stop recording';

  @override
  String get recordOneHour => 'Record 1 hour';

  @override
  String get record => 'Record';

  @override
  String get back15 => 'Back 15 seconds';

  @override
  String get previous => 'Previous';

  @override
  String get pause => 'Pause';

  @override
  String get listen => 'Play';

  @override
  String get forward30 => 'Forward 30 seconds';

  @override
  String get next => 'Next';

  @override
  String get speedAndEffects => 'Speed and effects';

  @override
  String get speed => 'Speed';

  @override
  String get sleepTimer => 'Sleep timer';

  @override
  String get upNext => 'Up next';

  @override
  String get skipSilence => 'Skip silences';

  @override
  String get voiceBoost => 'Voice boost';

  @override
  String get turnOffTimer => 'Turn off timer';

  @override
  String get endOfEpisode => 'At the end of the episode';

  @override
  String get endOfTrack => 'At the end of the track';

  @override
  String inMinutes(int count) {
    return 'In $count minutes';
  }

  @override
  String get timerEnd => 'End';

  @override
  String get recBadge => 'REC';

  @override
  String get liveBadge => 'LIVE';

  @override
  String get chapter => 'Chapter';

  @override
  String downloadFailed(Object title) {
    return 'Couldn\'t download $title.';
  }

  @override
  String get liveRadio => 'Live radio';

  @override
  String notResponding(Object name) {
    return '$name isn\'t responding right now.';
  }

  @override
  String importedPodcasts(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count podcasts imported.',
      one: '$count podcast imported.',
      zero: 'No new podcasts in this file.',
    );
    return '$_temp0';
  }

  @override
  String get importOpml => 'Import an OPML file';

  @override
  String get searchPodcast => 'Search for a podcast';

  @override
  String get noPodcastsYet => 'No podcasts yet';

  @override
  String get noPodcastsHelp =>
      'Search for a podcast in the Apple Podcasts directory, or import your subscriptions from Player for Mac or another app (.opml file).';

  @override
  String get resume => 'Resume';

  @override
  String get myPodcasts => 'My podcasts';

  @override
  String get newEpisodes => 'New episodes';

  @override
  String get upToDate => 'You\'re all caught up: no new episodes to play.';

  @override
  String timeLeft(Object time) {
    return '$time left';
  }

  @override
  String get played => 'Played';

  @override
  String get options => 'Options';

  @override
  String get downloadOffline => 'Download for offline listening';

  @override
  String get removeFromDevice => 'Remove from device';

  @override
  String get markAsUnplayed => 'Mark as unplayed';

  @override
  String get theme => 'Topic';

  @override
  String get newTheme => 'New topic';

  @override
  String get feedTheme => 'Go back to the feed\'s topic';

  @override
  String get podcastNotFound => 'Podcast not found.';

  @override
  String unsubscribeQuestion(Object title) {
    return 'Unsubscribe from $title?';
  }

  @override
  String get unsubscribe => 'Unsubscribe';

  @override
  String get autoDownloadNew => 'Download new episodes';

  @override
  String get alertNewEpisodes => 'Notify me of new episodes';

  @override
  String get changeTheme => 'Change topic';

  @override
  String get markAllPlayed => 'Mark all as played';

  @override
  String get playLatest => 'Play the latest episode';

  @override
  String get all => 'All';

  @override
  String get unplayed => 'Unplayed';

  @override
  String get allPlayed => 'All episodes have been played.';

  @override
  String get podcastSearchHint => 'Podcast, show, author';

  @override
  String get subscribed => 'Subscribed';

  @override
  String get subscribe => 'Subscribe';

  @override
  String importedRadios(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count radios imported.',
      one: '$count radio imported.',
      zero: 'No new radios in this file.',
    );
    return '$_temp0';
  }

  @override
  String get showAsList => 'Show as list';

  @override
  String get showAsGrid => 'Show as grid';

  @override
  String get importPlaylist => 'Import a playlist';

  @override
  String get addRadio => 'Add a radio';

  @override
  String get noRadiosYet => 'No radios yet';

  @override
  String get noRadiosHelp =>
      'Search more than 50,000 radios in the Search tab, import the playlist from Player for Mac or VLC (.xspf, .m3u), or add a web radio with its address.';

  @override
  String get filterRadios => 'Filter my radios';

  @override
  String get favorites => 'Favorites';

  @override
  String get organize => 'Organize';

  @override
  String get myFavorites => 'My favorites';

  @override
  String get noFavorites => 'No favorites';

  @override
  String get noFavoritesHelp =>
      'Tap the star in the full player, or press and hold a radio.';

  @override
  String get favoritesOrderHelp =>
      'Drag a radio to change the order. The first one is the default for the alarm.';

  @override
  String get edit => 'Edit';

  @override
  String get delete => 'Delete';

  @override
  String get newRadio => 'New radio';

  @override
  String get name => 'Name';

  @override
  String get streamAddress => 'Stream address (https://…)';

  @override
  String get categoryHint => 'Category (e.g. FIP, Hip-Hop, England)';

  @override
  String get styleOptional => 'Style (optional)';

  @override
  String get logoOptional => 'Logo address (optional)';

  @override
  String get logoHelp => 'Without a logo, Player shows the radio\'s initials.';

  @override
  String get ideaClassical => 'Classical';

  @override
  String get search => 'Search';

  @override
  String get radioSearchHint => 'Name, city or style';

  @override
  String get noRadioFound => 'No radio found.';

  @override
  String get radioBrowserHelp =>
      'More than 50,000 radios from all over the world, thanks to the free radio-browser.info directory.';

  @override
  String get alreadyInMyRadios => 'Already in my radios';

  @override
  String get recording => 'Recording';

  @override
  String get alreadyRecording => 'A recording is already in progress.';

  @override
  String hlsNotSupported(Object name) {
    return '$name streams in small chunks (HLS): Player can\'t record it yet.';
  }

  @override
  String get recordingStoppedNoResponse =>
      'The recording stopped: the radio is no longer responding.';

  @override
  String get recordingStopped => 'The recording stopped.';

  @override
  String recordingOf(Object name) {
    return 'Recording $name';
  }

  @override
  String recordingStartsNow(int count) {
    return 'It starts now, for $count minutes.';
  }

  @override
  String get scheduleRecording => 'Schedule a recording';

  @override
  String get noRecordings => 'No recordings';

  @override
  String get noRecordingsHelp =>
      'Record a show while you listen to it (full player menu), or schedule it like a VCR.';

  @override
  String get schedule => 'Schedule';

  @override
  String megabytes(Object size) {
    return '$size MB';
  }

  @override
  String get stop => 'Stop';

  @override
  String get scheduled => 'Scheduled';

  @override
  String get recorded => 'Recorded';

  @override
  String get recordingsHelp =>
      'The files are in Player\'s folder, under “Enregistrements”. For a scheduled recording, leave Player open.';

  @override
  String get duration => 'Duration';

  @override
  String get period7Days => '7 days';

  @override
  String get periodThisMonth => 'This month';

  @override
  String get periodThisYear => 'This year';

  @override
  String newEpisode(Object title) {
    return 'New episode: $title';
  }

  @override
  String get connecting => 'Connecting…';

  @override
  String get retry => 'Retry';

  @override
  String get fullPlayer => 'Full player';

  @override
  String get language => 'Language';

  @override
  String get playerLanguage => 'Player language';

  @override
  String get systemLanguage => 'System language';

  @override
  String get alarmAndTimer => 'Alarm and sleep timer';

  @override
  String get off => 'Off';

  @override
  String get sleepTimerHelp =>
      'The sleep timer (moon) is set from the full player: it stops playback after a few minutes or at the end of the episode, with a fade-out.';

  @override
  String get newEpisodesHelp =>
      'An alert when a podcast you follow publishes an episode';

  @override
  String keptPerPodcast(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count episodes kept per podcast',
      one: '$count episode kept per podcast',
    );
    return '$_temp0';
  }

  @override
  String get forAutoDownload => 'For automatic downloads';

  @override
  String get offlineListening => 'Offline listening';

  @override
  String megabytesUsed(Object size) {
    return '$size MB used';
  }

  @override
  String get deleteAll => 'Delete all';

  @override
  String get autoDownloadHelp =>
      'Automatic download is turned on podcast by podcast, from its menu. Played episodes are removed from the device. New episodes are checked while Player is open.';

  @override
  String get resetListening => 'Reset my listening time';

  @override
  String get resetListeningQuestion => 'Reset your listening time?';

  @override
  String get reset => 'Reset';

  @override
  String get myRadiosAndPodcasts => 'My radios and podcasts';

  @override
  String get importRadioPlaylist => 'Import a radio playlist';

  @override
  String get playlistFormats => '.xspf (Player for Mac, VLC), .m3u';

  @override
  String radiosImportedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count radios imported.',
      one: '$count radio imported.',
    );
    return '$_temp0';
  }

  @override
  String get playerFolder => 'Player\'s folder';

  @override
  String get playerFolderHelp =>
      'Your radios (radios.xspf) and podcasts (podcasts.opml) are saved in this folder, in the same format as Player for Mac and VLC.';

  @override
  String get githubProject => 'The project on GitHub';

  @override
  String get reportBug => 'Report a bug';

  @override
  String get shareIdea => 'Share an idea on Discord';

  @override
  String get version => 'Version';

  @override
  String versionBeta(String version, Object os) {
    return '$version · $os';
  }

  @override
  String get aboutPlayer =>
      'Player is free software under the GNU GPL v3 license, created by Olivier with Claude (Anthropic). No account, no ads, no tracking: your log and listening time stay on your device.';

  @override
  String get copyrightTitle => 'Copyright and use';

  @override
  String get copyrightNoContent =>
      'Player is an audio player. It does not broadcast, host or redistribute any content: radio stations and podcasts are played directly from the public streams their publishers put online, and the albums played are the ones you already own, on your device or on your own servers.';

  @override
  String get copyrightOwnFiles =>
      'You alone are responsible for the files you play with Player and where they come from. Player\'s publisher has no way to check these files and cannot be held responsible for playing content obtained unlawfully, such as pirated albums.';

  @override
  String get copyrightRights =>
      'Copyright and related rights for the programs you listen to belong to their publishers: radio stations and podcast creators handle the permissions needed to broadcast them (for music, notably with collecting societies such as SACEM in France). Station and podcast names, logos and trademarks belong to their respective owners and are shown only to identify the sources; their presence in Player does not imply any official partnership.';

  @override
  String get copyrightNoBypass =>
      'Player does not bypass any technical protection or geographic restriction: if a source is not available in your country or requires permission, it stays inaccessible.';

  @override
  String get copyrightRecording =>
      'The radio recording feature is for strictly personal use, under the private copy exception of the French Intellectual Property Code (article L.122-5), from a lawful source. Recordings must not be shared, uploaded or broadcast publicly.';

  @override
  String get copyrightPrivacy =>
      'Player collects no personal data: no account, no ads, no tracking. Your listening stays on your device.';

  @override
  String get dataRadios => 'Radios';

  @override
  String get dataMyAdditions => 'My additions';

  @override
  String get dataImported => 'Imported';

  @override
  String get dataOthers => 'Others';

  @override
  String get themeArts => 'Arts';

  @override
  String get themeBusiness => 'Business';

  @override
  String get themeComedy => 'Comedy';

  @override
  String get themeEducation => 'Education';

  @override
  String get themeFiction => 'Fiction';

  @override
  String get themeGovernment => 'Government';

  @override
  String get themeHealth => 'Health & Fitness';

  @override
  String get themeHistory => 'History';

  @override
  String get themeKids => 'Kids & Family';

  @override
  String get themeLeisure => 'Leisure';

  @override
  String get themeMusic => 'Music';

  @override
  String get themeNews => 'News';

  @override
  String get themeReligion => 'Religion & Spirituality';

  @override
  String get themeScience => 'Science';

  @override
  String get themeSociety => 'Society & Culture';

  @override
  String get themeCulture => 'Culture';

  @override
  String get themeSports => 'Sports';

  @override
  String get themeTechnology => 'Technology';

  @override
  String get themeTrueCrime => 'True Crime';

  @override
  String get themeTvFilm => 'TV & Film';

  @override
  String get themeVideoGames => 'Video Games';

  @override
  String get bandcampOrSubsonic => 'Bandcamp or Subsonic';

  @override
  String get eqFlat => 'Flat';

  @override
  String get eqVoice => 'Voice (podcasts, talk radio)';

  @override
  String get eqClassical => 'Classical';

  @override
  String get eqElectro => 'Electro';

  @override
  String get eqBass => 'Bass boost';

  @override
  String get eqSoft => 'Softer treble';

  @override
  String get eqSmall => 'Small speakers';

  @override
  String get eqNight => 'Low-volume listening';

  @override
  String get equalizer => 'Equalizer';

  @override
  String get eqNotOnWindows =>
      'The equalizer isn\'t available on Windows yet: it works on Android and Linux.';

  @override
  String get eqPreset => 'Preset';

  @override
  String get eqCustom => 'Custom';

  @override
  String get eqSimple => 'Simple';

  @override
  String get eqTenBands => '10 bands';

  @override
  String get eqAndroidHelp =>
      'Player sets Android\'s equalizer, which often has 5 bands: the 10 sliders are mapped to them as closely as possible. ';

  @override
  String get eqVolumeHelp =>
      'The volume drops a little when bands are raised, so the sound doesn\'t distort.';

  @override
  String get eqBassBand => 'Bass';

  @override
  String get eqMids => 'Mids';

  @override
  String get eqTreble => 'Treble';

  @override
  String get lyricsFromFile => 'Lyrics: .lrc file';

  @override
  String get lyricsFromLrclib => 'Lyrics: LRCLIB';

  @override
  String get noLyrics => 'No lyrics found for this track.';

  @override
  String get noLyricsHelp => 'Try again later: new lyrics are added regularly.';

  @override
  String get noLyricsOfflineHelp =>
      'Turn on the internet lyrics search in the settings, or add a .lrc file with the same name next to the track.';

  @override
  String get instrumental => 'Instrumental track';

  @override
  String goTo(Object time) {
    return 'Go to $time';
  }

  @override
  String subsonicBadLogin(Object server) {
    return '$server rejects the login or password.';
  }

  @override
  String subsonicUnreachable(Object server) {
    return 'Couldn\'t reach $server. Check the address and your connection.';
  }

  @override
  String subsonicUnsupported(Object server) {
    return '$server doesn\'t support this feature.';
  }

  @override
  String get subsonicServer => 'Subsonic server';

  @override
  String get invalidServer => 'Invalid server address.';

  @override
  String get unknownError => 'unknown error';

  @override
  String get untitled => 'Untitled';

  @override
  String get fillAllFields => 'Fill in all the fields.';

  @override
  String get bandcampAndSubsonic => 'Bandcamp and Subsonic';

  @override
  String get listenToCollection => 'Listen to your collection';

  @override
  String get subsonicIntro =>
      'The albums bought on Bandcamp, or those on your Navidrome, Gonic or other Subsonic server.';

  @override
  String get otherServer => 'Other server';

  @override
  String get bandcampHelp =>
      'Create a Subsonic login and password in your Bandcamp account settings (Fan tab), then copy them here. They aren\'t your Bandcamp account credentials.';

  @override
  String get openBandcampSettings => 'Open Bandcamp settings';

  @override
  String get serverAddress => 'Server address';

  @override
  String get login => 'Login';

  @override
  String get password => 'Password';

  @override
  String get showPassword => 'Show password';

  @override
  String get hidePassword => 'Hide password';

  @override
  String get signIn => 'Sign in';

  @override
  String get passwordStoredHelp =>
      'The password is stored in your device\'s secure storage. Player only sends it to this server.';

  @override
  String get refresh => 'Refresh';

  @override
  String get editConnection => 'Edit connection';

  @override
  String get signOut => 'Sign out';

  @override
  String get notConnectedYet => 'Not connected yet';

  @override
  String get connectSubsonicHelp =>
      'Connect your Bandcamp account or your Subsonic server to listen to your collection.';

  @override
  String get connectionFailed => 'Connection failed';

  @override
  String albumsCount(int count) {
    return 'Albums ($count)';
  }

  @override
  String playlistsCount(int count) {
    return 'Playlists ($count)';
  }

  @override
  String get sort => 'Sort';

  @override
  String get byArtist => 'By artist';

  @override
  String get byTitle => 'By title';

  @override
  String get newest => 'Newest';

  @override
  String get filterAlbumArtist => 'Filter by album or artist';

  @override
  String get noAlbumsInCollection => 'No albums in your collection.';

  @override
  String get noAlbumMatches => 'No album matches.';

  @override
  String get noPlaylists => 'No playlists.';

  @override
  String get cantLoadTracks => 'Couldn\'t load the tracks right now.';

  @override
  String get showCover => 'Show cover';

  @override
  String get showLyrics => 'Show lyrics';

  @override
  String get lyrics => 'Lyrics';

  @override
  String get soundAndLyrics => 'Sound and lyrics';

  @override
  String get notOnWindowsYet => 'Not available on Windows yet';

  @override
  String get lyricsOnline => 'Look up lyrics online (LRCLIB)';

  @override
  String get lyricsOnlineHelp =>
      'Only the track\'s artist, album, title and duration are sent';

  @override
  String get lyricsHelp =>
      'Lyrics show up in the full player, Lyrics button. A .lrc file with the same name next to the track always comes first.';

  @override
  String get notConnected => 'Not connected';

  @override
  String get skinRetro => 'Retro 2000';

  @override
  String get skinHifi => 'Hi-fi 80s';

  @override
  String get skinCassette => 'Cassette';

  @override
  String get skinVinyl => 'Vinyl';

  @override
  String get skinNeon => 'Neon';

  @override
  String get skinPocket => 'Pocket';

  @override
  String get skinStandardHelp =>
      'The original style, in the colours of the artwork';

  @override
  String get skinRetroHelp =>
      'Green display, like the MP3 players of the 2000s';

  @override
  String get skinHifiHelp => 'Aluminium front and blue display';

  @override
  String get skinCassetteHelp =>
      'An 80s cassette whose reels turn while you listen';

  @override
  String get skinVinylHelp =>
      'A metal DJ turntable: the record spins and the arm sets down on it';

  @override
  String get skinNeonHelp => 'Dark, pink and electric blue';

  @override
  String get skinPocketHelp =>
      'A silver pocket player: color screen and a scroll wheel that really works';

  @override
  String get pocketWheel => 'Wheel: turn for volume';

  @override
  String get pocketMenu => 'MENU';

  @override
  String get volume => 'Volume';

  @override
  String get accentColor => 'Accent color';

  @override
  String get accentColorHelp =>
      'The color of buttons, sliders and what is selected. “Theme” uses the color of the player theme.';

  @override
  String get accentTheme => 'Theme';

  @override
  String get accentRed => 'Red';

  @override
  String get accentCyan => 'Cyan';

  @override
  String get accentBlue => 'Blue';

  @override
  String get accentGreen => 'Green';

  @override
  String get accentViolet => 'Violet';

  @override
  String get accentAmber => 'Amber';

  @override
  String get windowEffect => 'Window transparency';

  @override
  String get windowEffectHelp =>
      'Mica on Windows 11, acrylic on Windows 10. Turn it off if the display bothers you or flickers.';

  @override
  String get supportOnKofi => 'Support Player on Ko-fi';

  @override
  String get supportOnKofiSubtitle =>
      'Player is free, ad-free, and will stay that way.';

  @override
  String get supportHelp =>
      'Player is built with the help of Claude, an AI by Anthropic. It saves time, but it doesn\'t make the project free to keep going: the AI, the app store developer accounts and the test devices have a very real cost. If Player is useful to you, a coffee on Ko-fi helps it move forward. It\'s entirely optional and unlocks nothing: every feature stays open to everyone.';

  @override
  String get appearance => 'Appearance';

  @override
  String get appearanceAuto => 'Automatic';

  @override
  String get appearanceLight => 'Light';

  @override
  String get appearanceDark => 'Dark';

  @override
  String get themes => 'Themes';

  @override
  String get playerTheme => 'Player theme';

  @override
  String get playerThemeHelp =>
      'The theme dresses the full player and gives its colour to the whole app.';

  @override
  String get addDefaultSelection => 'Add Player\'s selection';

  @override
  String get addDefaultSelectionHelp =>
      'The radios and podcasts offered at first launch: adds the missing ones, without removing anything';

  @override
  String defaultSelectionAdded(int radios, int podcasts) {
    String _temp0 = intl.Intl.pluralLogic(
      radios,
      locale: localeName,
      other: '$radios radios',
      one: '1 radio',
      zero: 'no radios',
    );
    String _temp1 = intl.Intl.pluralLogic(
      podcasts,
      locale: localeName,
      other: '$podcasts podcasts',
      one: '1 podcast',
      zero: 'no podcasts',
    );
    return 'Added: $_temp0, $_temp1';
  }

  @override
  String get searchRadioOnWeb => 'Search for a radio on the web';

  @override
  String searchOnWebFor(String query) {
    return 'Search the web for “$query”';
  }

  @override
  String get changeLogo => 'Change logo';

  @override
  String get radioName => 'Radio name';

  @override
  String get removeLogo => 'Remove logo';

  @override
  String get searchLogoOnWeb => 'Search for a logo on the web';

  @override
  String welcomeStep(int current, int total) {
    return 'Step $current of $total';
  }

  @override
  String get back => 'Back';

  @override
  String get skip => 'Skip';

  @override
  String get getStarted => 'Get started';

  @override
  String get welcomeTitle => 'Welcome to Player';

  @override
  String get welcomeSubtitle =>
      'Your radio stations, albums and podcasts, in a single app.';

  @override
  String get welcomeRadiosTitle => 'Radio stations from all over the world';

  @override
  String get welcomeRadiosText =>
      'Over 50,000 stations to search by name, city or style, with the current song and its cover.';

  @override
  String get welcomeAlbumsTitle => 'Your albums, wherever they are';

  @override
  String get welcomeAlbumsText =>
      'On this device, a drive, Nextcloud, Bandcamp or your Subsonic server, with the sound quality shown.';

  @override
  String get welcomeArtistsTitle => 'Support the artists';

  @override
  String get welcomeArtistsText =>
      'Player plays your music, but nothing beats real support: buy their albums, on CD, on vinyl or as downloads, and go see them live.';

  @override
  String get welcomePodcastsTitle => 'Your podcasts';

  @override
  String get welcomePodcastsText =>
      'Subscribe from the Apple Podcasts directory. Player remembers where you stopped.';

  @override
  String get welcomeMoreTitle => 'And everything else';

  @override
  String get welcomeMoreTextDesktop =>
      'Themes, equalizer, lyrics, always-on-top mini player, music alarm, radio recording and covers to pick on the internet or on your drive.';

  @override
  String get welcomeMoreTextAndroid =>
      'Themes, equalizer, lyrics, music alarm, offline listening and covers to pick on the internet or on your phone.';

  @override
  String get welcomeSelection =>
      'A selection of radio stations and podcasts is waiting for you: keep, change or delete whatever you like.';

  @override
  String get welcomeAsksTitle => 'What Player will ask you, and why';

  @override
  String get welcomeAsksText =>
      'Player only asks for access when it needs it. You can refuse everything: only the feature concerned will be unavailable.';

  @override
  String get welcomeFoldersTitle => 'Music folders';

  @override
  String get welcomeFoldersText =>
      'Player only reads the folders you choose, never the rest of your device.';

  @override
  String get welcomeNotificationsTitle => 'Notifications';

  @override
  String get welcomeNotificationsText =>
      'For background playback, the alarm and new episodes.';

  @override
  String get welcomePasswordsTitle => 'Accounts';

  @override
  String get welcomePasswordsText =>
      'If you connect Nextcloud or a Subsonic server, the access is stored, encrypted, in the system\'s vault.';

  @override
  String get welcomeNoTracking =>
      'No account, no ads, no analytics. Player only goes online for what you listen to and for your searches for radio stations (radio-browser.info), podcasts, covers (Apple, Deezer, MusicBrainz) and lyrics.';

  @override
  String get welcomeStartTitle => 'Where to start?';

  @override
  String get welcomeStartText =>
      'Everything stays possible later, from each tab and the Settings.';

  @override
  String get welcomeSearchRadio => 'Search for a station';

  @override
  String get welcomeSearchRadioText => 'In the worldwide directory';

  @override
  String get welcomeAddMusic => 'Add my music';

  @override
  String get welcomeAddMusicTextDesktop =>
      'A folder on the computer, a drive or a synced folder';

  @override
  String get welcomeAddMusicTextAndroid => 'A folder on the phone or SD card';

  @override
  String get welcomeNextcloudText => 'Streamed directly, nothing to download';

  @override
  String get welcomeOtherClouds => 'OneDrive, Google Drive…';

  @override
  String get welcomeOtherCloudsText => 'How to play the music you keep there';

  @override
  String get welcomeSubsonicText => 'Your collection or your server';

  @override
  String get welcomePodcastText => 'In the Apple Podcasts directory';

  @override
  String get seeWelcomeAgain => 'See the welcome screens again';

  @override
  String get hiResBadge => 'Hi-Res lossless';

  @override
  String get losslessBadge => 'Lossless';

  @override
  String soundQuality(String quality) {
    return 'Sound quality: $quality';
  }

  @override
  String get miniPlayer => 'Mini player';

  @override
  String get miniPlayerShortcut => 'Mini player (Ctrl+Shift+M)';

  @override
  String get miniPlayerHelp =>
      'A small window with the cover and the playback buttons. Ctrl+Shift+M to go there and back.';

  @override
  String get alwaysOnTop => 'Always on top';

  @override
  String get alwaysOnTopHelp =>
      'The mini player stays above the other windows.';

  @override
  String get backToBigWindow => 'Back to the big window (Esc)';

  @override
  String get recordCrate => 'Record crate';

  @override
  String get showAsRecords => 'Show in the record crate';

  @override
  String get records => 'Records';

  @override
  String get grid => 'Grid';

  @override
  String get recordCrateHint => 'put the record on the turntable';

  @override
  String get recordCrateHelp => 'How to use the record crate';

  @override
  String recordPosition(int position, int count) {
    return '$position of $count';
  }

  @override
  String get seeTracks => 'See the tracks';

  @override
  String get tracksUnavailable => 'Tracks unavailable';

  @override
  String get tracksUnavailableHelp =>
      'Player couldn\'t read the tracks of this album. Check your connection, then try again.';

  @override
  String get lookingForAlbums => 'Looking for your albums…';

  @override
  String get noAlbumsInFolders => 'No albums found in your folders.';

  @override
  String get newRecordCrate => 'New: the record crate';

  @override
  String get newRecordCrateText =>
      'Flip through your albums like in a record shop.';

  @override
  String get yourRecordCrate => 'Your record crate';

  @override
  String get crateFlip => 'Flip through';

  @override
  String get crateFlipText => 'Slide a finger down the sleeves, or up.';

  @override
  String get crateJump => 'Jump to an artist';

  @override
  String get crateJumpText =>
      'Slide your finger along the letters on the right.';

  @override
  String get cratePlay => 'Play a record';

  @override
  String get cratePlayText =>
      'Tap the front sleeve: the record lands on the turntable.';

  @override
  String get cratePick => 'Pick a track';

  @override
  String get cratePickText => 'Tap the list, next to the album title.';

  @override
  String get crateBack => 'Go back to the grid';

  @override
  String get crateBackText => 'Tap \"Grid\", at the top right.';

  @override
  String get crateStart => 'Start';

  @override
  String get close => 'Close';
}
