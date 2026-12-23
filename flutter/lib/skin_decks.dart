// The Retro 2000 and Hi-fi 80 themes. Unlike the other themes, which dress the artwork, these two
// are whole players, as on Mac and iPhone: displays, meters, seek bar, keys and playlist are all
// part of the front panel.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'audio_quality.dart';
import 'l10n/l10n.dart';
import 'lyrics.dart';
import 'models.dart';
import 'player.dart';
import 'stores.dart';
import 'themes.dart';
import 'ui.dart';

/// Materials and keys of a front panel. The colors of its displays are those of the theme (SkinPalette).
class DeckStyle {
  const DeckStyle({
    required this.texture,
    required this.edgeLight,
    required this.edgeDark,
    required this.ink,
    required this.buttonTop,
    required this.buttonBottom,
    required this.symbol,
  });

  final String texture;
  final Color edgeLight, edgeDark;

  /// Texts on the front panel.
  final Color ink;
  final Color buttonTop, buttonBottom, symbol;

  static const retro = DeckStyle(
      texture: 'assets/skins/graphite.webp',
      edgeLight: Color(0xFF7A7F90), edgeDark: Color(0xFF101116), ink: Color(0xFFD8DCE6),
      buttonTop: Color(0xFF60647A), buttonBottom: Color(0xFF2C2F3A), symbol: Color(0xFFE6E9F0));
  static const hifi = DeckStyle(
      texture: 'assets/skins/brushed-aluminium.webp',
      edgeLight: Colors.white, edgeDark: Color(0xFF6D7178), ink: Color(0xFF23262B),
      buttonTop: Color(0xFFF0F2F5), buttonBottom: Color(0xFF9A9EA6), symbol: Color(0xFF2A2D33));

  static DeckStyle of(PlayerSkin skin) => skin == PlayerSkin.hifi ? hifi : retro;
}

const _mono = TextStyle(fontFamily: 'monospace', fontFamilyFallback: ['Consolas', 'DejaVu Sans Mono', 'Courier New'],
    fontWeight: FontWeight.w600, fontFeatures: [FontFeature.tabularFigures()]);

// MARK: Full player

/// The front panel. It takes all the height it is given: the playlist (Retro 2000) or the artwork
/// (Hi-fi 80) grows with the window, below the controls or, when [wide], beside them.
class SkinDeck extends StatefulWidget {
  const SkinDeck({super.key, required this.skin, required this.media, required this.wide, required this.showLyrics, required this.seek, required this.accessories});
  final PlayerSkin skin;
  final Media media;
  final bool wide;

  /// The lyrics take the place of the playlist or of the artwork.
  final bool showLyrics;

  /// Progress bar in the panel's colors.
  final Widget seek;

  /// Favorite and ••• buttons, placed at the end of the keys.
  final List<Widget> accessories;

  @override
  State<SkinDeck> createState() => _SkinDeckState();
}

class _SkinDeckState extends State<SkinDeck> with SingleTickerProviderStateMixin {
  // Time shared by the meters and the spectrum, in seconds; it stops with the music.
  late final _time = AnimationController(vsync: this, upperBound: 3600, duration: const Duration(hours: 1));

  bool get _playing => player.isPlaying && !player.isLoading;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(SkinDeck old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    // No animation when the system asks to reduce motion.
    if (_playing && !MediaQuery.disableAnimationsOf(context)) {
      if (!_time.isAnimating) _time.repeat();
    } else {
      _time.stop();
    }
  }

