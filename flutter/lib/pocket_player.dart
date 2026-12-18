// "Pocket" theme: a silver pocket music player. The case is a picture; the color screen and the
// scroll wheel are drawn here, and the wheel really works: turn it for the volume (Windows, Linux) or
// to move in the track (Android, whose volume belongs to the phone's buttons), press its edges for
// menu, previous, next and play/pause, and its center for play/pause.

import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'l10n/l10n.dart';
import 'models.dart';
import 'player.dart';
import 'ui.dart';

/// Geometry of assets/skins/pocket.webp, as fractions of its width and height.
class PocketGeometry {
  static const aspect = 800 / 1362;
  static const screen = Rect.fromLTRB(0.082, 0.050, 0.918, 0.431);
  static const wheelCenter = Offset(0.5, 0.712);
  static const wheelRadius = 0.307; // of the width
  static const buttonRadius = 0.112; // of the width

  /// Which part of the wheel a point (relative to the wheel center, in wheel radii) falls on.
  static PocketZone zoneAt(Offset p) {
    final d = p.distance;
    if (d <= buttonRadius / wheelRadius) return PocketZone.center;
    if (d > 1) return PocketZone.none;
    final a = math.atan2(p.dy, p.dx); // 0 = right, pi/2 = bottom
    if (a.abs() <= math.pi / 4) return PocketZone.right;
    if (a.abs() >= math.pi * 3 / 4) return PocketZone.left;
    return a > 0 ? PocketZone.bottom : PocketZone.top;
  }

  /// Volume change for a turn of the wheel by [radians] (clockwise is positive): a full turn = 100 %.
  static double volumeDelta(double radians) => radians / (2 * math.pi);

  /// Whether the wheel sets the player's volume. Elsewhere (Android), the phone's buttons own the
  /// volume, so the wheel moves in the track instead, 5 seconds a notch.
  static bool get wheelIsVolume => Platform.isWindows || Platform.isLinux || Platform.isMacOS;
}

enum PocketZone { none, center, top, right, bottom, left }

class PocketPlayer extends StatefulWidget {
  const PocketPlayer({super.key, required this.height, required this.media, this.onMenu});
  final double height;
  final Media media;

  /// The MENU button: closes the full player.
  final VoidCallback? onMenu;

  @override
  State<PocketPlayer> createState() => _PocketPlayerState();
}

class _PocketPlayerState extends State<PocketPlayer> {
  PocketZone _pressed = PocketZone.none;
  double? _lastAngle;
  double _turned = 0;
  bool _showVolume = false;
  Timer? _hideVolume;

  @override
  void dispose() {
    _hideVolume?.cancel();
    super.dispose();
  }

  bool get _episode => widget.media.kind == MediaKind.episode;

  void _press(PocketZone z) {
    HapticFeedback.selectionClick();
    switch (z) {
      case PocketZone.center:
      case PocketZone.bottom:
        player.toggle();
      case PocketZone.top:
        widget.onMenu?.call();
      case PocketZone.left:
        _episode ? player.skip(-15) : player.previous();
      case PocketZone.right:
        _episode ? player.skip(30) : player.next();
      case PocketZone.none:
        break;
    }
  }

  Offset _relative(Offset local, double w, double h) =>
      Offset(local.dx - PocketGeometry.wheelCenter.dx * w, local.dy - PocketGeometry.wheelCenter.dy * h) / (PocketGeometry.wheelRadius * w);

