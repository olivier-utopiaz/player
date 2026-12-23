// Player themes, as on Mac and iPhone: the style of the full player (Player, Retro 2000, Hi-fi 80,
// Cassette, Vinyl, Neon), which also gives its color to the whole app, and light, dark or automatic mode.

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'design.dart';
import 'l10n/l10n.dart';
import 'play_store.dart';
import 'pocket_player.dart' show PocketGeometry;
import 'stores.dart';
import 'ui.dart';

enum PlayerSkin {
  standard, retro, hifi, cassette, vinyl, neon, pocket;

  /// The themes offered in this build.
  static List<PlayerSkin> get available => [for (final s in values) if (s != pocket || hasPocketTheme) s];
}

enum Appearance { system, light, dark }

/// Accent color of the interface, chosen apart from the player theme (Android, Windows, Linux).
enum AccentChoice { theme, red, cyan, blue, green, violet, amber }

extension AccentChoiceInfo on AccentChoice {
  String get label => switch (this) {
        AccentChoice.theme => tr.accentTheme,
        AccentChoice.red => tr.accentRed,
        AccentChoice.cyan => tr.accentCyan,
        AccentChoice.blue => tr.accentBlue,
        AccentChoice.green => tr.accentGreen,
        AccentChoice.violet => tr.accentViolet,
        AccentChoice.amber => tr.accentAmber,
      };

  /// The color, tuned for dark backgrounds (darkened automatically in light mode). Null: the theme's.
  Color? get color => switch (this) {
        AccentChoice.theme => null,
        AccentChoice.red => playerRedDark,
        AccentChoice.cyan => const Color(0xFF22C7E0),
        AccentChoice.blue => const Color(0xFF4C8DFF),
        AccentChoice.green => const Color(0xFF34D399),
        AccentChoice.violet => const Color(0xFF9B7BFF),
        AccentChoice.amber => const Color(0xFFF5A524),
      };
}

/// Colors of a theme (taken from the Player for Mac themes).
class SkinPalette {
  const SkinPalette({
    required this.background,
    required this.accent,
    required this.text,
    required this.secondary,
    required this.display,
    required this.lcd,
    this.font,
  });

  /// Gradient of the full player's background (top, bottom).
  final List<Color> background;
  final Color accent;
  final Color text, secondary;

  /// Display background and the color of its letters.
  final Color display, lcd;

  /// Font of the full player's texts (null = the system's).
  final String? font;
}

extension PlayerSkinInfo on PlayerSkin {
  String get label => switch (this) {
        PlayerSkin.standard => 'Player',
        PlayerSkin.retro => tr.skinRetro,
        PlayerSkin.hifi => tr.skinHifi,
        PlayerSkin.cassette => tr.skinCassette,
        PlayerSkin.vinyl => tr.skinVinyl,
        PlayerSkin.neon => tr.skinNeon,
        PlayerSkin.pocket => tr.skinPocket,
      };

  String get description => switch (this) {
        PlayerSkin.standard => tr.skinStandardHelp,
        PlayerSkin.retro => tr.skinRetroHelp,
        PlayerSkin.hifi => tr.skinHifiHelp,
        PlayerSkin.cassette => tr.skinCassetteHelp,
        PlayerSkin.vinyl => tr.skinVinylHelp,
        PlayerSkin.neon => tr.skinNeonHelp,
        PlayerSkin.pocket => tr.skinPocketHelp,
      };

  IconData get icon => switch (this) {
        PlayerSkin.standard => Icons.music_note_rounded,
        PlayerSkin.retro => Icons.graphic_eq_rounded,
        PlayerSkin.hifi => Icons.speed_rounded,
        PlayerSkin.cassette => Icons.radio_rounded,
        PlayerSkin.vinyl => Icons.album_rounded,
        PlayerSkin.neon => Icons.auto_awesome_rounded,
        PlayerSkin.pocket => Icons.smartphone_rounded,
      };

  /// The themes that show title and artist on an illuminated display.
  bool get hasDisplay => this == PlayerSkin.retro || this == PlayerSkin.hifi;

