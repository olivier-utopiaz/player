// The record crate: the covers of your albums stand in a wooden crate and flip under the finger,
// as in a record shop. Choosing one takes the record out of its sleeve and puts it on the turntable.
// Same crate as in Player for iPhone (iOS/Player/AlbumCrate.swift).
//
// The room, the crate and the record are rendered pictures (assets/crate). The sleeves are drawn live
// between the room and the front board of the crate, with the camera the pictures were rendered with.

import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'l10n/l10n.dart';
import 'now_playing.dart';
import 'player.dart';
import 'ui.dart';

/// What the crate needs to know about an album, whatever the source (folders, Bandcamp, Subsonic).
class CrateAlbum {
  CrateAlbum({required this.id, required this.title, required this.artist, required this.artwork, required this.tracks, required this.page});
  final String id, title, artist;

  /// Asked only for the sleeves on screen.
  final String? Function() artwork;
  final Future<List<Media>> Function() tracks;

  /// The album page, with its list of tracks.
  final Widget Function() page;

  String get _name => (artist.trim().isEmpty ? title : artist).trim();

  /// Letter used by the index on the side: the artist's, or the title's when there is no artist.
  late final String letter = () {
    final name = _plain(_name);
    if (name.isEmpty) return '#';
    final first = String.fromCharCode(name.runes.first);
    return RegExp(r'\p{L}', unicode: true).hasMatch(first) ? first.toUpperCase() : '#';
  }();

  /// Order of the records in the crate: names that start with a digit or a sign first, then by artist and title.
  late final List<String> _order = [letter == '#' ? '0' : '1', _plain(_name), _plain(title)];

  static int compare(CrateAlbum a, CrateAlbum b) {
    for (var i = 0; i < a._order.length; i++) {
      final c = a._order[i].compareTo(b._order[i]);
      if (c != 0) return c;
    }
    return 0;
  }

  static const _accents = {
    'à': 'a', 'á': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a', 'æ': 'ae', 'ç': 'c', 'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e',
    'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i', 'ñ': 'n', 'ò': 'o', 'ó': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o', 'ø': 'o', 'œ': 'oe',
    'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', 'ý': 'y', 'ÿ': 'y', 'š': 's', 'ž': 'z', 'č': 'c', 'ł': 'l',
  };

  /// Lower case, without accents.
  static String _plain(String s) => s.toLowerCase().split('').map((c) => _accents[c] ?? c).join();
}

// MARK: Scene

/// Geometry shared by the rendered pictures and the live sleeves. Lengths are in points of the picture,
/// which is `size` wide and tall; one sleeve is `side` points wide.
abstract final class CrateScene {
  static const size = Size(560, 1300);

  /// Middle of the top edge of the front board, where the camera looks.
  static const focus = Offset(280, 650);
  static const side = 290.0;

  /// The front board: height below `focus`, and frame of its cut-out picture.
  static const boardHeight = 97.0;
  static const board = Rect.fromLTWH(90, 620, 380, 150);
  static const handHole = Rect.fromLTWH(226, 662, 108, 26);

  /// Room taken by the sleeves above `focus`.
  static const stackHeight = 300.0;

  /// Distance on screen between the tops of two sleeves that follow each other.
  static const topGap = 17.0;

  /// Top edge of the front sleeve, above `focus`.
  static const frontTop = 235.0;

  static const _cameraDistance = 1200.0;
  static const _cameraPitch = -30 * math.pi / 180;

  /// Height of the front board, in sleeve widths: the origin of the 3D space is on its top edge.
  static const _boardTop = 0.36;

  /// `offset`: 0 for the front sleeve, positive for those behind it, negative for those already flipped forward.
  static CratePose pose(double offset) {
    if (offset >= 0) return CratePose(0.3 + 0.125 * offset, 0.035, 18 + 1.2 * offset);
    final t = math.min(1.0, -offset), flipped = math.max(0.0, -offset - 1);
    // It tilts towards the viewer, then slips down behind the front board.
    return CratePose(0.3 - 0.15 * t - 0.03 * flipped, 0.035 - 0.63 * t * t - 0.012 * flipped, 18 - 30 * t - 30 * math.sin(t * math.pi));
  }