  @override
  void dispose() {
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hifi = widget.skin == PlayerSkin.hifi;
    // Below this height, the panel scrolls instead of being cut.
    final least = widget.wide ? 342.0 : 470.0;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          child: SizedBox(
            height: math.max(least, box.maxHeight),
            child: _DeckPanel(style: DeckStyle.of(widget.skin), screws: hifi, child: hifi ? _hifi() : _retro()),
          ),
        ),
      ),
    );
  }

  SkinPalette get _palette => widget.skin.palette;
  DeckStyle get _style => DeckStyle.of(widget.skin);

  Widget _lcd({required Widget child, EdgeInsets padding = EdgeInsets.zero}) => LcdBox(palette: _palette, style: _style, padding: padding, child: child);

  Widget get _lyrics => Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: LyricsView(fontSize: 20, color: _palette.lcd));

  Widget get _art => Art(url: player.coverUrl, label: widget.media.title, size: 400, radius: 0);

  // MARK: Retro 2000

  Widget _retro() {
    final p = _palette;
    final screens = Row(children: [
      // At most half the width, so that the clock and the spectrum always have room.
      Flexible(child: AspectRatio(aspectRatio: 1, child: _lcd(padding: const EdgeInsets.all(4), child: FittedBox(child: _art)))),
      const SizedBox(width: 8),
      Expanded(
        child: _lcd(
          padding: const EdgeInsets.all(8),
          child: ExcludeSemantics(
            child: Column(children: [
              Row(children: [
                Icon(player.isPlaying ? Icons.play_arrow_rounded : Icons.pause_rounded, size: 18, color: p.lcd),
                const SizedBox(width: 6),
                Expanded(
                  child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight, child: _LcdClock(palette: p, size: 32)),
                ),
              ]),
              const SizedBox(height: 6),
              Expanded(
                child: RepaintBoundary(
                  child: CustomPaint(size: Size.infinite, painter: SpectrumPainter(time: _time, active: _playing)),
                ),
              ),
            ]),
          ),
        ),
      ),
    ]);
    final controls = [
      // Beside the playlist, the artwork and the spectrum fill the height left.
      widget.wide ? Expanded(child: screens) : SizedBox(height: 112, child: screens),
      const SizedBox(height: 10),
      _lcd(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        child: _Marquee(text: [_position + _primary, _secondary].where((s) => s.isNotEmpty).join(' — '), size: 16, color: p.lcd),
      ),
      const SizedBox(height: 10),
      ListenableBuilder(
        listenable: audioQuality,
        builder: (context, _) => Row(children: [
          _LcdField(palette: p, style: _style, value: _kbps, unit: 'kbps'),
          const SizedBox(width: 8),
          _LcdField(palette: p, style: _style, value: _khz, unit: 'kHz'),
          const Spacer(),
          Text(audioQuality.current?.codec ?? '', style: _mono.copyWith(fontSize: 12, fontWeight: FontWeight.w800, color: p.lcd)),
        ]),
      ),
      const SizedBox(height: 10),
      if (!player.isLive) ...[widget.seek, const SizedBox(height: 8)],
      _DeckKeys(palette: p, style: _style, round: false, accessories: widget.accessories),
    ];
    final list = _lcd(child: widget.showLyrics ? _lyrics : _DeckPlaylist(palette: p));
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(children: [
        _TitleStrip(style: _style),
        const SizedBox(height: 10),
        Expanded(
          child: widget.wide
              ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Expanded(child: Column(children: controls)),
                  const SizedBox(width: 12),
                  Expanded(child: list),
                ])
              : Column(children: [...controls, const SizedBox(height: 10), Expanded(child: list)]),
        ),
      ]),
    );
  }

  // MARK: Hi-fi 80

  Widget _hifi() {
    final p = _palette;
    final meters = Row(children: [
      for (final channel in const [0, 1]) ...[
        if (channel == 1) const SizedBox(width: 12),
        Expanded(child: VuMeter(time: _time, active: _playing, channel: channel)),
      ],
    ]);
    final display = DecoratedBox(
      decoration: BoxDecoration(boxShadow: [BoxShadow(color: p.lcd.withValues(alpha: 0.25), blurRadius: 12)]),
      child: _lcd(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _Marquee(text: _primary, size: 18, color: p.lcd),
          const SizedBox(height: 2),
          Row(children: [
            Expanded(child: Text(_secondary, maxLines: 1, overflow: TextOverflow.ellipsis, style: _mono.copyWith(fontSize: 13, color: p.lcd.withValues(alpha: 0.85)))),
            const SizedBox(width: 8),
            player.isLive ? _LiveLight(color: p.accent) : ExcludeSemantics(child: _LcdClock(palette: p, size: 18)),
          ]),
          const SizedBox(height: 2),
          ListenableBuilder(
            listenable: audioQuality,
            builder: (context, _) => Text(audioQuality.current?.label ?? '',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: _mono.copyWith(fontSize: 11, color: p.lcd.withValues(alpha: 0.75))),
          ),
        ]),
      ),
    );
    final controls = [
      const SizedBox(height: 12),
      display,
      const SizedBox(height: 10),
      if (!player.isLive) ...[widget.seek, const SizedBox(height: 8)],
      _DeckKeys(palette: p, style: _style, round: true, accessories: widget.accessories),
      const SizedBox(height: 12),
      _Brand(ink: _style.ink, on: player.isPlaying),
    ];
    // The artwork in its square window, or the lyrics.
    final window = widget.showLyrics
        ? _lcd(child: _lyrics)
        : Center(child: AspectRatio(aspectRatio: 1, child: _lcd(padding: const EdgeInsets.all(5), child: FittedBox(child: _art))));
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
      child: widget.wide
          ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Flexible(child: ConstrainedBox(constraints: const BoxConstraints(maxHeight: 170), child: meters)),
                  ...controls,
                ]),
              ),
              const SizedBox(width: 18),
              Expanded(child: window),
            ])
          : Column(children: [Expanded(child: window), const SizedBox(height: 12), SizedBox(height: 92, child: meters), ...controls]),
    );
  }

  // MARK: What the displays say

  String get _primary => player.track?.title ?? widget.media.title;

  String get _secondary {
    final t = player.track;
    if (t != null) return player.isLive ? '${widget.media.title} · ${t.artist}' : t.artist;
    return player.program ?? widget.media.subtitle;
  }

  /// "3. " in a list of several titles.
  String get _position => !player.isLive && player.queue.length > 1 ? '${player.queueIndex + 1}. ' : '';

  /// Bitrate in kbit/s, computed for lossless files.
  String get _kbps {
    final q = audioQuality.current;
    if (q == null) return '---';
    if (q.kbps > 0) return '${q.kbps}';
    if (q.sampleRate > 0 && q.bits > 0) return '${q.sampleRate * q.bits * 2 ~/ 1000}';
    return '---';
  }

  String get _khz {
    final rate = audioQuality.current?.sampleRate ?? 0;
    return rate > 0 ? '${(rate / 1000).round()}' : '--';
  }
}