  SkinPalette get palette => switch (this) {
        PlayerSkin.standard => const SkinPalette(
            background: [Color(0xFF1F2333), Color(0xFF0B0D14)], accent: playerRedDark,
            text: Colors.white, secondary: Color(0xFFA3A9BB), display: Color(0xFF0E1018), lcd: Colors.white),
        PlayerSkin.retro => const SkinPalette(
            background: [Color(0xFF2A2C36), Color(0xFF101116)], accent: Color(0xFFF0A020),
            text: Colors.white, secondary: Color(0xFF9AA0B0), display: Color(0xFF040705), lcd: Color(0xFF34FF5A), font: 'monospace'),
        PlayerSkin.hifi => const SkinPalette(
            background: [Color(0xFF1E1E21), Color(0xFF070708)], accent: Color(0xFFFF8A2A),
            text: Colors.white, secondary: Color(0xFFA9ADB4), display: Color(0xFF031118), lcd: Color(0xFF4FE3FF)),
        PlayerSkin.cassette => const SkinPalette(
            background: [Color(0xFFF6B35E), Color(0xFFD9573B)], accent: Color(0xFFFFD23F),
            text: Color(0xFF2B160C), secondary: Color(0xFF5C2E1C), display: Color(0xFFF4ECD8), lcd: Color(0xFF1D3F8F)),
        PlayerSkin.vinyl => const SkinPalette(
            background: [Color(0xFF5E3D24), Color(0xFF24150B)], accent: Color(0xFFD8A657),
            text: Color(0xFFF6EAD7), secondary: Color(0xFFC9B393), display: Color(0xFF111111), lcd: Color(0xFFF3D9A4), font: 'serif'),
        PlayerSkin.neon => const SkinPalette(
            background: [Color(0xFF1E0838), Color(0xFF05010D)], accent: Color(0xFFFF3CAC),
            text: Colors.white, secondary: Color(0xFFC6A8FF), display: Color(0xFF07020C), lcd: Color(0xFF2DE2FF)),
        PlayerSkin.pocket => const SkinPalette(
            background: [Color(0xFF3A3F4A), Color(0xFF121418)], accent: Color(0xFF3C82E6),
            text: Colors.white, secondary: Color(0xFFB4BAC4), display: Colors.white, lcd: Color(0xFF111418)),
      };
}

final themeSettings = ThemeSettings();

class ThemeSettings extends ChangeNotifier {
  PlayerSkin skin = PlayerSkin.standard;
  Appearance appearance = Appearance.system;
  AccentChoice accentChoice = AccentChoice.theme;

  void load() {
    skin = PlayerSkin.available.where((s) => s.name == prefs.getString('skin')).firstOrNull ?? PlayerSkin.standard;
    appearance = Appearance.values.where((a) => a.name == prefs.getString('appearance')).firstOrNull ?? Appearance.system;
    accentChoice = AccentChoice.values.where((a) => a.name == prefs.getString('accent')).firstOrNull ?? AccentChoice.theme;
  }

  ThemeMode get mode => switch (appearance) {
        Appearance.system => ThemeMode.system,
        Appearance.light => ThemeMode.light,
        Appearance.dark => ThemeMode.dark,
      };

  /// Color of the whole app: the accent chosen, otherwise that of the chosen theme.
  Color get accent => accentChoice.color ?? skin.palette.accent;

  /// Accent of the interface in light or dark mode: Player's red has a refined tone for each.
  Color accentFor(Brightness b) {
    final red = accentChoice == AccentChoice.red || (accentChoice == AccentChoice.theme && skin == PlayerSkin.standard);
    return red ? (b == Brightness.dark ? playerRedDark : playerRedLight) : accent;
  }

  void setAccent(AccentChoice a) {
    accentChoice = a;
    prefs.setString('accent', a.name);
    notifyListeners();
  }

  void setSkin(PlayerSkin s) {
    skin = s;
    prefs.setString('skin', s.name);
    notifyListeners();
  }