  /// Projects a `side` × `side` widget, whose top left corner is at the origin, onto the picture.
  static Matrix4 projection(CratePose pose) {
    final camera = Matrix4.identity()..setEntry(3, 2, -1 / _cameraDistance);
    final m = Matrix4.translationValues(focus.dx, focus.dy, 0)
      ..multiply(camera)
      ..multiply(Matrix4.rotationX(_cameraPitch))
      ..multiply(Matrix4.translationValues(0, -(pose.height - _boardTop) * side, -pose.depth * side))
      ..multiply(Matrix4.rotationX(pose.lean * math.pi / 180))
      ..multiply(Matrix4.translationValues(-side / 2, -side, 0));
    // The depth has done its part in the perspective: what is drawn is flat.
    for (var column = 0; column < 4; column++) {
      m.setEntry(2, column, column == 2 ? 1 : 0);
    }
    return m;
  }
}

/// Position of a sleeve: distance behind the front board and height (in sleeve widths), backwards tilt (in degrees).
class CratePose {
  const CratePose(this.depth, this.height, this.lean);
  final double depth, height, lean;

  static const lifted = CratePose(0.24, 0.2, 29);

  CratePose mixed(CratePose other, double t) =>
      CratePose(depth + (other.depth - depth) * t, height + (other.height - height) * t, lean + (other.lean - lean) * t);
}

/// Where the scene goes: as large as the screen allows, the crate just above the title.
class CrateLayout {
  /// `top`: height of what covers the top of the scene (app bar, genres).
  factory CrateLayout(Size size, double top) {
    const title = 78.0, full = CrateScene.stackHeight + CrateScene.boardHeight;
    final scale = math.max(size.width / CrateScene.size.width, math.min(size.width / 390, (size.height - top - title - 12) / full));
    // The picture must reach the top of the screen.
    final focusY = math.min(size.height - title - CrateScene.boardHeight * scale, CrateScene.focus.dy * scale);
    return CrateLayout._(scale, Offset(size.width / 2 - CrateScene.focus.dx * scale, focusY - CrateScene.focus.dy * scale), focusY,
        focusY + CrateScene.boardHeight * scale + 12);
  }
  const CrateLayout._(this.scale, this.origin, this.focusY, this.titleTop);

  final double scale;
  final Offset origin;
  final double focusY, titleTop;
}

// MARK: Sleeves

/// Turns a cover into a cardboard sleeve, once: the light of the room and a little wear are painted on it,
/// so nothing has to be blended while the records move.
abstract final class _SleevePrinter {
  static const _side = 640.0;

  /// Two crates' worth of visible sleeves: about 1.6 MB each.
  static const _limit = 24;
  static final _cache = LinkedHashMap<String, ui.Image>();

  /// Part of the keys: goes up when the sleeves have to be printed again.
  static int _edition = 0;

  static String key(CrateAlbum a, String? artwork) => ['$_edition', artwork ?? '', a.artist, a.title].join('\n');

  /// A cover can be replaced at the same address.
  static void forgetAll() {
    _edition++;
    for (final image in _cache.values) {
      image.dispose();
    }
    _cache.clear();
  }

  /// A copy of the picture, to be disposed of by whoever asked for it.
  static ui.Image? cached(String key) {
    final image = _cache.remove(key);
    if (image == null) return null;
    _cache[key] = image;
    return image.clone();
  }

  static Future<ui.Image> print(CrateAlbum album, String? artwork) async {
    final key = _SleevePrinter.key(album, artwork);
    final done = cached(key);
    if (done != null) return done;
    final provider = imageFor(artwork);
    final [cover, light, wear] = await Future.wait([
      provider == null ? Future.value(null) : _load(ResizeImage(provider, width: _side.toInt())),
      _load(const AssetImage('assets/crate/crate-light.webp')),
      _load(const AssetImage('assets/crate/crate-wear.webp')),
    ]);
    final recorder = ui.PictureRecorder();
    const rect = Rect.fromLTWH(0, 0, _side, _side);
    final canvas = Canvas(recorder, rect);
    if (cover != null) {
      paintImage(canvas: canvas, rect: rect, image: cover.image, fit: BoxFit.cover, filterQuality: FilterQuality.medium);
    } else {
      _drawPlain(canvas, album);
    }
    if (wear != null) paintImage(canvas: canvas, rect: rect, image: wear.image, fit: BoxFit.fill);
    if (light != null) paintImage(canvas: canvas, rect: rect, image: light.image, fit: BoxFit.fill, blendMode: BlendMode.multiply);
    final picture = recorder.endRecording();
    final printed = await picture.toImage(_side.toInt(), _side.toInt());
    picture.dispose();
    for (final i in [cover, light, wear]) {
      i?.dispose();
    }
    // A cover that did not load (no network…) is tried again next time.
    if ((cover != null || provider == null) && key == _SleevePrinter.key(album, artwork)) {
      _cache.remove(key)?.dispose();
      _cache[key] = printed.clone();
      while (_cache.length > _limit) {
        _cache.remove(_cache.keys.first)!.dispose();
      }
    }
    return printed;
  }

