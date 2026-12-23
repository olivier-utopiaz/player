// The Google Play build of Player (flutter build appbundle --dart-define=PLAY_STORE=true).
// Like the App Store build, it leaves out what the store may refuse: radio recording, the Pocket theme
// and the Ko-fi link. The APK on GitHub and the desktop apps keep everything.

const playStore = bool.fromEnvironment('PLAY_STORE');

const hasRecording = !playStore;
const hasPocketTheme = !playStore;
const hasSupportLink = !playStore;

/// Google Play reserves access to all the phone's pictures (READ_MEDIA_IMAGES) for photo apps: that
/// build does not declare it. Covers stored next to the tracks are then looked up online instead.
const readsCoverFiles = !playStore;