  void setAppearance(Appearance a) {
    appearance = a;
    prefs.setString('appearance', a.name);
    notifyListeners();
  }
}

String appearanceLabel(Appearance a) => switch (a) {
      Appearance.system => tr.appearanceAuto,
      Appearance.light => tr.appearanceLight,
      Appearance.dark => tr.appearanceDark,
    };

// MARK: Theme choice

class ThemesPage extends StatelessWidget {
  const ThemesPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr.themes)),
      body: ListenableBuilder(
        listenable: themeSettings,
        builder: (context, _) => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
              SectionHeader(tr.appearance),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SegmentedButton<Appearance>(
                  segments: [
                    for (final a in Appearance.values)
                      ButtonSegment(
                        value: a,
                        label: Text(appearanceLabel(a)),
                        icon: Icon(switch (a) {
                          Appearance.system => Icons.brightness_auto_outlined,
                          Appearance.light => Icons.light_mode_outlined,
                          Appearance.dark => Icons.dark_mode_outlined,
                        }),
                      ),
                  ],
                  selected: {themeSettings.appearance},
                  onSelectionChanged: (s) => themeSettings.setAppearance(s.first),
                ),
              ),
              SectionHeader(tr.accentColor),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(tr.accentColorHelp, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
              ),
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final a in AccentChoice.values) _AccentSwatch(a, selected: themeSettings.accentChoice == a),
                ]),
              ),
              SectionHeader(tr.playerTheme),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(tr.playerThemeHelp, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
              ),
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Wrap(spacing: 12, runSpacing: 12, children: [
                  for (final s in PlayerSkin.available) _SkinCard(s, selected: themeSettings.skin == s),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// A round color sample with its name; the "Theme" choice shows the player theme's own color.
class _AccentSwatch extends StatelessWidget {
  const _AccentSwatch(this.choice, {required this.selected});
  final AccentChoice choice;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final b = Theme.of(context).brightness;
    final c = PlayerDesign.readableAccent(choice.color ?? themeSettings.skin.palette.accent, b);
    return Semantics(
      selected: selected,
      button: true,
      label: choice.label,
      child: InkWell(
        borderRadius: BorderRadius.circular(PlayerDesign.radius),
        onTap: () => themeSettings.setAccent(choice),
        child: SizedBox(
          width: 72,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: ExcludeSemantics(
              child: Column(children: [
                Container(
                  width: 34,
                  height: 34,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: selected ? c : Colors.transparent, width: 2)),
                  child: DecoratedBox(
                    decoration: BoxDecoration(shape: BoxShape.circle, color: c),
                    // "Theme" carries a small mark: its color follows the player theme.
                    child: selected
                        ? Icon(Icons.check_rounded, size: 16, color: PlayerDesign.on(c))
                        : (choice == AccentChoice.theme ? Icon(Icons.auto_awesome, size: 14, color: PlayerDesign.on(c)) : null),
                  ),
                ),
                const SizedBox(height: 6),
                Text(choice.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: selected ? scheme.onSurface : scheme.onSurfaceVariant)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _SkinCard extends StatelessWidget {
  const _SkinCard(this.skin, {required this.selected});
  final PlayerSkin skin;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final p = skin.palette;
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      selected: selected,
      button: true,
      label: '${skin.label}. ${skin.description}',
      child: InkWell(
        borderRadius: BorderRadius.circular(PlayerDesign.radius),
        onTap: () => themeSettings.setSkin(skin),
        child: Container(
          width: 228,
          // Thin edge; the chosen theme gets the accent edge and a soft ring instead of a thick frame.
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(PlayerDesign.radius),
            boxShadow: selected ? [BoxShadow(color: scheme.primary.withValues(alpha: 0.25), blurRadius: 0, spreadRadius: 3)] : null,
          ),
          // The edge is painted above the preview: drawn underneath, the preview's corners cut it.
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(PlayerDesign.radius),
            border: Border.all(color: selected ? scheme.primary : scheme.outlineVariant, width: selected ? 1.5 : 1),
          ),
          clipBehavior: Clip.antiAlias,
          child: ExcludeSemantics(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                height: 120,
                decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: p.background)),
                child: Center(
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    SkinArtwork(skin: skin, size: 84, playing: false, child: Container(color: p.accent, child: Icon(skin.icon, color: Colors.white, size: 36))),
                    if (skin.hasDisplay) ...[
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                        decoration: BoxDecoration(color: p.display, borderRadius: BorderRadius.circular(4)),
                        child: Text('FIP\n128k', style: TextStyle(color: p.lcd, fontFamily: 'monospace', fontSize: 12, height: 1.2)),
                      ),
                    ],
                  ]),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text(skin.label, style: const TextStyle(fontWeight: FontWeight.w600))),
                    if (selected) Icon(Icons.check_circle, color: scheme.primary, size: 20),
                  ]),
                  const SizedBox(height: 2),
                  Text(skin.description, maxLines: 3, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

// MARK: Artwork dressed according to the theme

/// The full player's artwork, dressed by the theme: spinning record (Vinyl),
/// cassette with spinning reels (Cassette), glowing frame (Neon), device front panel (Retro, Hi-fi).
class SkinArtwork extends StatefulWidget {
  const SkinArtwork({super.key, required this.skin, required this.size, required this.playing, required this.child, this.label});
  final PlayerSkin skin;
  final double size;
  final bool playing;
  final Widget child;

  /// Title written on the cassette label (null: none).
  final String? label;

  @override
  State<SkinArtwork> createState() => _SkinArtworkState();
}

class _SkinArtworkState extends State<SkinArtwork> with SingleTickerProviderStateMixin {
  // One turn in 1.8 s: a record at 33 1/3 rpm; the cassette reels use the same pace.
  late final _spin = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));

  bool get _turns => widget.skin == PlayerSkin.vinyl || widget.skin == PlayerSkin.cassette || widget.skin == PlayerSkin.hifi;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(SkinArtwork old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    // No animation when the system asks to reduce motion.
    final still = WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.disableAnimations;
    if (_turns && widget.playing && !still) {
      if (!_spin.isAnimating) _spin.repeat();
    } else {
      _spin.stop();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    final p = widget.skin.palette;
    switch (widget.skin) {
      case PlayerSkin.standard:
        return ClipRRect(borderRadius: BorderRadius.circular(12), child: SizedBox(width: s, height: s, child: widget.child));
      case PlayerSkin.vinyl:
        return _Turntable(size: s, spin: _spin, playing: widget.playing, child: widget.child);
      case PlayerSkin.pocket:
        // Theme gallery: the case with the artwork on its screen (the full player uses PocketPlayer).
        final h = s / PocketGeometry.aspect > s ? s : s / PocketGeometry.aspect;
        final w = h * PocketGeometry.aspect;
        final r = PocketGeometry.screen;
        return SizedBox(
          width: w,
          height: h,
          child: Stack(children: [
            Positioned.fill(child: Image.asset('assets/skins/pocket.webp', fit: BoxFit.fill, filterQuality: FilterQuality.medium)),
            Positioned(left: r.left * w, top: r.top * h, width: r.width * w, height: r.height * h, child: widget.child),
          ]),
        );
      case PlayerSkin.cassette:
        return _Cassette(size: s, spin: _spin, label: widget.label, child: widget.child);
      case PlayerSkin.neon:
        return _NeonFrame(size: s, accent: p.accent, second: p.lcd, child: widget.child);
      case PlayerSkin.retro:
        return _Faceplate(size: s, asset: 'assets/skins/retro.webp', aspect: 900 / 898,
            screen: const Rect.fromLTRB(0.262, 0.142, 0.736, 0.616), lcd: true, child: widget.child);
      case PlayerSkin.hifi:
        return _Faceplate(size: s, asset: 'assets/skins/hifi.webp', aspect: 900 / 902,
            screen: const Rect.fromLTRB(0.275, 0.135, 0.725, 0.585), meters: widget.playing ? _spin : null, child: widget.child);
    }
  }
}

/// A black record: fine grooves, gaps between the tracks and a pressed lead-in rim.
class _VinylPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = math.min(size.width, size.height) / 2;
    canvas.drawCircle(c + Offset(0, r * 0.02), r, Paint()..color = Colors.black45..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.04));
    canvas.drawCircle(c, r, Paint()..color = const Color(0xFF0C0C0D));
    final groove = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.5, r * 0.003);
    // Fixed pseudo-random pattern, so the grooves do not flicker from frame to frame.
    final rnd = math.Random(7);
    final step = math.max(1.2, r * 0.008);
    for (var g = r * 0.36; g < r * 0.955; g += step) {
      final gap = [0.5, 0.62, 0.74, 0.86].any((t) => (g / r - t).abs() < 0.008);
      groove.color = Colors.white.withValues(alpha: gap ? 0.0 : 0.025 + rnd.nextDouble() * 0.035);
      canvas.drawCircle(c, g, groove);
    }
    // Smooth lead-in rim and run-out area.
    canvas.drawCircle(c, r * 0.975, Paint()..style = PaintingStyle.stroke..strokeWidth = r * 0.035..color = const Color(0xFF151517));
    canvas.drawCircle(c, r * 0.35, Paint()..style = PaintingStyle.stroke..strokeWidth = r * 0.02..color = const Color(0xFF18181A));
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