  static Future<ImageInfo?> _load(ImageProvider provider) {
    final done = Completer<ImageInfo?>();
    final stream = provider.resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener((info, _) {
      stream.removeListener(listener);
      done.isCompleted ? info.dispose() : done.complete(info);
    }, onError: (_, __) {
      stream.removeListener(listener);
      if (!done.isCompleted) done.complete(null);
    });
    stream.addListener(listener);
    return done.future;
  }

  /// No cover: a plain cardboard sleeve with the names written on it.
  static void _drawPlain(Canvas canvas, CrateAlbum album) {
    canvas.drawRect(const Rect.fromLTWH(0, 0, _side, _side), Paint()..color = const Color(0xFFCCAD82));
    void write(String text, double y, double size, FontWeight weight, int lines) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: TextStyle(color: _ink, fontSize: size, fontWeight: weight, height: 1.15)),
        textDirection: TextDirection.ltr,
        maxLines: lines,
        ellipsis: '…',
      )..layout(maxWidth: _side - 80);
      painter.paint(canvas, Offset(40, y));
      painter.dispose();
    }

    write(album.artist, 36, 34, FontWeight.w500, 1);
    write(album.title, 92, 58, FontWeight.w800, 3);
  }
}

const _ink = Color(0xFF3B2414);

class _Sleeve extends StatefulWidget {
  const _Sleeve({required this.album, required this.artwork, required this.offset});
  final CrateAlbum album;
  final String? artwork;

  /// See `CrateScene.pose`.
  final double offset;

  @override
  State<_Sleeve> createState() => _SleeveState();
}

class _SleeveState extends State<_Sleeve> {
  ui.Image? _picture;
  late String _key = _SleevePrinter.key(widget.album, widget.artwork);

  @override
  void initState() {
    super.initState();
    _print();
  }

  @override
  void didUpdateWidget(_Sleeve old) {
    super.didUpdateWidget(old);
    final key = _SleevePrinter.key(widget.album, widget.artwork);
    if (key == _key) return;
    _key = key;
    _print();
  }

  /// The previous picture stays until the new one is ready.
  Future<void> _print() async {
    final key = _key;
    var picture = _SleevePrinter.cached(key);
    if (picture != null) {
      _picture?.dispose();
      _picture = picture;
      return;
    }
    picture = await _SleevePrinter.print(widget.album, widget.artwork);
    if (!mounted || key != _key) {
      picture.dispose();
      return;
    }
    setState(() {
      _picture?.dispose();
      _picture = picture;
    });
  }

  @override
  void dispose() {
    _picture?.dispose();
    super.dispose();
  }

  static const _dark = Color(0xFF0A0402);

  @override
  Widget build(BuildContext context) {
    final d = widget.offset;
    return SizedBox.square(
      dimension: CrateScene.side,
      child: Stack(fit: StackFit.expand, children: [
        _picture == null
            ? const ColoredBox(color: Color(0xFF6B5942))
            : RawImage(image: _picture, fit: BoxFit.fill, filterQuality: FilterQuality.medium),
        // The sleeve in front hides the light from the one behind.
        if (d > 0)
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: const [0, 0.13, 1], colors: [
                _dark.withValues(alpha: 0),
                _dark.withValues(alpha: 0.8 * math.min(1, d * 1.4)),
                _dark.withValues(alpha: math.min(1, d * 1.4)),
              ]),
            ),
          ),
        ColoredBox(color: _dark.withValues(alpha: d > 0 ? math.min(0.6, d * 0.075) : math.min(0.35, -d * 0.35))),
        // A reflection crosses the cover while it flips.
        if (d < 0 && d > -1)
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [
                const Color(0x00FFE3B8),
                const Color(0xFFFFE3B8).withValues(alpha: 0.28 * math.sin(-d * math.pi)),
                const Color(0x00FFE3B8),
              ]),
            ),
          ),
        const Align(alignment: Alignment.topCenter, child: SizedBox(height: 1, width: double.infinity, child: ColoredBox(color: Color(0x80FFEDD1)))),
      ]),
    );
  }
}

