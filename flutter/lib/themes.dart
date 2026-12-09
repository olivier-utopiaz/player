// Player themes, as on Mac and iPhone: the style of the full player (Player, Retro 2000, Hi-fi 80,
// Cassette, Vinyl, Neon), which also gives its color to the whole app, and light, dark or automatic mode.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'design.dart';
import 'l10n/l10n.dart';
import 'stores.dart';
import 'ui.dart';

enum PlayerSkin { standard, retro, hifi, cassette, vinyl, neon }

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
      };

  String get description => switch (this) {
        PlayerSkin.standard => tr.skinStandardHelp,
        PlayerSkin.retro => tr.skinRetroHelp,
        PlayerSkin.hifi => tr.skinHifiHelp,
        PlayerSkin.cassette => tr.skinCassetteHelp,
        PlayerSkin.vinyl => tr.skinVinylHelp,
        PlayerSkin.neon => tr.skinNeonHelp,
      };

  IconData get icon => switch (this) {
        PlayerSkin.standard => Icons.music_note_rounded,
        PlayerSkin.retro => Icons.graphic_eq_rounded,
        PlayerSkin.hifi => Icons.speed_rounded,
        PlayerSkin.cassette => Icons.radio_rounded,
        PlayerSkin.vinyl => Icons.album_rounded,
        PlayerSkin.neon => Icons.auto_awesome_rounded,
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
      };
}

final themeSettings = ThemeSettings();

class ThemeSettings extends ChangeNotifier {
  PlayerSkin skin = PlayerSkin.standard;
  Appearance appearance = Appearance.system;
  AccentChoice accentChoice = AccentChoice.theme;

  void load() {
    skin = PlayerSkin.values.where((s) => s.name == prefs.getString('skin')).firstOrNull ?? PlayerSkin.standard;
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
                  for (final s in PlayerSkin.values) _SkinCard(s, selected: themeSettings.skin == s),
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
  const SkinArtwork({super.key, required this.skin, required this.size, required this.playing, required this.child});
  final PlayerSkin skin;
  final double size;
  final bool playing;
  final Widget child;

  @override
  State<SkinArtwork> createState() => _SkinArtworkState();
}

class _SkinArtworkState extends State<SkinArtwork> with SingleTickerProviderStateMixin {
  late final _spin = AnimationController(vsync: this, duration: const Duration(seconds: 4));

  bool get _turns => widget.skin == PlayerSkin.vinyl || widget.skin == PlayerSkin.cassette;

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
        // Black grooved record, with the artwork as the label in the center.
        return SizedBox(
          width: s,
          height: s,
          child: RotationTransition(
            turns: _spin,
            child: CustomPaint(
              painter: _VinylPainter(),
              child: Center(child: ClipOval(child: SizedBox(width: s * 0.42, height: s * 0.42, child: widget.child))),
            ),
          ),
        );
      case PlayerSkin.cassette:
        return SizedBox(
          width: s,
          height: s * 0.66,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0xFF2D2A2E),
              borderRadius: BorderRadius.circular(s * 0.05),
              boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 16, offset: Offset(0, 8))],
            ),
            child: Padding(
              padding: EdgeInsets.all(s * 0.05),
              child: Column(children: [
                // Label: the artwork as a strip.
                Expanded(
                  flex: 5,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(s * 0.02),
                    child: SizedBox(width: double.infinity, child: FittedBox(fit: BoxFit.cover, clipBehavior: Clip.hardEdge, child: SizedBox(width: s, height: s, child: widget.child))),
                  ),
                ),
                SizedBox(height: s * 0.03),
                Expanded(
                  flex: 3,
                  child: Container(
                    decoration: BoxDecoration(color: p.display, borderRadius: BorderRadius.circular(s * 0.1)),
                    child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                      for (var i = 0; i < 2; i++)
                        RotationTransition(turns: _spin, child: CustomPaint(size: Size.square(s * 0.15), painter: _ReelPainter())),
                    ]),
                  ),
                ),
              ]),
            ),
          ),
        );
      case PlayerSkin.neon:
        return Container(
          width: s,
          height: s,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: p.accent, width: 2),
            boxShadow: [
              BoxShadow(color: p.accent.withValues(alpha: 0.7), blurRadius: 24),
              BoxShadow(color: p.lcd.withValues(alpha: 0.45), blurRadius: 48, spreadRadius: 4),
            ],
          ),
          child: ClipRRect(borderRadius: BorderRadius.circular(14), child: widget.child),
        );
      case PlayerSkin.retro:
      case PlayerSkin.hifi:
        // Device front panel: beveled edge, screws in the corners.
        final face = widget.skin == PlayerSkin.hifi ? const [Color(0xFFF0F2F5), Color(0xFF9A9EA6)] : const [Color(0xFF60647A), Color(0xFF2C2F3A)];
        return Container(
          width: s,
          height: s,
          padding: EdgeInsets.all(s * 0.06),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(s * 0.04),
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: face),
            boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 18, offset: Offset(0, 10))],
          ),
          child: ClipRRect(borderRadius: BorderRadius.circular(s * 0.015), child: widget.child),
        );
    }
  }
}

class _VinylPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = math.min(size.width, size.height) / 2;
    canvas.drawCircle(c + const Offset(0, 6), r, Paint()..color = Colors.black38..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12));
    canvas.drawCircle(c, r, Paint()..color = const Color(0xFF111111));
    final groove = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = Colors.white.withValues(alpha: 0.06);
    for (var g = r * 0.25; g < r * 0.97; g += r * 0.035) {
      canvas.drawCircle(c, g, groove);
    }
    // Reflection, which turns with the record.
    final shine = Paint()
      ..shader = SweepGradient(colors: [Colors.transparent, Colors.white.withValues(alpha: 0.12), Colors.transparent, Colors.white.withValues(alpha: 0.08), Colors.transparent])
          .createShader(Rect.fromCircle(center: c, radius: r));
    canvas.drawCircle(c, r, shine);
    canvas.drawCircle(c, r * 0.03, Paint()..color = Colors.black);
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

class _ReelPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    canvas.drawCircle(c, r, Paint()..color = const Color(0xFFFAF6EE));
    final spoke = Paint()
      ..color = const Color(0xFF2D2A2E)
      ..strokeWidth = r * 0.22
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 6; i++) {
      final a = i * math.pi / 3;
      canvas.drawLine(c + Offset(math.cos(a), math.sin(a)) * r * 0.25, c + Offset(math.cos(a), math.sin(a)) * r * 0.72, spoke);
    }
    canvas.drawCircle(c, r * 0.2, Paint()..color = const Color(0xFF2D2A2E));
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}
