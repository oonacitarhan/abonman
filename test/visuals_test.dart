import 'package:abonman/core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

Widget host(Widget child, Brightness brightness, {double textScale = 1}) =>
    MaterialApp(
      theme: abonmanTheme(brightness),
      builder: (context, app) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          disableAnimations: true,
        ),
        child: app!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: SizedBox(width: 320, child: child),
        ),
      ),
    );

void main() {
  setUpAll(() => initializeDateFormatting('tr_TR'));
  for (final brightness in Brightness.values) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('Visual primitives lay out in $brightness at ${scale}x', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(400, 1200);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          host(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DateBlock(DateTime.utc(2032, 12, 15, 18, 30)),
                const KitVersus(
                  nameA: 'Beyaz',
                  nameB: 'Siyah',
                  colorA: '#F2F6F3',
                  colorB: '#1C2420',
                  scoreA: 6,
                  scoreB: 5,
                  large: true,
                ),
                const KitVersus(
                  nameA: 'Kırmızı takım',
                  nameB: 'Mavi takım',
                  colorA: '#DC2626',
                  colorB: '#2563EB',
                  compact: true,
                ),
                const FillRing(
                  value: .8,
                  semanticLabel: 'Kadro doluluğu: 14 kişiden 11 kişi',
                ),
                const RecordBar(wins: 5, draws: 2, losses: 4),
                const ValueMeter(7, max: 10),
                const RatingSparkline([7.1, 7.8, 8.4]),
                const PositionTag('KL'),
                const PositionTag('FOR', primary: false),
                const NumberPlate('#17'),
                const KitAvatar('Emre Kaya', kit: '#F2F6F3', size: 44),
                const SkillRadar(
                  [4.5, 5, 4.2, 3.8, 4.7],
                  ['Hız', 'Şut', 'Pas', 'Defans', 'Fizik'],
                ),
                const Fact(LucideIcons.clock, '21:30'),
              ],
            ),
            brightness,
            textScale: scale,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('ARA'), findsOneWidget);
        expect(find.text('6'), findsOneWidget);
        expect(
          find.bySemanticsLabel('Kadro doluluğu: 14 kişiden 11 kişi'),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel('5 galibiyet, 2 beraberlik, 4 mağlubiyet'),
          findsOneWidget,
        );
      });
    }
  }

  testWidgets('RecordBar without matches shows an empty track', (tester) async {
    await tester.pumpWidget(
      host(const RecordBar(wins: 0, draws: 0, losses: 0), Brightness.dark),
    );
    expect(tester.takeException(), isNull);
  });
}