// MARK: Motion

/// Position in the crate, moved by the finger then by a spring: the finger can catch the records in mid-flight.
class CrateMotion extends ChangeNotifier {
  CrateMotion(TickerProvider vsync) {
    _ticker = vsync.createTicker(_tick);
  }

  late final Ticker _ticker;

  /// Index of the front sleeve; between two whole numbers, a sleeve is flipping.
  double position = 0;
  int target = 0;
  double _velocity = 0;
  double? _dragStart;
  Duration? _last;

  /// Number of sleeves flipped at most on the way to a distant one: beyond that, the crate jumps.
  static const longestRide = 6.0;

  void place(int index) {
    _stop();
    _dragStart = null;
    target = index;
    position = index.toDouble();
    notifyListeners();
  }

  /// Albums were added or removed before the front one: same record in front, without disturbing the finger or the spring.
  void shift(int sleeves, int count) {
    target = (target + sleeves).clamp(0, math.max(0, count - 1));
    if (_dragStart != null) _dragStart = _dragStart! + sleeves;
    position += sleeves;
    notifyListeners();
  }

  void drag(double sleeves, int count) {
    if (count == 0) return;
    if (_dragStart == null) {
      _stop();
      _dragStart = position;
    }
    final p = _dragStart! + sleeves, last = count - 1.0;
    // Past the ends, the crate resists.
    position = p < 0 ? p * 0.3 : (p > last ? last + (p - last) * 0.3 : p);
    notifyListeners();
  }

  /// End of a drag; `speed` in sleeves per second.
  void release(double speed, int count, {required bool animated}) {
    if (_dragStart == null) return;
    _dragStart = null;
    _velocity = speed;
    _go((position + speed * 0.16).round(), count, animated);
  }

  void go(int index, int count, {required bool animated}) {
    _velocity = 0;
    _go(index, count, animated);
  }

  void _go(int index, int count, bool animated) {
    target = index.clamp(0, math.max(0, count - 1));
    if (!animated) return place(target);
    final distance = target - position;
    if (distance.abs() > longestRide) position = target - longestRide * distance.sign;
    if (_ticker.isActive) return;
    _last = null;
    _ticker.start();
  }

  void _stop() {
    _ticker.stop();
    _velocity = 0;
  }

