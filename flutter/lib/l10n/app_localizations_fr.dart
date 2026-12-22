// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for French (`fr`).
class AppLocalizationsFr extends AppLocalizations {
  AppLocalizationsFr([String locale = 'fr']) : super(locale);

  @override
  String alarmToday(Object time) {
    return 'aujourd\'hui à $time';
  }

  @override
  String alarmTomorrow(Object time) {
    return 'demain à $time';
  }

  @override
  String alarmWeekday(Object day, Object time) {
    return '$day à $time';
  }

  @override
  String get alarm => 'Réveil';

  @override
  String get musicAlarm => 'Réveil en musique';

  @override
  String nextAlarm(Object when) {
    return 'Prochain réveil $when';
  }

  @override
  String get repeat => 'Répéter';

  @override
  String get alarmNoDay =>
      'Aucun jour choisi : le réveil sonnera une seule fois.';

  @override
  String get radio => 'Radio';

  @override
  String get gradualVolume => 'Volume progressif';

  @override
  String get alarmHelp =>
      'Laisse Player ouvert (ou en arrière‑plan) pour qu\'il puisse sonner, et branche ton appareil la nuit. Le volume du réveil suit celui de ton appareil : vérifie‑le avant de dormir.';

  @override
  String get albums => 'Albums';

  @override
  String get addMusicFolder => 'Ajoute ton dossier de musique';

  @override
  String get addMusicFolderHelpWindows =>
      'Choisis le dossier où sont rangés tes albums, par style, artiste puis album : sur l\'ordinateur, sur un disque, ou un dossier synchronisé par OneDrive, Google Drive, iCloud ou Dropbox. Ton Nextcloud peut aussi être lu en direct, sans rien télécharger.';

  @override
  String get addMusicFolderHelpLinux =>
      'Choisis le dossier où sont rangés tes albums, par style, artiste puis album : sur l\'ordinateur, sur un disque, ou un dossier synchronisé (client Nextcloud, rclone, Insync…). Ton Nextcloud peut aussi être lu en direct, sans rien télécharger.';

  @override
  String get addMusicFolderHelpAndroid =>
      'Choisis le dossier du téléphone ou de la carte SD où sont rangés tes albums, par style, artiste puis album. Ton Nextcloud peut aussi être lu en direct, sans rien télécharger.';

  @override
  String get otherCloudsQuestion => 'Et OneDrive, Google Drive… ?';

  @override
  String get chooseFolder => 'Choisir un dossier';

  @override
  String get connectNextcloud => 'Connecter Nextcloud';

  @override
  String get addFolder => 'Ajouter un dossier';

  @override
  String get addNextcloud => 'Ajouter Nextcloud';

  @override
  String get musicSources => 'Sources de musique';

  @override
  String get musicSourcesSubtitle =>
      'Dossiers, Nextcloud, Bandcamp ou Subsonic, autres clouds';

  @override
  String get musicSourcesHelp =>
      'Tout ce que Player lit dans l\'onglet Albums. Ajoute autant de sources que tu veux.';

  @override
  String get sourcesPhoneFolders => 'Dossiers du téléphone';

  @override
  String get sourcesComputerFolders => 'Dossiers de l\'ordinateur';

  @override
  String get sourcesNoFolder => 'Aucun dossier pour l\'instant.';

  @override
  String get sourcesNextcloud => 'Nextcloud, lu en direct';

  @override
  String get sourcesNoNextcloud =>
      'Pas encore connecté. Player lit tes albums sur ton Nextcloud sans les télécharger.';

  @override
  String get sourcesOtherClouds => 'OneDrive, Google Drive et les autres';

  @override
  String get cloudHelpWindows =>
      'Installe l\'application de ton service sur l\'ordinateur (OneDrive, Google Drive pour ordinateur, iCloud pour Windows, Dropbox, kDrive…) : elle crée un dossier synchronisé. Choisis ensuite ce dossier avec « Ajouter un dossier ». Garde ta musique disponible hors connexion pour qu\'elle démarre sans attendre.';

  @override
  String get cloudHelpLinux =>
      'OneDrive et Google Drive n\'ont pas d\'application officielle pour Linux. Synchronise ta musique dans un dossier avec un outil comme rclone ou Insync, puis choisis ce dossier avec « Ajouter un dossier ». Pour Nextcloud, le plus simple est de le connecter directement ci-dessus.';

  @override
  String get cloudHelpAndroid =>
      'Sur Android, Player ne peut ouvrir que les dossiers du téléphone ou de la carte SD. Les applis Google Drive et OneDrive ne créent pas de dossier sur le téléphone : copie d\'abord ta musique dans le téléphone, ou synchronise-la avec une appli comme FolderSync ou Autosync, puis choisis ce dossier avec « Ajouter un dossier ». Pour Nextcloud, pas besoin : connecte-le directement ci-dessus.';

  @override
  String get emptyFolder =>
      'Ce dossier ne contient ni morceaux ni sous-dossiers.';

  @override
  String get changeCover => 'Changer la pochette';

