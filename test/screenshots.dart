import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:abonman/core.dart';

const capture = bool.fromEnvironment('CAPTURE');

/// With CAPTURE and STORE, the screens below are rendered on a 6.9-inch
/// iPhone (440 × 956 points at 3×, 1320 × 2868 pixels) and written to
/// build/store/ in App Store upload order. Other captures are skipped.
const store = bool.fromEnvironment('STORE');
const storeScreens = [
  'maclar-dark',
  'people_dark',
  'field-rating',
  'ballot-mvp',
  'voting-podium',
];

/// Sizes the test view like a phone, or like the store device in STORE mode.
void phone(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = capture && store ? const Size(440, 956) : size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> loadTestFonts() async {
  if (!capture) return;
  await (FontLoader(
    'MaterialIcons',
  )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  for (final entry in {
    'Barlow': ['Regular', 'Medium', 'SemiBold', 'Bold'],
    'BarlowCondensed': ['SemiBold', 'Bold', 'ExtraBold'],
  }.entries) {
    final font = FontLoader(entry.key);
    for (final weight in entry.value) {
      font.addFont(rootBundle.load('assets/fonts/${entry.key}-$weight.ttf'));
    }
    await font.load();
  }
  await (FontLoader('packages/lucide_icons_flutter/Lucide')..addFont(
        rootBundle.load('packages/lucide_icons_flutter/assets/lucide.ttf'),
      ))
      .load();
}

Future<void> shot(WidgetTester tester, String name) async {
  if (!capture) return;
  final order = storeScreens.indexOf(name);
  if (store && order < 0) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('screen')),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: store ? 3 : 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final path = store
        ? 'build/store/${(order + 1).toString().padLeft(2, '0')}-$name.png'
        : 'build/screens/$name.png';
    File(path)
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
    image.dispose();
  });
}