/// Light reflected by the grooves. It does not turn with the record, as under a real lamp.
class _VinylShinePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = math.min(size.width, size.height) / 2;
    final rect = Rect.fromCircle(center: c, radius: r);
    final shine = Paint()
      ..shader = SweepGradient(
        transform: const GradientRotation(-0.6),
        colors: [
          Colors.transparent, Colors.white.withValues(alpha: 0.16), Colors.transparent, Colors.transparent,
          Colors.transparent, Colors.white.withValues(alpha: 0.12), Colors.transparent, Colors.transparent,
        ],
        stops: const [0.0, 0.06, 0.13, 0.5, 0.5, 0.56, 0.63, 1.0],
      ).createShader(rect);
    final ring = Path()
      ..addOval(Rect.fromCircle(center: c, radius: r * 0.96))
      ..addOval(Rect.fromCircle(center: c, radius: r * 0.36))
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(ring, shine);
    canvas.drawCircle(c, r * 0.022, Paint()..shader = const RadialGradient(colors: [Color(0xFFF2F2F2), Color(0xFF7A7A7A)]).createShader(Rect.fromCircle(center: c, radius: r * 0.022)));
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

/// Photo-realistic 1980s cassette: the shell is a picture, the two reel hubs turn over it,
/// and the title is written on the label.
class _Cassette extends StatelessWidget {
  const _Cassette({required this.size, required this.spin, required this.child, this.label});
  final double size;
  final Animation<double> spin;
  final Widget child;
  final String? label;