// MARK: Panel

/// Raised front panel: photo texture lit from above, with a beveled edge.
class _DeckPanel extends StatelessWidget {
  const _DeckPanel({required this.style, required this.screws, required this.child});
  final DeckStyle style;
  final bool screws;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          image: DecorationImage(image: AssetImage(style.texture), fit: BoxFit.fill),
          boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 18, offset: Offset(0, 6))],
        ),
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Color.lerp(style.edgeDark, style.edgeLight, 0.6)!, width: 1.5),
        ),
        child: DecoratedBox(
          decoration: const BoxDecoration(
            borderRadius: BorderRadius.all(Radius.circular(12)),
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x2EFFFFFF), Colors.transparent, Color(0x2E000000)]),
          ),
          child: CustomPaint(painter: screws ? _ScrewsPainter() : null, child: Material(type: MaterialType.transparency, child: child)),
        ),
      );
}

/// Four screws in the corners of a metal panel.
class _ScrewsPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const inset = 11.0, r = 5.0;
    for (var i = 0; i < 4; i++) {
      final c = Offset(i.isEven ? inset : size.width - inset, i < 2 ? inset : size.height - inset);
      final rect = Rect.fromCircle(center: c, radius: r);
      canvas.drawCircle(c, r, Paint()..shader = const RadialGradient(center: Alignment.topLeft, radius: 1, colors: [Color(0xFFEBEBEB), Color(0xFF737373)]).createShader(rect));
      canvas.drawCircle(c, r, Paint()..style = PaintingStyle.stroke..strokeWidth = 0.6..color = Colors.black38);
      final a = (i * 35 + 20) * math.pi / 180;
      final d = Offset(math.cos(a), math.sin(a)) * 3.5;
      canvas.drawLine(c - d, c + d, Paint()..strokeWidth = 1.2..color = const Color(0xFF4D4D4D));
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

/// Striped title bar, in the style of old windows.
class _TitleStrip extends StatelessWidget {
  const _TitleStrip({required this.style});
  final DeckStyle style;

  @override
  Widget build(BuildContext context) {
    final stripes = Expanded(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 0; i < 3; i++) Container(height: 1, margin: const EdgeInsets.symmetric(vertical: 1), color: style.edgeLight.withValues(alpha: 0.6)),
      ]),
    );
    return ExcludeSemantics(
      child: Row(children: [
        stripes,
        const SizedBox(width: 8),
        Text('PLAYER', textScaler: TextScaler.noScaling, style: _mono.copyWith(fontSize: 11, height: 1.1, fontWeight: FontWeight.w800, letterSpacing: 3, color: style.ink)),
        const SizedBox(width: 5),
        stripes,
      ]),
    );
  }
}

