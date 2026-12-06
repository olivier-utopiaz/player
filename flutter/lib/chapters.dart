// Chapitres d'épisode : donnés par le flux (Podlove) ou par un fichier JSON (Podcasting 2.0).

import 'package:flutter/material.dart';

import 'l10n/l10n.dart';
import 'models.dart';
import 'player.dart';
import 'ui.dart';

class Chapter {
  Chapter(this.start, this.title, {this.image, this.link});
  final Duration start;
  final String title;
  final String? image, link;
}

class Chapters {
  static Future<List<Chapter>> load(Media m) async {
    if (m.chapters != null && m.chapters!.isNotEmpty) return m.chapters!;
    final src = m.chaptersUrl;
    if (src == null) return [];
    final json = await Net.getJson(src);
    final list = json is Map ? json['chapters'] : null;
    if (list is! List) return [];
    final out = <Chapter>[];
    for (final c in list) {
      if (c is! Map || c['toc'] == false) continue;
      final start = c['startTime'];
      if (start is! num) continue;
      out.add(Chapter(Duration(milliseconds: (start * 1000).round()), c['title'] as String? ?? '',
          image: c['img'] as String?, link: c['url'] as String?));
    }
    out.sort((a, b) => a.start.compareTo(b.start));
    return out;
  }

  /// « 00:01:23.456 » (Podlove) en durée.
  static Duration? parse(String? s) {
    if (s == null || s.isEmpty) return null;
    final parts = s.split(':').map((p) => double.tryParse(p.trim())).toList();
    if (parts.any((p) => p == null)) return null;
    var seconds = 0.0;
    for (final p in parts) {
      seconds = seconds * 60 + p!;
    }
    return Duration(milliseconds: (seconds * 1000).round());
  }

  static Chapter? current(List<Chapter> list, Duration pos) {
    Chapter? found;
    for (final c in list) {
      if (c.start <= pos + const Duration(milliseconds: 500)) found = c;
    }
    return found;
  }
}

/// Liste des chapitres de l'épisode en cours : on touche pour y aller.
Future<void> showChapters(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        maxChildSize: 0.95,
        builder: (context, scroll) => ValueListenableBuilder<Duration>(
          valueListenable: player.position,
          builder: (context, pos, _) {
            final list = player.chapters;
            final current = Chapters.current(list, pos);
            return ListView.builder(
              controller: scroll,
              itemCount: list.length + 1,
              itemBuilder: (context, i) {
                if (i == 0) {
                  return Padding(
                      padding: EdgeInsets.fromLTRB(20, 0, 20, 8), child: Text(tr.chapters, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)));
                }
                final c = list[i - 1];
                final on = identical(c, current);
                final end = i < list.length ? list[i].start : player.duration.value;
                return ListTile(
                  leading: c.image != null
                      ? Art(url: c.image, label: c.title, size: 44, radius: 6)
                      : SizedBox(width: 44, child: Center(child: Text('$i', style: TextStyle(fontWeight: FontWeight.w600, color: on ? Theme.of(context).colorScheme.primary : null)))),
                  title: Text(c.title.isEmpty ? tr.chapterN(i) : c.title, style: TextStyle(fontWeight: on ? FontWeight.w700 : FontWeight.normal)),
                  subtitle: Text(formatDuration(c.start) + (end != null && end > c.start ? ' · ${shortDuration(end - c.start)}' : '')),
                  trailing: on ? Icon(Icons.graphic_eq, color: Theme.of(context).colorScheme.primary) : null,
                  onTap: () {
                    player.seek(c.start);
                    if (!player.isPlaying) player.toggle();
                  },
                );
              },
            );
          },
        ),
      ),
    );