  // Geometry of assets/skins/cassette.webp, as fractions of its width and height.
  static const _aspect = 1200 / 743;
  static const _hubs = [Offset(0.2924, 0.4601), Offset(0.7067, 0.4601)];
  static const _hubRadius = 0.0573;

  @override
  Widget build(BuildContext context) {
    final w = size;
    final h = size / _aspect;
    final hub = w * _hubRadius;
    return SizedBox(
      width: w,
      height: h,
      child: Stack(children: [
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(w * 0.03),
              boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 18, offset: Offset(0, 10))],
            ),
            child: Image.asset('assets/skins/cassette.webp', fit: BoxFit.fill, filterQuality: FilterQuality.medium),
          ),
        ),
        for (final (i, c) in _hubs.indexed)
          Positioned(
            left: c.dx * w - hub,
            top: c.dy * h - hub,
            width: hub * 2,
            height: hub * 2,
            child: RotationTransition(
              turns: spin,
              child: Image.asset(i == 0 ? 'assets/skins/cassette-hub-l.webp' : 'assets/skins/cassette-hub-r.webp', filterQuality: FilterQuality.medium),
            ),
          ),
        // The label: the artwork as a small sticker, the title in ink.
        Positioned(
          left: w * 0.1,
          right: w * 0.1,
          top: h * 0.105,
          height: h * 0.2,
          child: Row(children: [
            AspectRatio(
              aspectRatio: 1,
              child: DecoratedBox(
                decoration: const BoxDecoration(boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 2, offset: Offset(0, 1))]),
                child: ClipRRect(borderRadius: BorderRadius.circular(w * 0.006), child: child),
              ),
            ),
            SizedBox(width: w * 0.03),
            if (label != null && size > 120)
              Expanded(
                child: Text(
                  label!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: w * 0.042,
                    height: 1.15,
                    fontWeight: FontWeight.w600,
                    fontStyle: FontStyle.italic,
                    color: const Color(0xFF1D3F8F),
                  ),
                ),
              ),
          ]),
        ),
      ]),
    );
  }
}

