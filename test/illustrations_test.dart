import 'package:abonman/core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('every EmptyArt paints in ${brightness.name}', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: abonmanTheme(brightness),
          home: Scaffold(
            body: Wrap(
              children: [
                for (final art in EmptyArt.values) EmptyIllustration(art),
                const EmptyIllustration(EmptyArt.generic, size: 64),
              ],
            ),
          ),
        ),
      );
      expect(find.byType(EmptyIllustration), findsNWidgets(8));
      expect(tester.takeException(), isNull);
    });
  }
}