  void _tick(Duration time) {
    final elapsed = math.min(0.05, (time - (_last ?? time)).inMicroseconds / 1e6);
    _last = time;
    for (var i = 0; i < 4; i++) {
      _velocity += ((target - position) * 170 - _velocity * 24) * elapsed / 4;
      position += _velocity * elapsed / 4;
    }
    if (elapsed > 0 && (target - position).abs() < 0.001 && _velocity.abs() < 0.01) {
      _stop();
      position = target.toDouble();
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}

// MARK: Crate

/// The albums in the crate, filling the space given, app bar included.
class AlbumCrate extends StatefulWidget {
  const AlbumCrate({super.key, required this.albums, this.top = 0});

  /// A new list each time it changes: the same one means nothing to sort again.
  final List<CrateAlbum> albums;

  /// Height of what covers the top of the scene (app bar, genres).
  final double top;

  @override
  State<AlbumCrate> createState() => _AlbumCrateState();
}

class _AlbumCrateState extends State<AlbumCrate> with TickerProviderStateMixin {
  late final _motion = CrateMotion(this)..addListener(_moved);

  /// The chosen record: its sleeve rises, then the record slides out of it (in sleeve widths).
  late final _lift = AnimationController(vsync: this, duration: const Duration(milliseconds: 450));
  late final _slide = AnimationController(vsync: this, upperBound: 2.2);
  List<CrateAlbum> _records = [];
  List<(String, int)> _letters = [];

  /// The album being taken out of the crate, and the number of this choice (a new one or a tap cancels it).
  String? _chosen;
  int _choice = 0;

  /// The record is out, its tracks are still on their way: a tap gives up.
  bool _waiting = false;
  int _lastFront = 0;

  /// Distance covered by the finger since the start of the drag.
  double _dragged = 0;

  /// Building the address of a cover can be costly (Subsonic) or look at the disk: not at each frame.
  final _covers = <String, String?>{};

  String? _cover(CrateAlbum a) => _covers.putIfAbsent(a.id, a.artwork);

  int get _front => _motion.position.round().clamp(0, math.max(0, _records.length - 1));
  bool get _animated => !MediaQuery.disableAnimationsOf(context);

  @override
  void initState() {
    super.initState();
    _SleevePrinter.forgetAll();
    _fill();
  }

  @override
  void didUpdateWidget(AlbumCrate old) {
    super.didUpdateWidget(old);
    // A cover may have been found or changed.
    _covers.clear();
    if (!identical(old.albums, widget.albums)) _fill();
  }

  @override
  void dispose() {
    _choice++;
    _motion.dispose();
    _lift.dispose();
    _slide.dispose();
    super.dispose();
  }

  /// Puts the albums in order in the crate, and keeps the same one in front when the list changes.
  void _fill() {
    final place = _front, current = _records.isEmpty ? null : _records[place].id;
    _records = [...widget.albums]..sort(CrateAlbum.compare);
    final seen = <String>{};
    _letters = [
      for (final (i, r) in _records.indexed)
        if (seen.add(r.letter)) (r.letter, i),
    ];
    final kept = current == null ? -1 : _records.indexWhere((r) => r.id == current);
    final front = kept >= 0 ? kept : math.min(place, math.max(0, _records.length - 1));
    // Set before moving: no vibration, the finger did nothing.
    _lastFront = front;
    // Even for the same place: the target may be past the end of a shorter list.
    kept < 0 ? _motion.place(front) : _motion.shift(kept - place, _records.length);
  }

  void _moved() {
    if (_front == _lastFront) return;
    _lastFront = _front;
    HapticFeedback.selectionClick();
  }

  // MARK: Actions

  /// Takes the front record out of its sleeve, then hands it over to the full player, which puts it on the turntable.
  Future<void> _choose() async {
    if (_waiting) return _giveUp();
    if (_chosen != null || _records.isEmpty) return;
    final record = _records[_front], request = player.playRequests, choice = ++_choice, animated = _animated;
    _motion.go(_front, _records.length, animated: animated);
    HapticFeedback.mediumImpact();
    setState(() => _chosen = record.id);
    // The turntable must be there when the player opens.
    for (final picture in const ['crate/crate-desk', 'skins/turntable', 'skins/tonearm']) {
      unawaited(precacheImage(AssetImage('assets/$picture.webp'), context));
    }
    final loading = record.tracks().catchError((_) => <Media>[]);
    if (animated) {
      _lift.animateTo(1, curve: Curves.easeOutCubic);
      await Future<void>.delayed(const Duration(milliseconds: 180));
      if (choice != _choice) return;
      _slide.animateTo(0.5, duration: const Duration(milliseconds: 450), curve: Curves.easeOut);
      await Future<void>.delayed(const Duration(milliseconds: 430));
      if (choice != _choice) return;
    }
    setState(() => _waiting = true);
    final items = await loading;
    if (choice != _choice) return;
    // Something else was started, or another screen opened meanwhile: the record goes back without a word.
    final wanted = player.playRequests == request && (ModalRoute.of(context)?.isCurrent ?? true) && Visibility.of(context);
    if (!wanted || items.isEmpty) {
      _giveUp();
      if (wanted) _unavailable();
      return;
    }
    setState(() => _waiting = false);
    // The record leaves by the top of the screen while the player opens.
    if (animated) _slide.animateTo(2.2, duration: const Duration(milliseconds: 400), curve: Curves.easeIn);
    unawaited(player.playOnTurntable(items, landing: animated));
    unawaited(openNowPlaying(context));
    // It comes down once the player is open, then the arm sets down on it.
    await Future<void>.delayed(const Duration(milliseconds: 550));
    player.recordLanded();
    // Back in the crate once the player hides it.
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (choice != _choice) return;
    _lift.value = 0;
    _slide.value = 0;
    setState(() => _chosen = null);
  }

  /// The record goes back into its sleeve.
  Future<void> _giveUp() async {
    final choice = ++_choice;
    setState(() => _waiting = false);
    if (_animated) {
      const back = Duration(milliseconds: 300);
      _lift.animateBack(0, duration: back, curve: Curves.easeInOut);
      _slide.animateBack(0, duration: back, curve: Curves.easeInOut);
      await Future<void>.delayed(back);
      if (choice != _choice) return;
    }
    _lift.value = 0;
    _slide.value = 0;
    setState(() => _chosen = null);
  }

  /// The album page, where the cover may be changed.
  Future<void> _openPage(CrateAlbum album) async {
    if (_chosen != null) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => album.page()));
    if (!mounted) return;
    _SleevePrinter.forgetAll();
    setState(_covers.clear);
  }

