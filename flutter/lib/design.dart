// Player design for Android, Windows and Linux: cool, deep neutral surfaces (ink and navy in dark,
// pearl grey in light) that no longer take the hue of the theme, and the theme's color kept as an
// accent for what is active (playback, selection, sliders, current tab).
// The Mac, iPhone and iPad versions are native and do not use this file.

import 'dart:io';

import 'package:flutter/material.dart';

/// The neutral tones of one brightness, from the window's background to the most raised surface.
class _Neutrals {
  const _Neutrals({
    required this.window,
    required this.lowest,
    required this.surface,
    required this.low,
    required this.container,
    required this.high,
    required this.highest,
    required this.text,
    required this.secondary,
    required this.outline,
    required this.hairline,
  });

  /// Background of the window, behind the sidebar and the content panel.
  final Color window;
  final Color lowest, surface, low, container, high, highest;

  /// Text: main and secondary.
  final Color text, secondary;

  /// Visible outline (fields) and hairline (separators, card edges).
  final Color outline, hairline;
}

const _dark = _Neutrals(
  window: Color(0xFF0C0E15),
  lowest: Color(0xFF0A0C12),
  surface: Color(0xFF12151E),
  low: Color(0xFF161A24),
  container: Color(0xFF1B1F2A),
  high: Color(0xFF212532),
  highest: Color(0xFF292E3C),
  text: Color(0xFFE9EBF2),
  secondary: Color(0xFF9CA2B4),
  outline: Color(0xFF4B5166),
  hairline: Color(0xFF242836),
);

const _light = _Neutrals(
  window: Color(0xFFECEEF3),
  lowest: Color(0xFFFFFFFF),
  surface: Color(0xFFFAFAFC),
  low: Color(0xFFF4F5F8),
  container: Color(0xFFEEEFF3),
  high: Color(0xFFE7E9EE),
  highest: Color(0xFFE0E3E9),
  text: Color(0xFF151821),
  secondary: Color(0xFF5A6071),
  outline: Color(0xFF8E95A6),
  hairline: Color(0xFFDDE0E7),
);

/// Default accent of the "Player" theme, refined: a clean raspberry red, brighter on dark backgrounds.
const playerRedDark = Color(0xFFF0435E);
const playerRedLight = Color(0xFFD81E45);

class PlayerDesign {
  /// Corners: Windows 11 uses smaller roundings than Android and GNOME.
  static double get radius => Platform.isWindows ? 8 : 12;
  static double get smallRadius => Platform.isWindows ? 4 : 8;

  static _Neutrals _n(Brightness b) => b == Brightness.dark ? _dark : _light;

  /// Background of the window, behind the sidebar and the content panel.
  static Color window(Brightness b) => _n(b).window;

  /// Window background over a Mica or acrylic material (Windows): the neutral tone, partly see-through,
  /// so the material's tint shows while the colors stay Player's. Opaque without the effect.
  static Color windowFill(Brightness b, {required bool translucent}) =>
      translucent ? _n(b).window.withValues(alpha: b == Brightness.dark ? 0.55 : 0.5) : _n(b).window;

  /// Content panel over the window's material: nearly opaque, for reading comfort.
  static Color panelFill(Brightness b, {required bool translucent}) =>
      translucent ? _n(b).surface.withValues(alpha: 0.88) : _n(b).surface;

  /// Thin separator and card edge.
  static Color hairline(Brightness b) => _n(b).hairline;

  /// The accent adjusted so that it stays readable: lightened on dark backgrounds,
  /// darkened on light ones (a yellow accent would otherwise vanish on white).
  static Color readableAccent(Color accent, Brightness b) {
    final background = _n(b).surface;
    var c = accent;
    for (var i = 0; i < 12 && _contrast(c, background) < 3.2; i++) {
      c = Color.lerp(c, b == Brightness.dark ? Colors.white : Colors.black, 0.12)!;
    }
    return c;
  }

  static double _contrast(Color a, Color b) {
    final la = a.computeLuminance(), lb = b.computeLuminance();
    return (la > lb ? la + 0.05 : lb + 0.05) / (la > lb ? lb + 0.05 : la + 0.05);
  }

  /// Text color on top of a color: white or near black, whichever reads better.
  static Color on(Color c) => _contrast(Colors.white, c) >= _contrast(const Color(0xFF151821), c) ? Colors.white : const Color(0xFF151821);

  /// The app's colors: fixed neutrals, the accent only on active elements.
  static ColorScheme scheme(Brightness b, Color accent) {
    final n = _n(b);
    final dark = b == Brightness.dark;
    final a = readableAccent(accent, b);
    final base = ColorScheme.fromSeed(seedColor: accent, brightness: b, dynamicSchemeVariant: DynamicSchemeVariant.fidelity);
    final container = Color.alphaBlend(a.withValues(alpha: dark ? 0.22 : 0.13), n.surface);
    final softContainer = Color.alphaBlend(a.withValues(alpha: dark ? 0.14 : 0.09), n.surface);
    return base.copyWith(
      primary: a,
      onPrimary: on(a),
      primaryContainer: container,
      onPrimaryContainer: Color.lerp(a, dark ? Colors.white : Colors.black, dark ? 0.55 : 0.4),
      secondary: n.secondary,
      onSecondary: n.surface,
      secondaryContainer: softContainer,
      onSecondaryContainer: n.text,
      tertiaryContainer: n.high,
      onTertiaryContainer: n.text,
      surface: n.surface,
      onSurface: n.text,
      onSurfaceVariant: n.secondary,
      surfaceDim: n.window,
      surfaceBright: n.highest,
      surfaceContainerLowest: n.lowest,
      surfaceContainerLow: n.low,
      surfaceContainer: n.container,
      surfaceContainerHigh: n.high,
      surfaceContainerHighest: n.highest,
      outline: n.outline,
      outlineVariant: n.hairline,
      inverseSurface: dark ? const Color(0xFFE9EBF2) : const Color(0xFF1B1F2A),
      onInverseSurface: dark ? const Color(0xFF151821) : const Color(0xFFE9EBF2),
      inversePrimary: readableAccent(accent, dark ? Brightness.light : Brightness.dark),
      surfaceTint: Colors.transparent,
      shadow: Colors.black,
      scrim: Colors.black,
    );
  }
}

/// Mark of the item being played or selected, as in Windows 11 lists: a short accent bar on the
/// left edge (the light background comes from the list tile's selected color).
class SelectionMark extends StatelessWidget {
  const SelectionMark({super.key, required this.selected, required this.child});
  final bool selected;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!selected) return child;
    return Stack(children: [
      child,
      Positioned(
        left: 3,
        top: 0,
        bottom: 0,
        child: Center(
          child: Container(
            width: 3,
            height: 20,
            decoration: BoxDecoration(color: Theme.of(context).colorScheme.primary, borderRadius: BorderRadius.circular(2)),
          ),
        ),
      ),
    ]);
  }
}