  void _turn(Offset rel) {
    final a = math.atan2(rel.dy, rel.dx);
    final last = _lastAngle;
    _lastAngle = a;
    if (last == null) return;
    var d = a - last;
    if (d > math.pi) d -= 2 * math.pi;
    if (d < -math.pi) d += 2 * math.pi;
    _turned += d;
    // One click every 15 degrees, like a notched wheel.
    const notch = math.pi / 12;
    while (_turned.abs() >= notch) {
      final step = _turned.sign * notch;
      _turned -= step;
      if (PocketGeometry.wheelIsVolume) {
        player.setVolume((player.volume + PocketGeometry.volumeDelta(step)).clamp(0.0, 1.0));
      } else if (widget.media.kind != MediaKind.radio) {
        player.skip(step > 0 ? 5 : -5);
      }
      HapticFeedback.selectionClick();
    }
    if (!PocketGeometry.wheelIsVolume) return;
    _hideVolume?.cancel();
    if (!_showVolume) setState(() => _showVolume = true);
    _hideVolume = Timer(const Duration(milliseconds: 1500), () {
      if (mounted) setState(() => _showVolume = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final h = widget.height;
    final w = h * PocketGeometry.aspect;
    final s = PocketGeometry.screen;
    final wheelR = PocketGeometry.wheelRadius * w;
    final c = Offset(PocketGeometry.wheelCenter.dx * w, PocketGeometry.wheelCenter.dy * h);
    final label = Color.lerp(const Color(0xFF8C9199), Colors.black, 0.1)!;
    Widget zoneButton(PocketZone z, String tooltip, Widget child, Alignment at) => Align(
          alignment: at,
          child: Semantics(
            button: true,
            label: tooltip,
            onTap: () => _press(z),
            child: Tooltip(message: tooltip, child: ExcludeSemantics(child: child)),
          ),
        );
    return SizedBox(
      width: w,
      height: h,
      child: Stack(children: [
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(w * 0.07),
              boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 26, offset: Offset(0, 14))],
            ),
            child: Image.asset('assets/skins/pocket.webp', fit: BoxFit.fill, filterQuality: FilterQuality.medium),
          ),
        ),
        Positioned(
          left: s.left * w,
          top: s.top * h,
          width: s.width * w,
          height: s.height * h,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(w * 0.012),
            child: _Screen(media: widget.media, showVolume: _showVolume),
          ),
        ),
        // The wheel: labels, pressed highlight and the gestures.
        Positioned(
          left: c.dx - wheelR,
          top: c.dy - wheelR,
          width: wheelR * 2,
          height: wheelR * 2,
          child: Listener(
            onPointerDown: (e) {
              final z = PocketGeometry.zoneAt(_relative(e.localPosition + Offset(c.dx - wheelR, c.dy - wheelR), w, h));
              setState(() => _pressed = z);
            },
            onPointerUp: (_) => setState(() => _pressed = PocketZone.none),
            onPointerCancel: (_) => setState(() => _pressed = PocketZone.none),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) {
                final z = PocketGeometry.zoneAt(_relative(d.localPosition + Offset(c.dx - wheelR, c.dy - wheelR), w, h));
                _press(z);
              },
              onPanStart: (d) {
                _lastAngle = null;
                _turned = 0;
                _turn(_relative(d.localPosition + Offset(c.dx - wheelR, c.dy - wheelR), w, h));
              },
              onPanUpdate: (d) => _turn(_relative(d.localPosition + Offset(c.dx - wheelR, c.dy - wheelR), w, h)),
              onPanEnd: (_) => setState(() => _pressed = PocketZone.none),
              child: Stack(children: [
                Positioned.fill(child: CustomPaint(painter: _WheelPressPainter(_pressed))),
                Positioned.fill(
                  child: Padding(
                    padding: EdgeInsets.all(wheelR * 0.08),
                    child: Stack(children: [
                      zoneButton(PocketZone.top, tr.minimizeEsc,
                          Text(tr.pocketMenu, style: TextStyle(color: label, fontWeight: FontWeight.w700, fontSize: wheelR * 0.13, letterSpacing: 1)),
                          Alignment.topCenter),
                      zoneButton(PocketZone.left, _episode ? tr.back15 : tr.previous,
                          Icon(_episode ? Icons.replay : Icons.fast_rewind_rounded, color: label, size: wheelR * 0.2), Alignment.centerLeft),
                      zoneButton(PocketZone.right, _episode ? tr.forward30 : tr.next,
                          Icon(_episode ? Icons.forward_30 : Icons.fast_forward_rounded, color: label, size: wheelR * 0.2), Alignment.centerRight),
                      zoneButton(PocketZone.bottom, player.isPlaying ? tr.pause : tr.listen,
                          Row(mainAxisSize: MainAxisSize.min, children: [
                            Icon(Icons.play_arrow_rounded, color: label, size: wheelR * 0.16),
                            Icon(Icons.pause_rounded, color: label, size: wheelR * 0.16),
                          ]),
                          Alignment.bottomCenter),
                    ]),
                  ),
                ),
                Center(
                  child: Semantics(
                    button: true,
                    label: player.isPlaying ? tr.pause : tr.listen,
                    onTap: () => _press(PocketZone.center),
                    child: SizedBox.square(dimension: PocketGeometry.buttonRadius * w * 2),
                  ),
                ),
                if (PocketGeometry.wheelIsVolume)
                  Positioned.fill(
                    child: Semantics(
                      slider: true,
                      label: tr.pocketWheel,
                      value: '${(player.volume * 100).round()} %',
                      increasedValue: '${((player.volume + 0.05).clamp(0.0, 1.0) * 100).round()} %',
                      decreasedValue: '${((player.volume - 0.05).clamp(0.0, 1.0) * 100).round()} %',
                      onIncrease: () => player.setVolume((player.volume + 0.05).clamp(0.0, 1.0)),
                      onDecrease: () => player.setVolume((player.volume - 0.05).clamp(0.0, 1.0)),
                      child: const SizedBox.expand(),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}

/// Darkens the part of the wheel under the finger, as a pressed plastic wheel.
class _WheelPressPainter extends CustomPainter {
  _WheelPressPainter(this.zone);
  final PocketZone zone;

  @override
  void paint(Canvas canvas, Size size) {
    if (zone == PocketZone.none) return;
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    final paint = Paint()..color = Colors.black.withValues(alpha: 0.10);
    final inner = r * PocketGeometry.buttonRadius / PocketGeometry.wheelRadius;
    if (zone == PocketZone.center) {
      canvas.drawCircle(c, inner, paint);
      return;
    }
    final start = switch (zone) {
      PocketZone.right => -math.pi / 4,
      PocketZone.bottom => math.pi / 4,
      PocketZone.left => math.pi * 3 / 4,
      _ => -math.pi * 3 / 4,
    };
    final path = Path()
      ..addArc(Rect.fromCircle(center: c, radius: r * 0.99), start, math.pi / 2)
      ..arcTo(Rect.fromCircle(center: c, radius: inner * 1.08), start + math.pi / 2, -math.pi / 2, false)
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_WheelPressPainter old) => old.zone != zone;
}

/// The color screen: a title bar, the artwork with its reflection, the titles and the progress.
class _Screen extends StatelessWidget {
  const _Screen({required this.media, required this.showVolume});
  final Media media;
  final bool showVolume;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth;
      final h = box.maxHeight;
      final f = w / 100; // 1 % of the screen width
      final t = player.track;
      const ink = Color(0xFF111418);
      final bar = Container(
        height: h * 0.11,
        padding: EdgeInsets.symmetric(horizontal: f * 2.5),
        decoration: const BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFF7F8FA), Color(0xFFC9CED6)]),
          border: Border(bottom: BorderSide(color: Color(0xFF8D949E), width: 0.6)),
        ),
        child: Row(children: [
          Icon(player.isPlaying ? Icons.play_arrow_rounded : Icons.pause_rounded, size: h * 0.075, color: const Color(0xFF2F6FD6)),
          Expanded(
            child: Text(tr.nowPlaying,
                textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: h * 0.06, fontWeight: FontWeight.w700, color: ink)),
          ),
          Icon(Icons.battery_full_rounded, size: h * 0.075, color: const Color(0xFF3BAA3B)),
        ]),
      );
      final art = Art(url: player.coverUrl, label: media.title, size: w * 0.42, radius: 0);
      return ColoredBox(
        color: Colors.white,
        child: Column(children: [
          bar,
          Expanded(
            child: Padding(
              padding: EdgeInsets.fromLTRB(f * 4, f * 3.5, f * 4, 0),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                // Artwork, with its reflection on the screen's glossy floor.
                Column(children: [
                  art,
                  SizedBox(
                    height: w * 0.08,
                    width: w * 0.42,
                    child: ClipRect(
                      child: ShaderMask(
                        shaderCallback: (r) => const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x55000000), Colors.transparent]).createShader(r),
                        blendMode: BlendMode.dstIn,
                        child: Transform.flip(flipY: true, child: OverflowBox(alignment: Alignment.bottomCenter, maxHeight: w * 0.42, child: art)),
                      ),
                    ),
                  ),
                ]),
                SizedBox(width: f * 4),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(top: f * 3),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(t?.title ?? media.title, maxLines: 2, overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: f * 5.2, fontWeight: FontWeight.w700, color: ink, height: 1.15)),
                      SizedBox(height: f * 1.5),
                      Text(t?.artist ?? media.subtitle, maxLines: 2, overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: f * 4.4, color: const Color(0xFF4A5059))),
                    ]),
                  ),
                ),
              ]),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(f * 4, 0, f * 4, f * 3.5),
            child: showVolume ? _VolumeBar(f: f) : _Progress(f: f, live: media.kind == MediaKind.radio),
          ),
        ]),
      );
    });
  }
}