/// Photo-realistic metal DJ turntable: the deck and the tonearm are pictures, the record is drawn
/// and turns, and the arm swings onto the record while playing.
class _Turntable extends StatelessWidget {
  const _Turntable({required this.size, required this.spin, required this.playing, required this.child});
  final double size;
  final Animation<double> spin;
  final bool playing;
  final Widget child;

  // Geometry of assets/skins/turntable.webp and tonearm.webp, as fractions.
  static const _aspect = 1200 / 930;
  static const _platter = Offset(0.389, 0.499);
  static const _recordRadius = 0.305; // of the deck width
  static const _pivot = Offset(0.831, 0.258);
  static const _armAspect = 260 / 960;
  static const _armPivot = Offset(0.442, 0.197); // in the tonearm picture
  static const _armHeight = 0.597; // of the deck width

  @override
  Widget build(BuildContext context) {
    final w = size;
    final h = size / _aspect;
    final r = w * _recordRadius;
    final ah = w * _armHeight;
    final aw = ah * _armAspect;
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return SizedBox(
      width: w,
      height: h,
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned.fill(
          child: DecoratedBox(
            decoration: const BoxDecoration(boxShadow: [BoxShadow(color: Colors.black54, blurRadius: 22, offset: Offset(0, 12))]),
            child: Image.asset('assets/skins/turntable.webp', fit: BoxFit.fill, filterQuality: FilterQuality.medium),
          ),
        ),
        Positioned(
          left: _platter.dx * w - r,
          top: _platter.dy * h - r,
          width: r * 2,
          height: r * 2,
          child: RotationTransition(
            turns: spin,
            child: CustomPaint(
              painter: _VinylPainter(),
              child: Center(child: ClipOval(child: SizedBox(width: r * 0.68, height: r * 0.68, child: child))),
            ),
          ),
        ),
        Positioned(
          left: _platter.dx * w - r,
          top: _platter.dy * h - r,
          width: r * 2,
          height: r * 2,
          child: IgnorePointer(child: CustomPaint(painter: _VinylShinePainter())),
        ),
        Positioned(
          left: _pivot.dx * w - _armPivot.dx * aw,
          top: _pivot.dy * h - _armPivot.dy * ah,
          width: aw,
          height: ah,
          child: AnimatedRotation(
            // Resting beside the record, or swung onto its outer grooves.
            turns: (playing ? 27 : -4) / 360,
            alignment: Alignment(_armPivot.dx * 2 - 1, _armPivot.dy * 2 - 1),
            duration: still ? Duration.zero : const Duration(milliseconds: 900),
            curve: Curves.easeInOutCubic,
            child: Stack(clipBehavior: Clip.none, children: [
              // Shadow of the arm on the deck.
              Positioned.fill(
                left: w * 0.012,
                top: w * 0.016,
                child: ImageFiltered(
                  imageFilter: ui.ImageFilter.blur(sigmaX: w * 0.006, sigmaY: w * 0.006),
                  child: Image.asset('assets/skins/tonearm.webp', fit: BoxFit.fill, color: Colors.black54, colorBlendMode: BlendMode.srcIn),
                ),
              ),
              Positioned.fill(child: Image.asset('assets/skins/tonearm.webp', fit: BoxFit.fill, filterQuality: FilterQuality.medium)),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// A device front (Retro 2000 MP3 player, Hi-fi 80 faceplate) whose screen shows the artwork.
/// Hi-fi 80 also has two VU meters, whose needles move while playing.
class _Faceplate extends StatelessWidget {
  const _Faceplate({required this.size, required this.asset, required this.aspect, required this.screen, required this.child, this.lcd = false, this.meters});
  final double size;
  final String asset;
  final double aspect;
  final Rect screen;
  final Widget child;

  /// Thin pixel grid over the artwork, as on an LCD screen.
  final bool lcd;

  /// Ticks while playing, to move the VU meters (null: needles at rest).
  final Animation<double>? meters;

  // The two VU meter windows of assets/skins/hifi.webp.
  static const _vu = [Rect.fromLTRB(0.266, 0.668, 0.477, 0.776), Rect.fromLTRB(0.523, 0.668, 0.734, 0.776)];

  @override
  Widget build(BuildContext context) {
    final w = size;
    final h = size / aspect;
    Positioned at(Rect r, Widget c) => Positioned(left: r.left * w, top: r.top * h, width: r.width * w, height: r.height * h, child: c);
    return SizedBox(
      width: w,
      height: h,
      child: Stack(children: [
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(w * 0.03),
              boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 22, offset: Offset(0, 12))],
            ),
            child: Image.asset(asset, fit: BoxFit.fill, filterQuality: FilterQuality.medium),
          ),
        ),
        at(
          screen,
          Stack(fit: StackFit.expand, children: [
            child,
            if (lcd) CustomPaint(painter: _PixelGridPainter()),
            // Glass glare across the screen.
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0x33FFFFFF), Color(0x08FFFFFF), Colors.transparent, Colors.transparent],
                  stops: [0, 0.35, 0.36, 1],
                ),
              ),
            ),
            // Inner shadow of the recessed window.
            DecoratedBox(decoration: BoxDecoration(border: Border.all(color: Colors.black.withValues(alpha: 0.5), width: w * 0.004))),
          ]),
        ),
        if (asset.endsWith('hifi.webp'))
          for (final (i, r) in _vu.indexed)
            at(
              r,
              meters == null
                  ? CustomPaint(painter: _VuPainter(level: 0))
                  : AnimatedBuilder(
                      animation: meters!,
                      builder: (context, child) => CustomPaint(painter: _VuPainter(level: _level(meters!.value, i))),
                    ),
            ),
      ]),
    );
  }

  /// A lively level between 0 and 1, different for each channel (the app has no real level to read).
  static double _level(double t, int channel) {
    final x = t * 2 * math.pi;
    final v = 0.55 + 0.18 * math.sin(x * 3 + channel * 1.7) + 0.12 * math.sin(x * 7 + channel) + 0.08 * math.sin(x * 13 + channel * 2.3);
    return v.clamp(0.0, 1.0);
  }
}

