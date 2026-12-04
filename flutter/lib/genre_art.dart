// Vignettes graphiques des dossiers sans pochette (styles de musique) : une palette et une icône par style.

import 'package:flutter/material.dart';

import 'history.dart';
import 'ui.dart';

class GenreStyle {
  const GenreStyle(this.icon, this.colors);
  final IconData icon;
  final List<Color> colors;

  static GenreStyle of(String name) {
    final n = normalize(name);
    const table = <(List<String>, IconData, List<Color>)>[
      (['acid jazz'], Icons.music_note, [Color(0xFFC740F2), Color(0xFF541F9E)]),
      (['jazz', 'swing', 'bebop'], Icons.music_note, [Color(0xFFFA9E26), Color(0xFF9E331A)]),
      (['blues'], Icons.queue_music, [Color(0xFF2673F2), Color(0xFF0D2673)]),
      (['rock', 'alternative', 'indie', 'grunge', 'punk'], Icons.electric_bolt, [Color(0xFFF24040), Color(0xFF590D1F)]),
      (['metal', 'hard'], Icons.bolt, [Color(0xFF595961), Color(0xFF141419)]),
      (['b.o', 'bo', 'bande', 'soundtrack', 'film', 'ost'], Icons.movie, [Color(0xFF5C66FA), Color(0xFF1F1A66)]),
      (['classique', 'classical', 'opera', 'baroque'], Icons.piano, [Color(0xFFEBC780), Color(0xFF734D26)]),
      (['chanson', 'variete', 'francaise'], Icons.mic, [Color(0xFF33CCB3), Color(0xFF0D5973)]),
      (['hip-hop', 'hip hop', 'rap', 'trap'], Icons.headphones, [Color(0xFFFFCC1A), Color(0xFFD94D0D)]),
      (['electro', 'electronic', 'techno', 'house', 'dance', 'trance', 'ambient'], Icons.graphic_eq, [Color(0xFF1AD9F2), Color(0xFF591AD9)]),
      (['soul', 'funk', 'disco', 'r&b', 'rnb', 'motown'], Icons.album, [Color(0xFFF25999), Color(0xFF801A73)]),
      (['reggae', 'dub', 'ska'], Icons.wb_sunny, [Color(0xFF26B34D), Color(0xFFE6BF1A)]),
      (['pop'], Icons.auto_awesome, [Color(0xFFFF73B3), Color(0xFF8C4DF2)]),
      (['world', 'monde', 'afro', 'latin', 'bossa', 'salsa'], Icons.public, [Color(0xFFF28C33), Color(0xFF268C73)]),
      (['folk', 'country', 'acoustique'], Icons.eco, [Color(0xFF8CBF4D), Color(0xFF406626)]),
      (['lounge', 'chill', 'downtempo', 'trip'], Icons.nightlight_round, [Color(0xFF594DB3), Color(0xFF1A1A4D)]),
    ];
    for (final (keys, icon, colors) in table) {
      if (keys.any((k) => n == k || n.startsWith('$k ') || (k.length > 3 && n.contains(k)))) return GenreStyle(icon, colors);
    }
    final base = tintFor(name);
    return GenreStyle(Icons.music_note, [base, base.withValues(alpha: 0.55)]);
  }
}

class GenreArt extends StatelessWidget {
  const GenreArt({super.key, required this.name, required this.side});
  final String name;
  final double side;

  @override
  Widget build(BuildContext context) {
    final style = GenreStyle.of(name);
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: side,
        height: side,
        child: Stack(children: [
          Positioned.fill(
            child: DecoratedBox(
                decoration: BoxDecoration(gradient: LinearGradient(colors: style.colors, begin: Alignment.topLeft, end: Alignment.bottomRight))),
          ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                  gradient: RadialGradient(center: Alignment.topLeft, radius: 1.1, colors: [Colors.white.withValues(alpha: 0.32), Colors.transparent])),
            ),
          ),
          Positioned(
            right: -side * 0.12,
            top: -side * 0.15,
            child: Container(width: side * 0.8, height: side * 0.8, decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: 0.08))),
          ),
          Positioned(
            right: -side * 0.08,
            bottom: -side * 0.1,
            child: Transform.rotate(angle: -0.21, child: Icon(style.icon, size: side * 0.62, color: Colors.white.withValues(alpha: 0.22))),
          ),
          Positioned(left: side * 0.09, top: side * 0.09, child: Icon(style.icon, size: side * 0.2, color: Colors.white)),
        ]),
      ),
    );
  }
}
