// Favorite radio stations: adding, removing, ordering, and how they are saved between launches.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:player/models.dart';
import 'package:player/stores.dart';

import 'support/test_env.dart';

Station _station(String name, {String group = 'Radios'}) => Station(title: name, url: 'https://$name.example/live', group: group);

/// A fresh store holding stations A, B, C and D, with no favorites.
StationStore _store() {
  final store = StationStore();
  for (final n in ['a', 'b', 'c', 'd']) {
    store.add(_station(n));
  }
  return store;
}

void main() {
  setUp(() => setUpTestEnv());

  test('toggleFavorite adds a station, then removes it on the second call', () {
    final store = _store();
    final a = store.list.first;
    store.toggleFavorite(a);
    expect(store.isFavorite(a), isTrue);
    store.toggleFavorite(a);
    expect(store.isFavorite(a), isFalse);
  });

  test('favoriteStations keeps the order in which favorites were added', () {
    final store = _store();
    for (final n in ['c', 'a', 'd']) {
      store.toggleFavorite(store.list.firstWhere((s) => s.title == n));
    }
    expect(store.favoriteStations.map((s) => s.title), ['c', 'a', 'd']);
  });

  test('moveFavorite moves a favorite down the list (drag and drop index convention)', () {
    final store = _store();
    for (final s in List.of(store.list)) {
      store.toggleFavorite(s);
    }
    // Dragging "a" below "c": Flutter's ReorderableListView reports newIndex = 3.
    store.moveFavorite(0, 3);
    expect(store.favoriteStations.map((s) => s.title), ['b', 'c', 'a', 'd']);
  });

  test('moveFavorite moves a favorite up the list', () {
    final store = _store();
    for (final s in List.of(store.list)) {
      store.toggleFavorite(s);
    }
    store.moveFavorite(3, 0);
    expect(store.favoriteStations.map((s) => s.title), ['d', 'a', 'b', 'c']);
  });

  test('favorites are saved in the preferences and read back by load', () async {
    final store = _store();
    store.toggleFavorite(store.list[1]);
    store.toggleFavorite(store.list[0]);
    expect(prefs.getStringList('favorites'), ['https://b.example/live', 'https://a.example/live']);

    final reopened = StationStore();
    await reopened.load();
    expect(reopened.favoriteStations.map((s) => s.title), ['b', 'a']);
  });

  test('delete removes the station from the favorites too', () {
    final store = _store();
    final b = store.list[1];
    store.toggleFavorite(b);
    store.delete(b);
    expect(store.favorites, isEmpty);
    expect(prefs.getStringList('favorites'), isEmpty);
  });

  test('update with a new link keeps the station in the favorites at the same place', () {
    final store = _store();
    final a = store.list[0], b = store.list[1];
    store.toggleFavorite(a);
    store.toggleFavorite(b);
    store.update(a, Station(title: 'a', url: 'https://a.example/new-live'));
    expect(store.favorites, ['https://a.example/new-live', 'https://b.example/live']);
    expect(store.favoriteStations.first.url, 'https://a.example/new-live');
  });

  test('a favorite whose station no longer exists is not shown', () async {
    await setUpTestEnv({'favorites': ['https://gone.example/live', 'https://a.example/live']});
    _store();
    final reopened = StationStore();
    await reopened.load();
    expect(reopened.favoriteStations.map((s) => s.title), ['a']);
  });

  test('stations are saved to radios.xspf grouped by category, then reloaded', () async {
    final store = StationStore()
      ..add(_station('x', group: 'Jazz'))
      ..add(_station('y', group: 'News'))
      ..add(_station('z', group: 'Jazz'));
    expect(store.list.map((s) => s.title), ['x', 'z', 'y']);

    final reopened = StationStore();
    await reopened.load();
    expect(reopened.list.map((s) => s.title), ['x', 'z', 'y']);
  });

  test('the own additions come first on screen, without changing the saved order', () async {
    final store = StationStore()
      ..add(_station('x', group: 'Jazz'))
      ..add(_station('y', group: 'News'))
      ..add(_station('z', group: 'Mes ajouts'));
    expect(store.displayGroups, ['Mes ajouts', 'Jazz', 'News']);
    expect(store.displayList.map((s) => s.title), ['z', 'x', 'y']);
    expect(store.groups, ['Jazz', 'News', 'Mes ajouts']);

    final reopened = StationStore();
    await reopened.load();
    expect(reopened.list.map((s) => s.title), ['x', 'y', 'z']);
  });

  test('importFiles skips stations that are already in the list', () async {
    final store = _store();
    final path = '${dataFolder.path}/import.m3u';
    await File(path).writeAsString('#EXTINF:-1,a again\nhttps://a.example/live\n#EXTINF:-1,New\nhttps://new.example/live\n');
    expect(await store.importFiles([path]), 1);
    expect(store.contains('https://new.example/live'), isTrue);
  });
}