/// A backlit VU meter dial with its needle.
class _VuPainter extends CustomPainter {
  _VuPainter({required this.level});
  final double level;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rr = RRect.fromRectAndRadius(rect, Radius.circular(size.height * 0.06));
    canvas.drawRRect(rr, Paint()..shader = const RadialGradient(center: Alignment(0, 0.4), radius: 1.1, colors: [Color(0xFFFFF4D6), Color(0xFFF0DDB0), Color(0xFFC9AE78)]).createShader(rect));
    final pivot = Offset(size.width / 2, size.height * 1.08);
    final radius = size.height * 0.86;
    const from = -math.pi / 2 - 0.75, to = -math.pi / 2 + 0.75;
    final scale = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.height * 0.025
      ..color = const Color(0xFF2B2420);
    canvas.drawArc(Rect.fromCircle(center: pivot, radius: radius), from, to - from, false, scale);
    // Red zone above 0 dB.
    canvas.drawArc(Rect.fromCircle(center: pivot, radius: radius), from + (to - from) * 0.72, (to - from) * 0.28, false,
        Paint()..style = PaintingStyle.stroke..strokeWidth = size.height * 0.06..color = const Color(0xFFC8362A));
    for (var i = 0; i <= 10; i++) {
      final a = from + (to - from) * i / 10;
      final len = i % 5 == 0 ? 0.14 : 0.08;
      canvas.drawLine(pivot + Offset(math.cos(a), math.sin(a)) * radius, pivot + Offset(math.cos(a), math.sin(a)) * radius * (1 + len), scale);
    }
    final a = from + (to - from) * level.clamp(0.0, 1.0);
    canvas.drawLine(pivot, pivot + Offset(math.cos(a), math.sin(a)) * radius * 1.12,
        Paint()..strokeWidth = size.height * 0.03..color = const Color(0xFF151210)..strokeCap = StrokeCap.round);
    // Glass over the dial.
    canvas.drawRRect(rr, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x40FFFFFF), Colors.transparent]).createShader(rect));
    canvas.drawRRect(rr, Paint()..style = PaintingStyle.stroke..strokeWidth = size.height * 0.04..color = Colors.black26);
  }

  @override
  bool shouldRepaint(_VuPainter old) => old.level != level;
}