/// A glossy blue bar, as on the screens of pocket players of the 2000s.
class _GlossBar extends StatelessWidget {
  const _GlossBar({required this.value, required this.height});
  final double value;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      decoration: BoxDecoration(border: Border.all(color: const Color(0xFF7D8693), width: 0.6), color: const Color(0xFFE9ECF0)),
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: value.clamp(0.0, 1.0),
        heightFactor: 1,
        child: const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF9CC8FF), Color(0xFF3C82E6), Color(0xFF1E5FC2)],
              stops: [0, 0.5, 1],
            ),
          ),
        ),
      ),
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.f, required this.live});
  final double f;
  final bool live;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(fontSize: f * 3.6, fontWeight: FontWeight.w600, color: const Color(0xFF30353C), fontFeatures: const [FontFeature.tabularFigures()]);
    if (live) {
      return Row(children: [
        Expanded(child: _GlossBar(value: 1, height: f * 3)),
        SizedBox(width: f * 2),
        Text(tr.liveBadge, style: style),
      ]);
    }
    return ListenableBuilder(
      listenable: Listenable.merge([player.position, player.duration]),
      builder: (context, _) {
        final total = player.duration.value ?? Duration.zero;
        final pos = player.position.value;
        final v = total.inMilliseconds > 0 ? pos.inMilliseconds / total.inMilliseconds : 0.0;
        return Column(children: [
          _GlossBar(value: v, height: f * 3),
          SizedBox(height: f * 1),
          Row(children: [
            Text(formatDuration(pos), style: style),
            const Spacer(),
            Text(total.inMilliseconds > 0 ? '-${formatDuration(total - pos)}' : '--:--', style: style),
          ]),
        ]);
      },
    );
  }
}

class _VolumeBar extends StatelessWidget {
  const _VolumeBar({required this.f});
  final double f;

  @override
  Widget build(BuildContext context) {
    final c = const Color(0xFF30353C);
    return Column(children: [
      Row(children: [
        Icon(Icons.volume_mute_rounded, size: f * 5, color: c),
        SizedBox(width: f * 1.5),
        Expanded(child: _GlossBar(value: player.volume, height: f * 3)),
        SizedBox(width: f * 1.5),
        Icon(Icons.volume_up_rounded, size: f * 5, color: c),
      ]),
      SizedBox(height: f * 1),
      Text(tr.volume, style: TextStyle(fontSize: f * 3.6, fontWeight: FontWeight.w600, color: c)),
    ]);
  }
}
