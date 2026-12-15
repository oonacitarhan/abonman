import 'package:abonman/auth.dart';
import 'package:abonman/core.dart';
import 'package:abonman/main.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';

void setViewport(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  test('Native and web links only accept an invite or match identifier', () {
    const id = '75a81d20-d975-4df4-9b4b-660c60342388';
    for (final prefix in {'abonman://', appUrl}) {
      expect(parseAppLink(Uri.parse('${prefix}davet/a1b2c3d4?ref=chat')), (
        route: 'davet',
        token: 'A1B2C3D4',
      ));
      expect(parseAppLink(Uri.parse('${prefix}mac/$id')), (
        route: 'mac',
        token: id,
      ));
      for (final bad in [
        'mac/bad',
        'davet/a1',
        'davet/abcdefgh/extra',
        'other/abcdefgh',
      ]) {
        expect(parseAppLink(Uri.parse('$prefix$bad')), isNull);
      }
    }
    expect(
      parseAppLink(Uri.parse('https://unrelated.invalid/davet/abcdefgh')),
      isNull,
    );
  });

  testWidgets('Browser sign-in accepts Enter and pre-fills a group link', (
    tester,
  ) async {
    setViewport(tester, const Size(1366, 768));
    await tester.pumpWidget(
      MaterialApp(theme: abonmanTheme(Brightness.dark), home: const AuthPage()),
    );
    await tester.enterText(find.byType(TextField).last, 'example');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(
      find.text('Kullanıcı adı veya e-posta adresini gir.'),
      findsOneWidget,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: abonmanTheme(Brightness.dark),
        home: const AuthPage(key: ValueKey('invite'), invite: 'A1B2C3D4'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('A1B2C3D4'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Widescreen and phone layouts use the same four destinations', (
    tester,
  ) async {
    var tab = 0;
    for (final width in [1280.0, 900.0, 899.0, 390.0]) {
      setViewport(tester, Size(width, 800));
      await tester.pumpWidget(
        MaterialApp(
          theme: abonmanTheme(Brightness.dark),
          home: AppNavigation(
            index: 0,
            onSelect: (i) => tab = i,
            content: const Text('Home'),
          ),
        ),
      );
      await tester.pump();
      expect(
        MediaQuery.sizeOf(tester.element(find.byType(AppNavigation))).width,
        width,
      );
      expect(
        find.byType(TabStrip),
        kIsWeb && width >= 900 ? findsNothing : findsOneWidget,
      );
      for (final (name, _) in TabStrip.tabs) {
        expect(find.text(name), findsWidgets);
      }
      await tester.tap(find.text('Kadro'));
      expect(tab, 1);
      tab = 0;
      expect(tester.takeException(), isNull);
    }
  });
}