  void _unavailable() => showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr.tracksUnavailable),
          content: Text(tr.tracksUnavailableHelp),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
        ),
      );

  /// `height`: above the top edge of the front board, in points of the picture.
  void _tapped(double height) {
    if (_waiting) {
      _giveUp();
      return;
    }
    if (_records.isEmpty || _chosen != null || height < -CrateScene.boardHeight) return;
    if (height <= CrateScene.frontTop) {
      _choose();
    } else if (height < CrateScene.stackHeight + 20) {
      // On the top of a record further back: it comes to the front.
      final steps = math.min(6, ((height - CrateScene.frontTop) / CrateScene.topGap).ceil());
      _motion.go(_front + steps, _records.length, animated: _animated);
    }
  }

  // MARK: Layers

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final size = box.biggest;
        final layout = CrateLayout(size, widget.top);
        return Stack(clipBehavior: Clip.hardEdge, children: [
          // The pictures and the sleeves react through the layer above.
          Positioned(
            left: layout.origin.dx,
            top: layout.origin.dy,
            width: CrateScene.size.width * layout.scale,
            height: CrateScene.size.height * layout.scale,
            child: ExcludeSemantics(child: IgnorePointer(child: FittedBox(fit: BoxFit.fill, child: SizedBox.fromSize(size: CrateScene.size, child: _scene())))),
          ),
          Positioned.fill(child: _touchLayer(layout)),
          if (_records.isNotEmpty) ...[
            Positioned(left: 20, right: 20, top: layout.titleTop, child: AnimatedBuilder(animation: _motion, builder: (_, __) => _titleRow())),
            if (_letters.length > 1)
              Positioned(
                right: 6,
                top: widget.top + 14,
                width: _LetterRail.width,
                height: math.min(_letters.length * 22.0, math.max(0, layout.titleTop - widget.top - 100)),
                child: AnimatedBuilder(
                  animation: _motion,
                  builder: (_, __) => _LetterRail(
                    letters: [for (final l in _letters) l.$1],
                    current: _records[_front].letter,
                    onSelect: (i) => _chosen == null ? _motion.go(_letters[i].$2, _records.length, animated: _animated) : null,
                  ),
                ),
              ),
          ],
        ]);
      });

  Widget _scene() => Stack(children: [
        Positioned.fill(child: Image.asset('assets/crate/crate-room.webp', fit: BoxFit.fill, filterQuality: FilterQuality.medium)),
        Positioned.fill(child: AnimatedBuilder(animation: Listenable.merge([_motion, _lift, _slide]), builder: (_, __) => _sleeves())),
        Positioned.fromRect(rect: CrateScene.handHole, child: const ColoredBox(color: Color(0xE00D0603))),
        Positioned.fromRect(rect: CrateScene.board, child: Image.asset('assets/crate/crate-front.webp', fit: BoxFit.fill, filterQuality: FilterQuality.medium)),
        // Keeps the texts readable at the top and at the bottom of the screen.
        const Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0, 0.16, 0.3, 0.58, 0.72, 1],
                colors: [Color(0x80000000), Color(0x59000000), Color(0x00000000), Color(0x00000000), Color(0x80000000), Color(0xB3000000)],
              ),
            ),
          ),
        ),
      ]);

  Widget _sleeves() {
    final position = _motion.position;
    // Records further back are hidden by the others, and those flipped long ago by the front board.
    final first = math.max(0, (position - 3.5).ceil()), last = math.min(_records.length - 1, (position + 6.8).floor());
    return ClipRect(
      // What slips behind the front board must not come out below it.
      clipper: const _AboveBoard(),
      child: Stack(children: [
        // From the back to the front, each sleeve over the one behind it.
        for (var i = last; i >= first; i--) ..._sleeve(_records[i], i - position),
      ]),
    );
  }

  List<Widget> _sleeve(CrateAlbum r, double offset) {
    final raised = r.id == _chosen;
    final projection = CrateScene.projection(CrateScene.pose(offset).mixed(CratePose.lifted, raised ? _lift.value : 0));
    return [
      if (raised)
        Transform(
          key: const ValueKey('record'),
          transform: projection,
          child: SizedBox.square(
            dimension: CrateScene.side,
            child: Transform.translate(
              offset: Offset(0, -CrateScene.side * _slide.value),
              child: Center(child: RecordDisc(size: CrateScene.side * 0.94, label: Art(url: _cover(r), label: r.title, size: CrateScene.side * 0.32, radius: 0, icon: Icons.album))),
            ),
          ),
        ),
      Transform(
        key: ValueKey('sleeve ${r.id}'),
        transform: projection,
        child: _Sleeve(album: r, artwork: _cover(r), offset: offset),
      ),
    ];
  }

  Widget _touchLayer(CrateLayout layout) {
    final sleeveHeight = CrateScene.side * layout.scale * 0.42;
    void release(double speed) => _motion.release(speed, _records.length, animated: _animated);
    return AnimatedBuilder(
      animation: _motion,
      builder: (context, child) => Semantics(
        container: true,
        button: true,
        label: tr.recordCrate,
        value: _records.isEmpty ? '' : '${_records[_front].title}, ${_subtitle()}',
        increasedValue: _front + 1 < _records.length ? _records[_front + 1].title : null,
        decreasedValue: _front > 0 ? _records[_front - 1].title : null,
        onTapHint: tr.recordCrateHint,
        onTap: _records.isEmpty ? null : _choose,
        onIncrease: _front + 1 < _records.length ? () => _motion.go(_front + 1, _records.length, animated: false) : null,
        onDecrease: _front > 0 ? () => _motion.go(_front - 1, _records.length, animated: false) : null,
        child: child,
      ),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTapUp: (d) => _tapped((layout.focusY - d.localPosition.dy) / layout.scale),
        onVerticalDragStart: (_) => _dragged = 0,
        onVerticalDragUpdate: (d) {
          if (_chosen != null) return;
          _motion.drag((_dragged += d.delta.dy) / sleeveHeight, _records.length);
        },
        onVerticalDragEnd: (d) => release(d.velocity.pixelsPerSecond.dy / sleeveHeight),
        // The system took the touch away (call, notifications…): the records settle.
        onVerticalDragCancel: () => release(0),
      ),
    );
  }

  String _subtitle() {
    final artist = _records[_front].artist, place = tr.recordPosition(_front + 1, _records.length);
    return artist.isEmpty ? place : '$artist · $place';
  }

  Widget _titleRow() {
    const shadow = [Shadow(color: Colors.black54, blurRadius: 4)];
    final r = _records[_front];
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.4,
      child: Row(children: [
        Expanded(
          child: ExcludeSemantics(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(r.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold, shadows: shadow)),
              Text(_subtitle(), maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 15, fontFeatures: [FontFeature.tabularFigures()], shadows: shadow)),
            ]),
          ),
        ),
        const SizedBox(width: 12),
        if (_waiting) const Padding(padding: EdgeInsets.only(right: 12), child: SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))),
        IconButton(
          tooltip: tr.seeTracks,
          icon: const Icon(Icons.format_list_bulleted_rounded, color: Colors.white),
          style: IconButton.styleFrom(backgroundColor: Colors.white24, fixedSize: const Size(48, 48)),
          onPressed: () => _openPage(r),
        ),
      ]),
    );
  }
}