class _Brand extends StatelessWidget {
  const _Brand({required this.ink, required this.on});
  final Color ink;
  final bool on;

  @override
  Widget build(BuildContext context) {
    final color = ink.withValues(alpha: 0.75);
    final small = TextStyle(fontSize: 8, fontWeight: FontWeight.w700, letterSpacing: 1.2, color: color);
    return ExcludeSemantics(
      child: MediaQuery.withNoTextScaling(
        child: Row(children: [
          Text('PLAYER', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 4, color: color, fontFamily: 'serif')),
          const SizedBox(width: 6),
          Expanded(child: Text('STEREO HIGH FIDELITY', maxLines: 1, overflow: TextOverflow.clip, softWrap: false, style: small)),
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.red.withValues(alpha: on ? 1 : 0.25), boxShadow: on ? const [BoxShadow(color: Colors.red, blurRadius: 6)] : null),
          ),
          const SizedBox(width: 6),
          Text('POWER', style: small),
        ]),
      ),
    );
  }
}

// MARK: Displays

/// Liquid crystal (or fluorescent) display, sunk into the panel.
class LcdBox extends StatelessWidget {
  const LcdBox({super.key, required this.palette, required this.style, required this.child, this.padding = EdgeInsets.zero});
  final SkinPalette palette;
  final DeckStyle style;
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Container(
        padding: padding,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: palette.display, borderRadius: BorderRadius.circular(4)),
        foregroundDecoration: BoxDecoration(borderRadius: BorderRadius.circular(4), border: Border.all(color: Color.lerp(style.edgeDark, style.edgeLight, 0.35)!)),
        child: child,
      );
}

/// Text that scrolls when it is too long, like on the displays of the past.
/// When the system asks to reduce motion it stays still, cut at the end.
class _Marquee extends StatefulWidget {
  const _Marquee({required this.text, required this.size, required this.color});
  final String text;
  final double size;
  final Color color;

  @override
  State<_Marquee> createState() => _MarqueeState();
}