  @override
  String trackCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count titres',
      one: '$count titre',
    );
    return '$_temp0';
  }

  @override
  String listenedFor(Object time) {
    return 'Écouté $time';
  }

  @override
  String get nowPlaying => 'En cours';

  @override
  String get play => 'Lecture';

  @override
  String get shuffle => 'Aléatoire';

  @override
  String listAnd(Object first, Object last) {
    return '$first et $last';
  }

  @override
  String get lossless => ' · sans perte';

  @override
  String get remove => 'Retirer';

  @override
  String get removeFolderHelp =>
      'Retirer un dossier ne supprime aucun fichier : Player arrête simplement de le lire.';

  @override
  String get removeFolder => 'Retirer un dossier…';

  @override
  String removeFolderQuestion(String name) {
    return 'Retirer « $name » ?';
  }

  @override
  String get chapters => 'Chapitres';

  @override
  String chapterN(Object number) {
    return 'Chapitre $number';
  }

  @override
  String get musicPermissionDenied =>
      'Player n\'a pas l\'autorisation de lire ta musique. Autorise‑la dans les réglages d\'Android.';

  @override
  String get chooseMusicFolder => 'Choisis ton dossier de musique';

  @override
  String get radios => 'Radios';

  @override
  String get podcasts => 'Podcasts';

  @override
  String get forYou => 'Mes écoutes';

  @override
  String get settings => 'Réglages';

  @override
  String get recordings => 'Enregistrements';

  @override
  String get recordingInProgress => 'Enregistrement en cours';

  @override
  String get recordOrSchedule => 'Enregistre ou programme une émission';

  @override
  String showCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count émissions',
      one: '$count émission',
    );
    return '$_temp0';
  }

  @override
  String get heardOnRadio => 'Entendu à la radio';

  @override
  String get heardOnRadioHelp =>
      'Les morceaux qui passent sur tes radios s\'inscrivent ici, avec l\'heure et la station. Un geste suffit pour les retrouver dans Spotify ou Apple Music.';

  @override
  String get followedArtists => 'Artistes suivis';

  @override
  String get manage => 'Gérer';

  @override
  String get followedArtistsHelp =>
      'Touche un titre du journal puis « Suivre l\'artiste » : Player te prévient quand il passe sur une de tes radios favorites de Radio France (FIP, Inter, Mouv\'…), tant que l\'app est ouverte.';

  @override
  String get seeAll => 'Tout voir';

  @override
  String yourYear(Object year) {
    return 'TON ANNÉE $year';
  }

  @override
  String get yourTurn => 'À toi de jouer';

  @override
  String get listeningTimeHere => 'Ton temps d\'écoute s\'affichera ici.';

  @override
  String listeningOverDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'd\'écoute, sur $count jours',
      one: 'd\'écoute, sur $count jour',
    );
    return '$_temp0';
  }

  @override
  String get openInSpotify => 'Ouvrir dans Spotify';

  @override
  String get openInAppleMusic => 'Ouvrir dans Apple Music';

  @override
  String unfollowArtist(Object artist) {
    return 'Ne plus suivre $artist';
  }

  @override
  String followArtist(Object artist) {
    return 'Suivre $artist';
  }

  @override
  String listenTo(Object name) {
    return 'Écouter $name';
  }

  @override
  String get copy => 'Copier';

  @override
  String heardOnShare(Object title, Object artist, Object station) {
    return '« $title » de $artist, entendu sur $station';
  }

  @override
  String get removeFromLog => 'Retirer du journal';

  @override
  String get today => 'Aujourd\'hui';

  @override
  String get yesterday => 'Hier';

  @override
  String get log => 'Journal';

  @override
  String get clearLogQuestion => 'Effacer tout le journal ?';

  @override
  String get cancel => 'Annuler';

  @override
  String get clear => 'Effacer';

  @override
  String get clearLog => 'Effacer le journal';

  @override
  String get searchLogHint => 'Artiste, titre ou radio';

  @override
  String get emptyLog => 'Journal vide';

  @override
  String get emptyLogHelp =>
      'Écoute une radio : ses morceaux s\'inscriront ici.';

  @override
  String get notHeardYet => 'Pas encore entendu';

  @override
  String playCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count passages',
      one: '$count passage',
    );
    return '$_temp0';
  }

  @override
  String get unfollow => 'Ne plus suivre';

  @override
  String get followWatchHelp =>
      'Player surveille tes radios favorites de Radio France toutes les 90 secondes, tant qu\'il est ouvert. Pour les autres radios, l\'artiste est repéré quand tu les écoutes.';

  @override
  String get yourListening => 'Ton écoute';

  @override
  String get artists => 'Artistes';

  @override
  String get statsPrivate =>
      'Ces chiffres restent sur ton appareil : Player ne les envoie nulle part.';

  @override
  String get morningAlbumCard => '☀️ Album du matin · prépare ton post Threads';

  @override
  String get morningIntroDefault => 'Bonjour, bonjour les amis Threads ☀️';

  @override
  String morningAlbumLine(Object title, Object artist, Object year) {
    return 'L\'album de ce matin : « $title » de $artist$year.';
  }

  @override
  String get yourMorningGreeting => 'Ta formule du matin';

  @override
  String get save => 'Enregistrer';

  @override
  String get morningAlbum => 'Album du matin';

  @override
  String get editGreeting => 'Modifier la formule d\'accueil';

  @override
  String get morningAlbumPoster => '☀️  ALBUM DU MATIN';

  @override
  String get yourPost => 'Ton post';

  @override
  String characterCount(Object count) {
    return '$count / 500 caractères';
  }

  @override
  String get postOnThreads => 'Publier sur Threads';

  @override
  String get textCopied => 'Texte copié.';

  @override
  String get copyText => 'Copier le texte';

  @override
  String get postHelp => '« Publier » ouvre Threads avec le texte prêt.';

  @override
  String get episodeToday => 'AUJOURD\'HUI';

  @override
  String get episodeYesterday => 'HIER';

  @override
  String episodeDaysAgo(int count) {
    return 'IL Y A $count JOURS';
  }

  @override
  String get episode => 'Épisode';

  @override
  String creditTrack(Object number) {
    return 'Titre $number';
  }

  @override
  String creditTrackCount(int count) {
    return '$count titres';
  }

  @override
  String creditTracks(Object list, Object last) {
    return 'Titres $list et $last';
  }

  @override
  String get creditGroupProduction => 'Production';

  @override
  String get creditGroupWriting => 'Écriture';

  @override
  String get creditGroupMusicians => 'Musiciens';

  @override
  String get creditGroupSound => 'Son';

  @override
  String get creditGroupArtwork => 'Pochette';

  @override
  String creditAssistant(Object role) {
    return 'Assistant $role';
  }

  @override
  String creditCo(Object role) {
    return 'Co‑$role';
  }

  @override
  String get creditProduction => 'Production';

  @override
  String get creditExecutiveProduction => 'Production exécutive';

  @override
  String get creditEngineer => 'Ingénieur du son';

  @override
  String get creditRecording => 'Enregistrement';

  @override
  String get creditMix => 'Mixage';

  @override
  String get creditMastering => 'Mastering';

  @override
  String get creditAudio => 'Ingénieur audio';

  @override
  String get creditProgramming => 'Programmation';

  @override
  String get creditInstruments => 'Instruments';

  @override
  String get creditVocals => 'Voix';

  @override
  String get creditPerformer => 'Interprète';

  @override
  String get creditOrchestra => 'Orchestre';

  @override
  String get creditConductor => 'Direction';

  @override
  String get creditComposer => 'Composition';

  @override
  String get creditLyricist => 'Paroles';

  @override
  String get creditWriter => 'Écriture';

  @override
  String get creditArranger => 'Arrangements';

  @override
  String get creditOrchestrator => 'Orchestration';

  @override
  String get creditArtDirection => 'Direction artistique';

  @override
  String get creditDesign => 'Design';

  @override
  String get creditPhotography => 'Photographie';

  @override
  String get creditIllustration => 'Illustration';

  @override
  String get credits => 'Crédits';

  @override
  String get searchingCredits =>
      'Recherche de la date de sortie et des crédits…';

  @override
  String get release => 'Sortie';

  @override
  String get label => 'Label';

  @override
  String get albumNotFoundMb =>
      'Album introuvable dans MusicBrainz. Vérifie le nom du dossier (Artiste › Album).';

  @override
  String get noCreditsYet =>
      'Pas encore de crédits détaillés pour cet album dans MusicBrainz. La base est collaborative : tu peux les y ajouter.';

  @override
  String seeAllCredits(int count) {
    return 'Voir les $count crédits';
  }

  @override
  String get seeOnMusicBrainz => 'Voir sur MusicBrainz';

  @override
  String get coverSaveFailed =>
      'Impossible d\'enregistrer cette pochette. Vérifie ta connexion.';

  @override
  String get chooseCover => 'Choisir la pochette';

  @override
  String get artistAndAlbum => 'Artiste et album';

  @override
  String get saveInAlbumFolder => 'Enregistrer dans le dossier de l\'album';

  @override
  String get saveInAlbumFolderHelp =>
      'Ajoute cover.jpg : tes autres lecteurs en profitent.';

  @override
  String get noCoverFound =>
      'Aucune pochette trouvée. Essaie une autre recherche.';

  @override
  String get imageUnusable =>
      'Cette image n\'a pas pu être utilisée. Choisis un JPEG ou un PNG.';

  @override
  String get coverChosenForPlayer => 'Pochette choisie pour Player';

  @override
  String get coverFromFeed => 'Pochette du flux RSS';

  @override
  String get podcastName => 'Nom du podcast';

  @override
  String get imageFromDevice => 'Image de l\'appareil';

  @override
  String get imageFromFeed => 'Image du flux';

  @override
  String get noImageFound =>
      'Aucune image trouvée. Essaie une autre recherche.';

  @override
  String get ncNoServer =>
      'Aucun serveur Nextcloud ne répond à cette adresse. Vérifie‑la (par exemple cloud.exemple.fr).';

  @override
  String get ncTimeout =>
      'La connexion n\'a pas été validée à temps. Recommence.';

  @override
  String get ncValidate => 'Valide la connexion dans ton navigateur';

  @override
  String get ncValidateHelp =>
      'Connecte‑toi à Nextcloud, touche « Autoriser l\'accès », puis reviens dans Player.';

  @override
  String get ncTitle => 'Écoute ta musique en direct';

  @override
  String get ncHelp =>
      'Player lit tes albums sur ton Nextcloud sans les télécharger avant. Tu te connectes dans ton navigateur : Player ne voit jamais ton mot de passe.';

  @override
  String get ncServerHint => 'cloud.exemple.fr';

  @override
  String get continueButton => 'Continuer';

  @override
  String chooseNamed(Object name) {
    return 'Choisir « $name »';
  }

  @override
  String get ncFolderHelp =>
      'Le dossier qui contient tes styles, artistes ou albums';

  @override
  String get open => 'Ouvrir';

  @override
  String get alertsChannel => 'Alertes';

  @override
  String get alertsChannelHelp =>
      'Artistes suivis, nouveaux épisodes, enregistrements';

  @override
  String artistOnStation(Object artist, Object station) {
    return '$artist passe sur $station';
  }

  @override
  String artistOnStationBody(Object title) {
    return '« $title ». Touche pour écouter.';
  }

  @override
  String get playback => 'Lecture';

  @override
  String get chooseSomething =>
      'Choisis une radio, un album ou un podcast pour commencer.';

  @override
  String get minimizeEsc => 'Réduire (Échap)';

  @override
  String get removeFromFavorites => 'Retirer des favoris';

  @override
  String get addToFavorites => 'Ajouter aux favoris';

  @override
  String get moreOptions => 'Plus d\'options';

  @override
  String get addToMyRadios => 'Ajouter à mes radios';

  @override
  String get episodeNotes => 'Notes de l\'épisode';

  @override
  String get markAsPlayed => 'Marquer comme écouté';

  @override
  String get morningAlbumMenu => '☀️ Album du matin';

  @override
  String get stopRecording => 'Arrêter l\'enregistrement';

  @override
  String get recordOneHour => 'Enregistrer 1 heure';

  @override
  String get record => 'Enregistrer';

  @override
  String get back15 => 'Reculer de 15 secondes';

  @override
  String get previous => 'Précédent';

  @override
  String get pause => 'Pause';

  @override
  String get listen => 'Écouter';

  @override
  String get forward30 => 'Avancer de 30 secondes';

  @override
  String get next => 'Suivant';

  @override
  String get speedAndEffects => 'Vitesse et effets';

  @override
  String get speed => 'Vitesse';

  @override
  String get sleepTimer => 'Minuteur';

  @override
  String get upNext => 'À suivre';

  @override
  String get skipSilence => 'Raccourcir les silences';

  @override
  String get voiceBoost => 'Voix renforcée';

  @override
  String get turnOffTimer => 'Désactiver le minuteur';

  @override
  String get endOfEpisode => 'À la fin de l\'épisode';

  @override
  String get endOfTrack => 'À la fin du morceau';

  @override
  String inMinutes(int count) {
    return 'Dans $count minutes';
  }

  @override
  String get timerEnd => 'Fin';

  @override
  String get recBadge => 'ENR';

  @override
  String get liveBadge => 'EN DIRECT';

  @override
  String get chapter => 'Chapitre';

  @override
  String downloadFailed(Object title) {
    return 'Impossible de télécharger $title.';
  }

  @override
  String get liveRadio => 'Radio en direct';

  @override
  String notResponding(Object name) {
    return '$name ne répond pas pour le moment.';
  }

  @override
  String importedPodcasts(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count podcasts importés.',
      one: '$count podcast importé.',
      zero: 'Aucun nouveau podcast dans ce fichier.',
    );
    return '$_temp0';
  }

  @override
  String get importOpml => 'Importer un fichier OPML';

  @override
  String get searchPodcast => 'Chercher un podcast';

  @override
  String get noPodcastsYet => 'Aucun podcast pour l\'instant';

  @override
  String get noPodcastsHelp =>
      'Cherche un podcast dans l\'annuaire d\'Apple Podcasts, ou importe tes abonnements depuis Player Mac ou une autre app (fichier .opml).';

  @override
  String get resume => 'Reprendre';

  @override
  String get myPodcasts => 'Mes podcasts';

  @override
  String get newEpisodes => 'Nouveaux épisodes';

  @override
  String get upToDate => 'Tu es à jour : aucun nouvel épisode à écouter.';

  @override
  String timeLeft(Object time) {
    return '$time restantes';
  }

  @override
  String get played => 'Écouté';

  @override
  String get options => 'Options';

  @override
  String get downloadOffline => 'Télécharger pour écouter hors ligne';

  @override
  String get removeFromDevice => 'Retirer de l\'appareil';

  @override
  String get markAsUnplayed => 'Marquer comme non écouté';

  @override
  String get theme => 'Thématique';

  @override
  String get newTheme => 'Nouvelle thématique';

  @override
  String get feedTheme => 'Revenir à la thématique du flux';

  @override
  String get podcastNotFound => 'Podcast introuvable.';

  @override
  String unsubscribeQuestion(Object title) {
    return 'Se désabonner de $title ?';
  }

  @override
  String get unsubscribe => 'Se désabonner';

  @override
  String get autoDownloadNew => 'Télécharger les nouveaux épisodes';

  @override
  String get alertNewEpisodes => 'M\'avertir des nouveaux épisodes';

  @override
  String get changeTheme => 'Changer de thématique';

  @override
  String get markAllPlayed => 'Tout marquer comme écouté';

  @override
  String get playLatest => 'Écouter le dernier épisode';

  @override
  String get all => 'Tous';

  @override
  String get unplayed => 'Non écoutés';

  @override
  String get allPlayed => 'Tous les épisodes sont écoutés.';

  @override
  String get podcastSearchHint => 'Podcast, émission, auteur';

  @override
  String get subscribed => 'Abonné';

  @override
  String get subscribe => 'S\'abonner';

  @override
  String importedRadios(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count radios importées.',
      one: '$count radio importée.',
      zero: 'Aucune nouvelle radio dans ce fichier.',
    );
    return '$_temp0';
  }

  @override
  String get showAsList => 'Afficher en liste';

  @override
  String get showAsGrid => 'Afficher en grille';

  @override
  String get importPlaylist => 'Importer une playlist';

  @override
  String get addRadio => 'Ajouter une radio';

  @override
  String get noRadiosYet => 'Aucune radio pour l\'instant';

  @override
  String get noRadiosHelp =>
      'Cherche parmi plus de 50 000 radios dans l\'onglet Rechercher, importe la playlist de Player Mac ou de VLC (.xspf, .m3u), ou ajoute une webradio avec son adresse.';

  @override
  String get filterRadios => 'Filtrer mes radios';

  @override
  String get favorites => 'Favoris';

  @override
  String get organize => 'Organiser';

  @override
  String get myFavorites => 'Mes favoris';

  @override
  String get noFavorites => 'Aucun favori';

  @override
  String get noFavoritesHelp =>
      'Touche l\'étoile dans le grand lecteur, ou garde le doigt sur une radio.';

  @override
  String get favoritesOrderHelp =>
      'Glisse une radio pour changer l\'ordre. La première est celle proposée par défaut au réveil.';

  @override
  String get edit => 'Modifier';

  @override
  String get delete => 'Supprimer';

  @override
  String get newRadio => 'Nouvelle radio';

  @override
  String get name => 'Nom';

  @override
  String get streamAddress => 'Adresse du flux (https://…)';

  @override
  String get categoryHint => 'Catégorie (ex. FIP, Hip-Hop, Angleterre)';

  @override
  String get styleOptional => 'Style (facultatif)';

  @override
  String get logoOptional => 'Adresse du logo (facultatif)';

  @override
  String get logoHelp => 'Sans logo, Player affiche les initiales de la radio.';

  @override
  String get ideaClassical => 'Classique';

  @override
  String get search => 'Rechercher';

  @override
  String get radioSearchHint => 'Nom, ville ou style';

  @override
  String get noRadioFound => 'Aucune radio trouvée.';

  @override
  String get radioBrowserHelp =>
      'Plus de 50 000 radios du monde entier, grâce à l\'annuaire libre radio-browser.info.';

  @override
  String get alreadyInMyRadios => 'Déjà dans mes radios';

  @override
  String get recording => 'Enregistrement';

  @override
  String get alreadyRecording => 'Un enregistrement est déjà en cours.';

  @override
  String hlsNotSupported(Object name) {
    return '$name diffuse par petits morceaux (HLS) : Player ne sait pas encore l\'enregistrer.';
  }

  @override
  String get recordingStoppedNoResponse =>
      'L\'enregistrement s\'est arrêté : la radio ne répond plus.';

  @override
  String get recordingStopped => 'L\'enregistrement s\'est arrêté.';

  @override
  String recordingOf(Object name) {
    return 'Enregistrement de $name';
  }

  @override
  String recordingStartsNow(int count) {
    return 'Il commence maintenant, pour $count minutes.';
  }

  @override
  String get scheduleRecording => 'Programmer un enregistrement';

  @override
  String get noRecordings => 'Aucun enregistrement';

  @override
  String get noRecordingsHelp =>
      'Enregistre une émission pendant que tu l\'écoutes (menu du grand lecteur), ou programme‑la comme un magnétoscope.';

  @override
  String get schedule => 'Programmer';

  @override
  String megabytes(Object size) {
    return '$size Mo';
  }

  @override
  String get stop => 'Arrêter';

  @override
  String get scheduled => 'Programmés';

  @override
  String get recorded => 'Enregistrées';

  @override
  String get recordingsHelp =>
      'Les fichiers sont dans le dossier de Player, sous « Enregistrements ». Pour un enregistrement programmé, laisse Player ouvert.';

  @override
  String get duration => 'Durée';

  @override
  String get period7Days => '7 jours';

  @override
  String get periodThisMonth => 'Ce mois';

  @override
  String get periodThisYear => 'Cette année';

  @override
  String newEpisode(Object title) {
    return 'Nouvel épisode : $title';
  }

  @override
  String get connecting => 'Connexion…';

  @override
  String get retry => 'Réessayer';

  @override
  String get fullPlayer => 'Grand lecteur';

  @override
  String get language => 'Langue';

  @override
  String get playerLanguage => 'Langue de Player';

  @override
  String get systemLanguage => 'Langue du système';

  @override
  String get alarmAndTimer => 'Réveil et minuteur';

  @override
  String get off => 'Désactivé';

  @override
  String get sleepTimerHelp =>
      'Le minuteur (lune) se règle depuis le grand lecteur : il arrête la lecture au bout de quelques minutes ou à la fin de l\'épisode, avec un fondu.';

  @override
  String get newEpisodesHelp =>
      'Une alerte quand un podcast suivi publie un épisode';

  @override
  String keptPerPodcast(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count épisodes gardés par podcast',
      one: '$count épisode gardé par podcast',
    );
    return '$_temp0';
  }

  @override
  String get forAutoDownload => 'Pour le téléchargement automatique';

  @override
  String get offlineListening => 'Écoute hors ligne';

  @override
  String megabytesUsed(Object size) {
    return '$size Mo utilisés';
  }

  @override
  String get deleteAll => 'Tout supprimer';

  @override
  String get autoDownloadHelp =>
      'Le téléchargement automatique s\'active podcast par podcast, depuis son menu. Les épisodes écoutés sont retirés de l\'appareil. Les nouveautés sont vérifiées quand Player est ouvert.';

  @override
  String get resetListening => 'Remettre à zéro mon temps d\'écoute';

  @override
  String get resetListeningQuestion => 'Remettre ton temps d\'écoute à zéro ?';

  @override
  String get reset => 'Remettre à zéro';

  @override
  String get myRadiosAndPodcasts => 'Mes radios et mes podcasts';

  @override
  String get importRadioPlaylist => 'Importer une playlist de radios';

  @override
  String get playlistFormats => '.xspf (Player Mac, VLC), .m3u';

  @override
  String radiosImportedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count radios importées.',
      one: '$count radio importée.',
    );
    return '$_temp0';
  }

  @override
  String get playerFolder => 'Dossier de Player';

  @override
  String get playerFolderHelp =>
      'Tes radios (radios.xspf) et tes podcasts (podcasts.opml) sont enregistrés dans ce dossier, au même format que Player Mac et VLC.';

  @override
  String get githubProject => 'Le projet sur GitHub';

  @override
  String get reportBug => 'Signaler un bug';

  @override
  String get shareIdea => 'Partager une idée sur Discord';

  @override
  String get version => 'Version';

  @override
  String versionBeta(String version, Object os) {
    return '$version · $os';
  }

  @override
  String get aboutPlayer =>
      'Player est un logiciel libre sous licence GNU GPL v3, créé par Olivier avec Claude (Anthropic). Ni compte, ni publicité, ni pistage : ton journal et ton temps d\'écoute restent sur ton appareil.';

  @override
  String get copyrightTitle => 'Droits d\'auteur et utilisation';

  @override
  String get copyrightNoContent =>
      'Player est un lecteur audio. Il ne diffuse, n\'héberge et ne redistribue aucun contenu : les radios et les podcasts sont lus directement depuis les flux publics mis en ligne par leurs éditeurs, et les albums lus sont ceux que tu possèdes déjà, sur ton appareil ou sur tes propres serveurs.';

  @override
  String get copyrightOwnFiles =>
      'Tu es seul responsable des fichiers que tu écoutes avec Player et de leur origine. L\'éditeur de Player n\'a aucun moyen de vérifier ces fichiers et ne peut être tenu responsable de la lecture de contenus obtenus de manière illicite, comme des albums piratés.';

  @override
  String get copyrightRights =>
      'Les droits d\'auteur et droits voisins liés aux programmes écoutés relèvent de leurs éditeurs : ce sont les stations de radio et les créateurs de podcasts qui gèrent les autorisations nécessaires à leur diffusion (pour la musique, notamment auprès de la SACEM). Les noms, logos et marques des stations et des podcasts appartiennent à leurs titulaires respectifs et sont affichés uniquement pour identifier les sources ; leur présence dans Player n\'implique aucun partenariat officiel.';

  @override
  String get copyrightNoBypass =>
      'Player ne contourne aucune protection technique ni restriction géographique : si une source n\'est pas disponible dans ton pays ou demande une autorisation, elle reste inaccessible.';

  @override
  String get copyrightRecording =>
      'La fonction d\'enregistrement de la radio est destinée à un usage strictement personnel, dans le cadre de l\'exception de copie privée prévue par le Code de la propriété intellectuelle (article L.122-5), à partir d\'une source licite. Les enregistrements ne doivent être ni partagés, ni mis en ligne, ni diffusés publiquement.';

  @override
  String get copyrightPrivacy =>
      'Player ne collecte aucune donnée personnelle : pas de compte, pas de publicité, pas de pistage. Tes écoutes restent sur ton appareil.';

  @override
  String get dataRadios => 'Radios';

  @override
  String get dataMyAdditions => 'Mes ajouts';

  @override
  String get dataImported => 'Importées';

  @override
  String get dataOthers => 'Autres';

  @override
  String get themeArts => 'Arts';

  @override
  String get themeBusiness => 'Économie';

  @override
  String get themeComedy => 'Humour';

  @override
  String get themeEducation => 'Éducation';

  @override
  String get themeFiction => 'Fiction';

  @override
  String get themeGovernment => 'Politique';

  @override
  String get themeHealth => 'Santé et forme';

  @override
  String get themeHistory => 'Histoire';

  @override
  String get themeKids => 'Enfants et famille';

  @override
  String get themeLeisure => 'Loisirs';

  @override
  String get themeMusic => 'Musique';

  @override
  String get themeNews => 'Actualités';

  @override
  String get themeReligion => 'Religion et spiritualité';

  @override
  String get themeScience => 'Sciences';

  @override
  String get themeSociety => 'Société et culture';

  @override
  String get themeCulture => 'Culture';

  @override
  String get themeSports => 'Sport';

  @override
  String get themeTechnology => 'Tech';

  @override
  String get themeTrueCrime => 'Faits divers';

  @override
  String get themeTvFilm => 'Cinéma et séries';

  @override
  String get themeVideoGames => 'Jeux vidéo';

  @override
  String get bandcampOrSubsonic => 'Bandcamp ou Subsonic';

  @override
  String get eqFlat => 'Neutre';

  @override
  String get eqVoice => 'Voix (podcasts, radio parlée)';

  @override
  String get eqClassical => 'Classique';

  @override
  String get eqElectro => 'Électro';

  @override
  String get eqBass => 'Graves renforcés';

  @override
  String get eqSoft => 'Aigus adoucis';

  @override
  String get eqSmall => 'Petites enceintes';

  @override
  String get eqNight => 'Écoute à faible volume';

  @override
  String get equalizer => 'Égaliseur';

  @override
  String get eqNotOnWindows =>
      'L\'égaliseur n\'est pas encore disponible sous Windows : il marche sur Android et Linux.';

  @override
  String get eqPreset => 'Préréglage';

  @override
  String get eqCustom => 'Personnalisé';

  @override
  String get eqSimple => 'Simple';

  @override
  String get eqTenBands => '10 bandes';

  @override
  String get eqAndroidHelp =>
      'Player règle l\'égaliseur d\'Android, qui a souvent 5 bandes : les 10 curseurs y sont répartis au plus près. ';

  @override
  String get eqVolumeHelp =>
      'Le volume baisse un peu quand des bandes sont remontées, pour que le son ne sature pas.';

  @override
  String get eqBassBand => 'Graves';

  @override
  String get eqMids => 'Médiums';

  @override
  String get eqTreble => 'Aigus';

  @override
  String get lyricsFromFile => 'Paroles : fichier .lrc';

  @override
  String get lyricsFromLrclib => 'Paroles : LRCLIB';

  @override
  String get noLyrics => 'Pas de paroles trouvées pour ce morceau.';

  @override
  String get noLyricsHelp =>
      'Réessaie plus tard : de nouvelles paroles sont ajoutées régulièrement.';

  @override
  String get noLyricsOfflineHelp =>
      'Active la recherche des paroles sur Internet dans les réglages, ou ajoute un fichier .lrc du même nom à côté du morceau.';

  @override
  String get instrumental => 'Morceau instrumental';

  @override
  String goTo(Object time) {
    return 'Aller à $time';
  }

  @override
  String subsonicBadLogin(Object server) {
    return '$server refuse l\'identifiant ou le mot de passe.';
  }

  @override
  String subsonicUnreachable(Object server) {
    return 'Impossible de joindre $server. Vérifie l\'adresse et ta connexion.';
  }

  @override
  String subsonicUnsupported(Object server) {
    return '$server ne connaît pas cette fonction.';
  }

  @override
  String get subsonicServer => 'Serveur Subsonic';

  @override
  String get invalidServer => 'Adresse du serveur invalide.';

  @override
  String get unknownError => 'erreur inconnue';

  @override
  String get untitled => 'Sans titre';

  @override
  String get fillAllFields => 'Remplis tous les champs.';

  @override
  String get bandcampAndSubsonic => 'Bandcamp et Subsonic';

  @override
  String get listenToCollection => 'Écoute ta collection';

  @override
  String get subsonicIntro =>
      'Les albums achetés sur Bandcamp, ou ceux de ton serveur Navidrome, Gonic ou autre serveur Subsonic.';

  @override
  String get otherServer => 'Autre serveur';

  @override
  String get bandcampHelp =>
      'Crée un identifiant et un mot de passe Subsonic dans les réglages de ton compte Bandcamp (onglet Fan), puis recopie‑les ici. Ce ne sont pas ceux de ton compte Bandcamp.';

  @override
  String get openBandcampSettings => 'Ouvrir les réglages Bandcamp';

  @override
  String get serverAddress => 'Adresse du serveur';

  @override
  String get login => 'Identifiant';

  @override
  String get password => 'Mot de passe';

  @override
  String get showPassword => 'Afficher le mot de passe';

  @override
  String get hidePassword => 'Masquer le mot de passe';

  @override
  String get signIn => 'Se connecter';

  @override
  String get passwordStoredHelp =>
      'Le mot de passe est rangé dans le coffre de ton appareil. Player ne l\'envoie qu\'à ce serveur.';

  @override
  String get refresh => 'Actualiser';

  @override
  String get editConnection => 'Modifier la connexion';

  @override
  String get signOut => 'Se déconnecter';

  @override
  String get notConnectedYet => 'Pas encore connecté';

  @override
  String get connectSubsonicHelp =>
      'Connecte ton compte Bandcamp ou ton serveur Subsonic pour écouter ta collection.';

  @override
  String get connectionFailed => 'Connexion impossible';

  @override
  String albumsCount(int count) {
    return 'Albums ($count)';
  }

  @override
  String playlistsCount(int count) {
    return 'Playlists ($count)';
  }

  @override
  String get sort => 'Trier';

  @override
  String get byArtist => 'Par artiste';

  @override
  String get byTitle => 'Par titre';

  @override
  String get newest => 'Les plus récents';

  @override
  String get filterAlbumArtist => 'Filtrer par album ou artiste';

  @override
  String get noAlbumsInCollection => 'Aucun album dans ta collection.';

  @override
  String get noAlbumMatches => 'Aucun album ne correspond.';

  @override
  String get noPlaylists => 'Aucune playlist.';

  @override
  String get cantLoadTracks =>
      'Impossible de lire les morceaux pour le moment.';

  @override
  String get showCover => 'Afficher la pochette';

  @override
  String get showLyrics => 'Afficher les paroles';

  @override
  String get lyrics => 'Paroles';

  @override
  String get soundAndLyrics => 'Son et paroles';

  @override
  String get notOnWindowsYet => 'Pas encore disponible sous Windows';

  @override
  String get lyricsOnline => 'Chercher les paroles sur internet (LRCLIB)';

  @override
  String get lyricsOnlineHelp =>
      'Seuls l\'artiste, l\'album, le titre et la durée du morceau sont envoyés';

  @override
  String get lyricsHelp =>
      'Les paroles s\'affichent dans le grand lecteur, bouton Paroles. Un fichier .lrc du même nom posé à côté du morceau passe toujours en premier.';

  @override
  String get notConnected => 'Non connecté';

  @override
  String get skinRetro => 'Rétro 2000';

  @override
  String get skinHifi => 'Hi-fi 80';

  @override
  String get skinCassette => 'Cassette';

  @override
  String get skinVinyl => 'Vinyle';

  @override
  String get skinNeon => 'Néon';

  @override
  String get skinPocket => 'Baladeur';

  @override
  String get skinStandardHelp =>
      'Le style d\'origine, aux couleurs de la pochette';

  @override
  String get skinRetroHelp =>
      'Afficheur vert, comme les lecteurs MP3 des années 2000';

  @override
  String get skinHifiHelp => 'Façade alu et afficheur bleu';

  @override
  String get skinCassetteHelp =>
      'Une cassette des années 80 dont les bobines tournent pendant l\'écoute';

  @override
  String get skinVinylHelp =>
      'Une platine DJ en métal : le disque tourne et le bras se pose dessus';

  @override
  String get skinNeonHelp => 'Sombre, rose et bleu électrique';

  @override
  String get skinPocketHelp =>
      'Un baladeur en métal argenté : écran couleur et molette qui fonctionne vraiment';

  @override
  String get pocketWheel => 'Molette : tourner pour le volume';

  @override
  String get pocketMenu => 'MENU';

  @override
  String get volume => 'Volume';

  @override
  String get accentColor => 'Couleur d\'accent';

  @override
  String get accentColorHelp =>
      'La couleur des boutons, des curseurs et de ce qui est sélectionné. « Thème » reprend celle du thème du lecteur.';

  @override
  String get accentTheme => 'Thème';

  @override
  String get accentRed => 'Rouge';

  @override
  String get accentCyan => 'Cyan';

  @override
  String get accentBlue => 'Bleu';

  @override
  String get accentGreen => 'Vert';

  @override
  String get accentViolet => 'Violet';

  @override
  String get accentAmber => 'Ambre';

  @override
  String get windowEffect => 'Transparence de la fenêtre';

  @override
  String get windowEffectHelp =>
      'Mica sous Windows 11, acrylique sous Windows 10. Désactive-la si l\'affichage te gêne ou scintille.';

  @override
  String get supportOnKofi => 'Soutenir Player sur Ko-fi';

  @override
  String get supportOnKofiSubtitle =>
      'Player est gratuit, sans publicité, et le restera.';

  @override
  String get supportHelp =>
      'Player est développé avec l\'aide de Claude, une IA d\'Anthropic. Ça fait gagner du temps, mais ça ne rend pas le projet gratuit à faire vivre : l\'IA, les comptes développeur des boutiques et le matériel de test ont un coût bien réel. Si Player te rend service, un café sur Ko-fi aide à le faire avancer. C\'est entièrement libre et ne débloque rien : toutes les fonctions restent ouvertes à tout le monde.';

  @override
  String get appearance => 'Apparence';

  @override
  String get appearanceAuto => 'Automatique';

  @override
  String get appearanceLight => 'Clair';

  @override
  String get appearanceDark => 'Sombre';

  @override
  String get themes => 'Thèmes';

  @override
  String get playerTheme => 'Thème du lecteur';

  @override
  String get playerThemeHelp =>
      'Le thème habille le grand lecteur et donne sa couleur à toute l\'app.';

  @override
  String get addDefaultSelection => 'Ajouter la sélection Player';

  @override
  String get addDefaultSelectionHelp =>
      'Les radios et podcasts proposés au premier lancement : ajoute ceux qui manquent, sans rien retirer';

  @override
  String defaultSelectionAdded(int radios, int podcasts) {
    String _temp0 = intl.Intl.pluralLogic(
      radios,
      locale: localeName,
      other: '$radios radios',
      one: '1 radio',
      zero: 'aucune radio',
    );
    String _temp1 = intl.Intl.pluralLogic(
      podcasts,
      locale: localeName,
      other: '$podcasts podcasts',
      one: '1 podcast',
      zero: 'aucun podcast',
    );
    return 'Ajouté : $_temp0, $_temp1';
  }

  @override
  String get searchRadioOnWeb => 'Chercher une radio sur le web';

  @override
  String searchOnWebFor(String query) {
    return 'Chercher « $query » sur le web';
  }

  @override
  String get changeLogo => 'Changer le logo';

  @override
  String get radioName => 'Nom de la radio';

  @override
  String get removeLogo => 'Retirer le logo';

  @override
  String get searchLogoOnWeb => 'Chercher un logo sur le web';

  @override
  String welcomeStep(int current, int total) {
    return 'Étape $current sur $total';
  }

  @override
  String get back => 'Retour';

  @override
  String get skip => 'Passer';

  @override
  String get getStarted => 'Commencer';

  @override
  String get welcomeTitle => 'Bienvenue dans Player';

  @override
  String get welcomeSubtitle =>
      'Tes radios, tes albums et tes podcasts, dans une seule app.';

  @override
  String get welcomeRadiosTitle => 'Des radios du monde entier';

  @override
  String get welcomeRadiosText =>
      'Plus de 50 000 stations à chercher par nom, ville ou style, avec le titre en cours et sa pochette.';

  @override
  String get welcomeAlbumsTitle => 'Tes albums, où qu\'ils soient';

  @override
  String get welcomeAlbumsText =>
      'Sur cet appareil, un disque, Nextcloud, Bandcamp ou ton serveur Subsonic, avec la qualité du son affichée.';

  @override
  String get welcomeArtistsTitle => 'Soutiens les artistes';

  @override
  String get welcomeArtistsText =>
      'Player lit ta musique, mais rien ne remplace un vrai soutien : achète leurs albums, en CD, en vinyle ou en téléchargement, et va les voir en concert.';

  @override
  String get welcomePodcastsTitle => 'Tes podcasts';

  @override
  String get welcomePodcastsText =>
      'Abonne-toi depuis l\'annuaire Apple Podcasts. Player se souvient où tu t\'es arrêté.';

  @override
  String get welcomeMoreTitle => 'Et tout le reste';

  @override
  String get welcomeMoreTextDesktop =>
      'Thèmes, égaliseur, paroles, mini lecteur toujours au premier plan, réveil en musique, enregistrement des radios et pochettes à choisir sur internet ou sur ton disque.';

  @override
  String get welcomeMoreTextAndroid =>
      'Thèmes, égaliseur, paroles, réveil en musique, écoute hors ligne et pochettes à choisir sur internet ou dans ton téléphone.';

  @override
  String get welcomeSelection =>
      'Une sélection de radios et de podcasts t\'attend pour commencer : garde, change ou supprime ce que tu veux.';

  @override
  String get welcomeAsksTitle => 'Ce que Player te demandera, et pourquoi';

  @override
  String get welcomeAsksText =>
      'Player ne demande un accès qu\'au moment où il en a besoin. Tu peux tout refuser : seule la fonction concernée sera indisponible.';

  @override
  String get welcomeFoldersTitle => 'Dossiers de musique';

  @override
  String get welcomeFoldersText =>
      'Player ne lit que les dossiers que tu choisis, jamais le reste de ton appareil.';

  @override
  String get welcomeNotificationsTitle => 'Notifications';

  @override
  String get welcomeNotificationsText =>
      'Pour la lecture en arrière-plan, le réveil et les nouveaux épisodes.';

  @override
  String get welcomePasswordsTitle => 'Comptes';

  @override
  String get welcomePasswordsText =>
      'Si tu connectes Nextcloud ou un serveur Subsonic, l\'accès est rangé, chiffré, dans le coffre-fort du système.';

  @override
  String get welcomeNoTracking =>
      'Ni compte, ni publicité, ni statistiques. Player ne contacte internet que pour ce que tu écoutes et pour tes recherches de radios (radio-browser.info), de podcasts, de pochettes (Apple, Deezer, MusicBrainz) et de paroles.';

  @override
  String get welcomeStartTitle => 'Par où commencer ?';

  @override
  String get welcomeStartText =>
      'Tout reste possible plus tard, depuis chaque onglet et les Réglages.';

  @override
  String get welcomeSearchRadio => 'Chercher une radio';

  @override
  String get welcomeSearchRadioText => 'Dans l\'annuaire mondial';

  @override
  String get welcomeAddMusic => 'Ajouter ma musique';

  @override
  String get welcomeAddMusicTextDesktop =>
      'Un dossier de l\'ordinateur, d\'un disque ou synchronisé';

  @override
  String get welcomeAddMusicTextAndroid =>
      'Un dossier du téléphone ou de la carte SD';

  @override
  String get welcomeNextcloudText => 'Lue en direct, sans rien télécharger';

  @override
  String get welcomeOtherClouds => 'OneDrive, Google Drive…';

  @override
  String get welcomeOtherCloudsText =>
      'Comment écouter ta musique qui s\'y trouve';

  @override
  String get welcomeSubsonicText => 'Ta collection ou ton serveur';

  @override
  String get welcomePodcastText => 'Dans l\'annuaire Apple Podcasts';

  @override
  String get seeWelcomeAgain => 'Revoir l\'accueil';

  @override
  String get hiResBadge => 'Hi-Res sans perte';

  @override
  String get losslessBadge => 'Sans perte';

  @override
  String soundQuality(String quality) {
    return 'Qualité du son : $quality';
  }

  @override
  String get miniPlayer => 'Mini lecteur';

  @override
  String get miniPlayerShortcut => 'Mini lecteur (Ctrl+Maj+M)';

  @override
  String get miniPlayerHelp =>
      'Une petite fenêtre avec la pochette et les boutons de lecture. Ctrl+Maj+M pour y aller et revenir.';

  @override
  String get alwaysOnTop => 'Toujours au premier plan';

  @override
  String get alwaysOnTopHelp =>
      'Le mini lecteur reste au-dessus des autres fenêtres.';

  @override
  String get backToBigWindow => 'Revenir à la grande fenêtre (Échap)';

  @override
  String get recordCrate => 'Bac à vinyles';

  @override
  String get showAsRecords => 'Afficher dans le bac à vinyles';

  @override
  String get records => 'Vinyles';

  @override
  String get grid => 'Grille';

  @override
  String get recordCrateHint => 'poser le disque sur la platine';

  @override
  String get recordCrateHelp => 'Comment utiliser le bac à vinyles';

  @override
  String recordPosition(int position, int count) {
    return '$position sur $count';
  }

  @override
  String get seeTracks => 'Voir les morceaux';

  @override
  String get tracksUnavailable => 'Morceaux indisponibles';

  @override
  String get tracksUnavailableHelp =>
      'Player n\'a pas pu lire les morceaux de cet album. Vérifie ta connexion, puis réessaie.';

  @override
  String get lookingForAlbums => 'Recherche de tes albums…';

  @override
  String get noAlbumsInFolders => 'Aucun album trouvé dans tes dossiers.';

  @override
  String get newRecordCrate => 'Nouveau : le bac à vinyles';

  @override
  String get newRecordCrateText =>
      'Feuillette tes albums comme chez un disquaire.';

  @override
  String get yourRecordCrate => 'Ton bac à vinyles';

  @override
  String get crateFlip => 'Feuillette';

  @override
  String get crateFlipText =>
      'Glisse un doigt de haut en bas sur les pochettes, ou de bas en haut.';

  @override
  String get crateJump => 'Saute à un artiste';

  @override
  String get crateJumpText =>
      'Fais glisser ton doigt sur les lettres, à droite.';

  @override
  String get cratePlay => 'Écoute un disque';

  @override
  String get cratePlayText =>
      'Touche la pochette de devant : le disque se pose sur la platine.';

  @override
  String get cratePick => 'Choisis un morceau';

  @override
  String get cratePickText => 'Touche la liste, à côté du titre de l\'album.';

  @override
  String get crateBack => 'Reviens à la grille';

  @override
  String get crateBackText => 'Touche « Grille », en haut à droite.';

  @override
  String get crateStart => 'Commencer';

  @override
  String get close => 'Fermer';
}