class _AboveBoard extends CustomClipper<Rect> {
  const _AboveBoard();

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width, CrateScene.focus.dy + CrateScene.boardHeight / 2);

  @override
  bool shouldReclip(_AboveBoard old) => false;
}

/// Letters on the side, like the dividers of a record shop: slide a finger along them to go straight to an artist.
class _LetterRail extends StatefulWidget {
  const _LetterRail({required this.letters, required this.current, required this.onSelect});
  final List<String> letters;
  final String current;
  final ValueChanged<int> onSelect;

  /// Width of the strip; the finger may land a little beside it.
  static const width = 44.0;

  @override
  State<_LetterRail> createState() => _LetterRailState();
}

class _LetterRailState extends State<_LetterRail> {
  /// The letter under the finger.
  int? _touched;

  static const _card = Color(0xFFF2E0BD);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final row = box.maxHeight / widget.letters.length, marker = math.min(22.0, row + 3);
      void touch(PointerEvent e) {
        final i = (e.localPosition.dy / math.max(1, row)).floor().clamp(0, widget.letters.length - 1);
        if (i == _touched) return;
        setState(() => _touched = i);
        widget.onSelect(i);
      }

      void leave(PointerEvent _) => setState(() => _touched = null);
      final touched = _touched == null ? null : math.min(_touched!, widget.letters.length - 1);
      final shown = touched == null ? widget.current : widget.letters[touched];
      // Screen readers go through the crate itself, which is adjustable.
      return ExcludeSemantics(
        child: MediaQuery.withNoTextScaling(
          child: Stack(clipBehavior: Clip.none, children: [
            Positioned(
              right: 0,
              width: 26,
              top: -6,
              bottom: -6,
              child: DecoratedBox(
                decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(13), border: Border.all(color: Colors.white24)),
              ),
            ),
            Positioned.fill(
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: touch,
                onPointerMove: touch,
                onPointerUp: leave,
                onPointerCancel: leave,
                // Exactly one row each: the finger is matched to the letters by their height.
                child: Stack(clipBehavior: Clip.none, children: [
                  for (final (i, l) in widget.letters.indexed)
                    Positioned(
                      right: 13 - marker / 2,
                      width: marker,
                      top: (i + 0.5) * row - marker / 2,
                      height: marker,
                      child: DecoratedBox(
                        decoration: BoxDecoration(shape: BoxShape.circle, color: l == shown ? _card : null),
                        child: Center(
                          child: Text(l, style: TextStyle(fontSize: math.min(14, row * 0.75), height: 1, fontWeight: FontWeight.bold, color: l == shown ? _ink : Colors.white)),
                        ),
                      ),
                    ),
                ]),
              ),
            ),
            // The chosen letter in large, beside the finger that hides it, on a cardboard divider.
            if (touched != null)
              Positioned(
                right: _LetterRail.width + 8,
                top: (touched + 0.5) * row - 32,
                width: 64,
                height: 64,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: _card,
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 10, offset: Offset(0, 4))],
                  ),
                  child: Center(child: Text(shown, style: const TextStyle(fontSize: 36, fontWeight: FontWeight.w800, color: _ink))),
                ),
              ),
          ]),
        ),
      );
    });
  }
}