class _MarqueeState extends State<_Marquee> with SingleTickerProviderStateMixin {
  static const _gap = 40.0, _speed = 32.0;
  late final _scroll = AnimationController(vsync: this);

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = _mono.copyWith(fontSize: widget.size, height: 1.35, color: widget.color);
    final text = Text(widget.text, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, style: style);
    return LayoutBuilder(builder: (context, box) {
      final painter = TextPainter(
        text: TextSpan(text: widget.text, style: DefaultTextStyle.of(context).style.merge(style)),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      final width = painter.width, height = painter.height;
      painter.dispose();
      if (width <= box.maxWidth || MediaQuery.disableAnimationsOf(context)) {
        _scroll.stop();
        return Align(alignment: Alignment.centerLeft, heightFactor: 1, child: text);
      }
      final turn = Duration(milliseconds: ((width + _gap) / _speed * 1000).round());
      if (_scroll.duration != turn || !_scroll.isAnimating) {
        _scroll.duration = turn;
        _scroll.repeat();
      }
      return Semantics(
        label: widget.text,
        child: ExcludeSemantics(
          child: RepaintBoundary(
            child: ClipRect(
              child: AnimatedBuilder(
                animation: _scroll,
                builder: (context, child) => Transform.translate(offset: Offset(-_scroll.value * (width + _gap), 0), child: child),
                child: SizedBox(
                  height: height,
                  child: OverflowBox(
                    alignment: Alignment.centerLeft,
                    maxWidth: double.infinity,
                    child: Row(mainAxisSize: MainAxisSize.min, children: [text, const SizedBox(width: _gap), text]),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    });
  }
}

/// Playback time in large digits, with the unlit segments in the background.
/// A live radio has no time to show: the display says so instead.
class _LcdClock extends StatelessWidget {
  const _LcdClock({required this.palette, required this.size});
  final SkinPalette palette;
  final double size;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: player.position,
        builder: (context, position, _) {
          final time = formatDuration(position);
          final value = player.isLive ? tr.liveBadge : (time.length == 4 ? '0$time' : time);
          final style = _mono.copyWith(fontSize: size, height: 1.15, fontWeight: FontWeight.w700);
          return Stack(alignment: Alignment.centerRight, children: [
            if (!player.isLive) Text(value.replaceAll(RegExp(r'\d'), '8'), style: style.copyWith(color: palette.lcd.withValues(alpha: 0.09))),
            Text(value,
                style: style.copyWith(
                  // When paused, the digits fade.
                  color: palette.lcd.withValues(alpha: player.isPlaying ? 1 : 0.45),
                  shadows: player.isPlaying ? [Shadow(color: palette.lcd.withValues(alpha: 0.6), blurRadius: 6)] : null,
                )),
          ]);
        },
      );
}

/// A small display with its unit engraved next to it.
class _LcdField extends StatelessWidget {
  const _LcdField({required this.palette, required this.style, required this.value, required this.unit});
  final SkinPalette palette;
  final DeckStyle style;
  final String value, unit;

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            width: 46,
            height: 24,
            child: LcdBox(
              palette: palette,
              style: style,
              padding: const EdgeInsets.symmetric(horizontal: 5),
              child: Align(
                alignment: Alignment.centerRight,
                child: FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: _mono.copyWith(fontSize: 13, color: palette.lcd))),
              ),
            ),
          ),
          const SizedBox(width: 4),
          Text(unit, style: _mono.copyWith(fontSize: 11, fontWeight: FontWeight.w700, color: style.ink)),
        ]),
      );
}

class _LiveLight extends StatelessWidget {
  const _LiveLight({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
        child: Text(tr.liveBadge, style: _mono.copyWith(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.black)),
      );
}

/// Bar spectrum, green to red, with peaks that fall back down (the app has no real spectrum to read).
class SpectrumPainter extends CustomPainter {
  SpectrumPainter({required this.time, required this.active, this.bars = 19, this.segment = 4}) : super(repaint: time);
  final Animation<double> time;
  final bool active;
  final int bars;
  final double segment;

  static const _colors = [Color(0xFF1FBF3F), Color(0xFF8FE33A), Color(0xFFE8D43A), Color(0xFFF08A2A), Color(0xFFE8382A)];

