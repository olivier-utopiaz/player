// Mini player on Linux: the size goes through Player's own window channel (my_application.cc), never
// through window_manager, whose resize could be lost on GNOME.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player/desktop_window.dart';

import 'support/test_env.dart';

void main() {
  test('the mini player locks its size, then the big window comes back', () async {
    await setUpTestEnv({'mini-x': 10.0, 'mini-y': 20.0});
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var width = 1180.0, height = 800.0;
    final sizes = <Map<Object?, Object?>>[];
    final others = <String>[];
    final onTop = <Object?>[];
    messenger.setMockMethodCallHandler(const MethodChannel('net.utopiaz.player/window'), (call) async {
      final args = call.arguments as Map<Object?, Object?>;
      sizes.add(args);
      width = (args['width'] as int?)?.toDouble() ?? width;
      height = (args['height'] as int?)?.toDouble() ?? height;
      return null;
    });
    messenger.setMockMethodCallHandler(const MethodChannel('window_manager'), (call) async {
      final args = call.arguments;
      others.add(call.method == 'setBounds' && (args as Map).containsKey('width') ? 'resize' : call.method);
      if (call.method == 'setAlwaysOnTop') onTop.add((args as Map)['isAlwaysOnTop']);
      return switch (call.method) {
        'getBounds' => {'x': 5.0, 'y': 6.0, 'width': width, 'height': height},
        'isMaximized' || 'isFullScreen' => false,
        _ => true,
      };
    });

    final window = DesktopWindow();
    await window.init();
    expect(window.available, isTrue);
    expect(sizes.single, {'minWidth': 380, 'minHeight': 520, 'locked': false});

    sizes.clear();
    await window.enterMini();
    expect(window.mini, isTrue);
    expect(sizes.single, {'minWidth': 420, 'minHeight': 112, 'width': 420, 'height': 112, 'locked': true});

    sizes.clear();
    await window.exitMini();
    expect(window.mini, isFalse);
    // Grows first, and only then gets the big window's minimum size back.
    expect(sizes, [
      {'minWidth': 420, 'minHeight': 112, 'width': 1180, 'height': 800, 'locked': false},
      {'minWidth': 380, 'minHeight': 520, 'locked': false},
    ]);

    expect(others, isNot(contains(anyOf('resize', 'setMinimumSize', 'setMaximumSize', 'setResizable'))));

    // Left right after being opened: the exit waits for its turn and the big window is not left pinned.
    onTop.clear();
    await Future.wait([window.enterMini(), window.exitMini()]);
    expect(window.mini, isFalse);
    expect(onTop, [true, false]);
    expect(width, 1180);
  }, skip: Platform.isLinux ? false : 'Linux only');
}