// MARK: Record

/// A record seen from above. Its reflections are part of the picture and stay still: only the label turns.
class RecordDisc extends StatelessWidget {
  const RecordDisc({super.key, required this.size, required this.label, this.turns});
  final double size;
  final Widget label;
  final Animation<double>? turns;

  @override
  Widget build(BuildContext context) {
    final sticker = ClipOval(child: SizedBox.square(dimension: size * 0.34, child: label));
    return SizedBox.square(
      dimension: size,
      child: Stack(alignment: Alignment.center, children: [
        Positioned.fill(child: Image.asset('assets/crate/record.webp', fit: BoxFit.fill, filterQuality: FilterQuality.medium)),
        turns == null ? sticker : RotationTransition(turns: turns!, child: sticker),
        SizedBox.square(
          dimension: size * 0.024,
          child: const DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [Color(0xFFF2F2F2), Color(0xFF7F7F7F)]))),
        ),
      ]),
    );
  }
}

/// The walnut table under the turntable, behind the full player.
class TurntableDesk extends StatelessWidget {
  const TurntableDesk({super.key});

  @override
  Widget build(BuildContext context) => const DecoratedBox(
        decoration: BoxDecoration(image: DecorationImage(image: AssetImage('assets/crate/crate-desk.webp'), fit: BoxFit.cover)),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: [0.5, 0.8, 1],
              colors: [Color(0x00000000), Color(0x99000000), Color(0xBF000000)],
            ),
          ),
        ),
      );
}