  @override
  void paint(Canvas canvas, Size size) {
    final t = time.value;
    final w = size.width / bars;
    final paint = Paint();
    for (var i = 0; i < bars; i++) {
      final wave = math.sin(t * 2.7 + i * 0.61) * 0.5 + math.sin(t * 4.3 + i * 1.37) * 0.35 + math.sin(t * 1.3 + i * 0.23) * 0.3;
      final level = active ? math.min(1.0, 0.1 + wave.abs() * 0.95) : 0.04;
      final h = math.max(segment, level * size.height);
      for (var y = size.height - segment; y >= size.height - h; y -= segment) {
        final f = 1 - y / size.height;
        paint.color = _colors[math.min(_colors.length - 1, (f * _colors.length).floor())];
        canvas.drawRect(Rect.fromLTWH(i * w + 0.5, y, w - 1, segment - 1), paint);
      }
      if (!active) continue;
      final peak = math.max(h, math.sin(t * 0.9 + i * 0.4).abs() * size.height * 0.9);
      paint.color = const Color(0xFFBFBFBF);
      canvas.drawRect(Rect.fromLTWH(i * w + 0.5, size.height - peak, w - 1, 1.5), paint);
    }
  }

  @override
  bool shouldRepaint(SpectrumPainter old) => old.active != active || old.time != time;
}

/// A needle meter behind its glass, warmly lit while playing.
class VuMeter extends StatelessWidget {
  const VuMeter({super.key, required this.time, required this.active, this.channel = 0});
  final Animation<double> time;
  final bool active;
  final int channel;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(5),
            boxShadow: [BoxShadow(color: const Color(0xFFFFB347).withValues(alpha: active ? 0.55 : 0), blurRadius: 12)],
          ),
          foregroundDecoration: BoxDecoration(borderRadius: BorderRadius.circular(5), border: Border.all(color: Colors.black54, width: 1.5)),
          child: RepaintBoundary(child: CustomPaint(size: Size.infinite, painter: VuPainter(time: time, active: active, channel: channel))),
        ),
      );
}

/// A backlit VU meter dial with its needle.
class VuPainter extends CustomPainter {
  VuPainter({required this.time, required this.active, this.channel = 0}) : super(repaint: time);
  final Animation<double> time;
  final bool active;
  final int channel;

  /// A lively level between 0 and 1, different for each channel (the app has no real level to read).
  static double level(double t, int channel) =>
      (0.55 + 0.18 * math.sin(t * 6.1 + channel * 1.7) + 0.12 * math.sin(t * 13.7 + channel) + 0.08 * math.sin(t * 2.3 + channel * 2.3)).clamp(0.0, 1.0);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rr = RRect.fromRectAndRadius(rect, Radius.circular(size.height * 0.06));
    canvas.drawRRect(rr, Paint()..shader = const RadialGradient(center: Alignment(0, 0.4), radius: 1.1, colors: [Color(0xFFFFF4D6), Color(0xFFF0DDB0), Color(0xFFC9AE78)]).createShader(rect));
    final pivot = Offset(size.width / 2, size.height * 1.08);
    // The scale never touches the sides of a narrow dial.
    final radius = math.min(size.height * 0.86, size.width * 0.58);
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
    final a = from + (to - from) * (active ? level(time.value, channel) : 0);
    canvas.drawLine(pivot, pivot + Offset(math.cos(a), math.sin(a)) * radius * 1.12,
        Paint()..strokeWidth = size.height * 0.03..color = const Color(0xFF151210)..strokeCap = StrokeCap.round);
    // Glass over the dial.
    canvas.drawRRect(rr, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x40FFFFFF), Colors.transparent]).createShader(rect));
    canvas.drawRRect(rr, Paint()..style = PaintingStyle.stroke..strokeWidth = size.height * 0.04..color = Colors.black26);
  }

  @override
  bool shouldRepaint(VuPainter old) => old.active != active || old.channel != channel || old.time != time;
}