/// A thin grid of dark lines, as the pixels of an LCD screen.
class _PixelGridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final step = math.max(2.0, size.width / 120);
    final line = Paint()
      ..color = Colors.black.withValues(alpha: 0.18)
      ..strokeWidth = step * 0.25;
    for (var x = 0.0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
    }
    for (var y = 0.0; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

/// Neon: the artwork framed by two glowing tubes, pink and electric blue, mirrored on a glossy floor.
class _NeonFrame extends StatelessWidget {
  const _NeonFrame({required this.size, required this.accent, required this.second, required this.child});
  final double size;
  final Color accent, second;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final s = size;
    final tube = s * 0.012;
    Widget framed() => Container(
          width: s * 0.86,
          height: s * 0.86,
          padding: EdgeInsets.all(s * 0.03),
          decoration: BoxDecoration(
            color: const Color(0xFF0B0412),
            borderRadius: BorderRadius.circular(s * 0.06),
            border: Border.all(color: Color.lerp(accent, Colors.white, 0.45)!, width: tube),
            boxShadow: [
              BoxShadow(color: accent.withValues(alpha: 0.9), blurRadius: s * 0.03, spreadRadius: s * 0.004),
              BoxShadow(color: accent.withValues(alpha: 0.55), blurRadius: s * 0.12, spreadRadius: s * 0.01),
            ],
          ),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(s * 0.035),
              border: Border.all(color: Color.lerp(second, Colors.white, 0.45)!, width: tube * 0.8),
              boxShadow: [BoxShadow(color: second.withValues(alpha: 0.8), blurRadius: s * 0.03)],
            ),
            child: ClipRRect(borderRadius: BorderRadius.circular(s * 0.03), child: child),
          ),
        );
    return SizedBox(
      width: s,
      height: s,
      child: Stack(alignment: Alignment.topCenter, clipBehavior: Clip.none, children: [
        // Reflection on the glossy floor.
        Positioned(
          top: s * 0.88,
          child: IgnorePointer(
            child: ClipRect(
              child: SizedBox(
                width: s,
                height: s * 0.12,
                child: OverflowBox(
                  alignment: Alignment.topCenter,
                  maxHeight: s * 0.86,
                  child: ShaderMask(
                    shaderCallback: (r) => const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x66000000), Colors.transparent], stops: [0, 0.14])
                        .createShader(r),
                    blendMode: BlendMode.dstIn,
                    child: Transform.flip(flipY: true, child: framed()),
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(top: s * 0.02, child: framed()),
      ]),
    );
  }
}