// MARK: Keys

/// Previous, play and next as real keys: beveled for Retro 2000, round and metallic for Hi-fi 80.
class _DeckKeys extends StatelessWidget {
  const _DeckKeys({required this.palette, required this.style, required this.round, required this.accessories});
  final SkinPalette palette;
  final DeckStyle style;
  final bool round;
  final List<Widget> accessories;

  @override
  Widget build(BuildContext context) {
    final episode = player.current?.kind == MediaKind.episode;
    final keys = [
      _DeckKey(
        style: style, round: round, size: 48, tooltip: episode ? tr.back15 : tr.previous,
        onPressed: () => episode ? player.skip(-15) : player.previous(),
        child: Icon(episode ? Icons.replay : Icons.skip_previous_rounded, size: 26, color: style.symbol),
      ),
      _DeckKey(
        style: style, round: round, size: round ? 60 : 48, tooltip: player.isPlaying ? tr.pause : tr.listen,
        onPressed: player.toggle,
        child: player.isLoading
            ? SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 3, color: style.symbol))
            : Icon(player.isPlaying ? (player.isLive ? Icons.stop_rounded : Icons.pause_rounded) : Icons.play_arrow_rounded, size: round ? 36 : 30, color: palette.accent),
      ),
      _DeckKey(
        style: style, round: round, size: 48, tooltip: episode ? tr.forward30 : tr.next,
        onPressed: () => episode ? player.skip(30) : player.next(),
        child: Icon(episode ? Icons.forward_30 : Icons.skip_next_rounded, size: 26, color: style.symbol),
      ),
    ];
    // On a narrow phone the round keys shrink, so that ••• always stays in the row.
    return LayoutBuilder(builder: (context, box) {
      final gap = round ? 14.0 : 4.0;
      final room = box.maxWidth - accessories.length * 48 - 2 * gap;
      final scale = round ? math.min(1.0, room / (48 + 60 + 48)) : 1.0;
      return Row(children: [
        for (final (i, k) in keys.indexed) ...[
          if (i > 0) SizedBox(width: gap),
          round ? SizedBox.square(dimension: (i == 1 ? 60 : 48) * scale, child: FittedBox(child: k)) : Expanded(child: k),
        ],
        if (round) const Spacer(),
        ...accessories,
      ]);
    });
  }
}

class _DeckKey extends StatefulWidget {
  const _DeckKey({required this.style, required this.round, required this.size, required this.tooltip, required this.onPressed, required this.child});
  final DeckStyle style;
  final bool round;
  final double size;
  final String tooltip;
  final VoidCallback onPressed;
  final Widget child;

  @override
  State<_DeckKey> createState() => _DeckKeyState();
}

class _DeckKeyState extends State<_DeckKey> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.style;
    final radius = BorderRadius.circular(widget.round ? widget.size / 2 : 3);
    final colors = [s.buttonTop, s.buttonBottom];
    return Tooltip(
      message: widget.tooltip,
      child: Container(
        width: widget.round ? widget.size : null,
        height: widget.size,
        decoration: BoxDecoration(
          borderRadius: radius,
          // Pressed, the key takes the light the other way round.
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: _pressed ? colors.reversed.toList() : colors),
          border: Border.all(color: _pressed ? s.edgeDark : s.edgeLight, width: 1.2),
          boxShadow: [if (widget.round) BoxShadow(color: Colors.black.withValues(alpha: _pressed ? 0.15 : 0.4), blurRadius: _pressed ? 2 : 6, offset: Offset(0, _pressed ? 1 : 3))],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: radius,
            onTap: widget.onPressed,
            onHighlightChanged: (v) => setState(() => _pressed = v),
            child: Center(child: widget.child),
          ),
        ),
      ),
    );
  }
}

// MARK: Playlist

/// The green list of Retro 2000: the current album or queue, or your stations when listening to the radio.
/// A tap plays the line.
class _DeckPlaylist extends StatefulWidget {
  const _DeckPlaylist({required this.palette});
  final SkinPalette palette;

  @override
  State<_DeckPlaylist> createState() => _DeckPlaylistState();
}

class _DeckPlaylistState extends State<_DeckPlaylist> {
  static const _line = 38.0;
  final _scroll = ScrollController();
  int? _shown;

  int get _current => player.isLive ? stations.displayList.indexWhere((s) => s.url == player.current?.station?.url) : player.queueIndex;

  @override
  void initState() {
    super.initState();
    _reveal();
  }

  @override
  void didUpdateWidget(_DeckPlaylist old) {
    super.didUpdateWidget(old);
    _reveal();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Brings the line being played to the middle of the list, when it changes.
  void _reveal() {
    final current = _current;
    if (current == _shown) return;
    final first = _shown == null;
    _shown = current;
    if (current < 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final p = _scroll.position;
      final to = (current * _line - (p.viewportDimension - _line) / 2).clamp(0.0, p.maxScrollExtent);
      if (first || MediaQuery.disableAnimationsOf(context)) {
        _scroll.jumpTo(to);
      } else {
        _scroll.animateTo(to, duration: const Duration(milliseconds: 300), curve: Curves.easeInOut);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final live = player.isLive;
    final radios = live ? stations.displayList : const <Station>[];
    final current = _current;
    return Material(
      type: MaterialType.transparency,
      child: ListView.builder(
        controller: _scroll,
        padding: const EdgeInsets.all(4),
        itemExtent: _line,
        itemCount: live ? radios.length : player.queue.length,
        itemBuilder: (context, i) {
          final playing = i == current;
          final title = live ? radios[i].cleanTitle : player.queue[i].title;
          final duration = live ? null : player.queue[i].duration;
          final style = _mono.copyWith(fontSize: 14, fontWeight: playing ? FontWeight.w700 : FontWeight.w400, color: playing ? Colors.white : widget.palette.lcd);
          return Semantics(
            selected: playing,
            child: InkWell(
              // Tapping the line being played must not start it over.
              onTap: playing ? null : () => live ? player.playStation(radios[i]) : player.jump(i),
              child: Container(
                color: playing ? widget.palette.lcd.withValues(alpha: 0.22) : null,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(children: [
                  Expanded(child: Text('${i + 1}. $title', maxLines: 1, overflow: TextOverflow.ellipsis, style: style)),
                  if (duration != null) ...[const SizedBox(width: 6), Text(formatDuration(duration), style: style)],
                ]),
              ),
            ),
          );
        },
      ),
    );
  }
}

// MARK: Gallery

/// The theme's display or meter on its panel, for the theme gallery.
class DeckEmblem extends StatelessWidget {
  const DeckEmblem({super.key, required this.skin});
  final PlayerSkin skin;

  @override
  Widget build(BuildContext context) {
    final style = DeckStyle.of(skin);
    const still = AlwaysStoppedAnimation(0.0);
    return Container(
      decoration: BoxDecoration(image: DecorationImage(image: AssetImage(style.texture), fit: BoxFit.cover)),
      alignment: Alignment.center,
      child: SizedBox(
        width: 124,
        height: 76,
        child: skin == PlayerSkin.hifi
            ? const VuMeter(time: still, active: true)
            : LcdBox(
                palette: skin.palette,
                style: style,
                padding: const EdgeInsets.all(8),
                child: Column(children: [
                  Align(alignment: Alignment.centerRight, child: Text('01:42', style: _mono.copyWith(fontSize: 18, height: 1.1, color: skin.palette.lcd))),
                  const SizedBox(height: 4),
                  Expanded(child: CustomPaint(size: Size.infinite, painter: SpectrumPainter(time: still, active: true, bars: 14, segment: 3))),
                ]),
              ),
      ),
    );
  }
}
