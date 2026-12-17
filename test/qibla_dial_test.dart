import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:small_husn_muslim/features/qibla/presentation/qibla_dial.dart';

// The dial is a pure widget (heading/bearing in, compass out) so it can be
// tested without GPS or sensor hardware.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Widget dial({
    double? heading,
    double? bearing,
    double? turn,
    bool aligned = false,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: QiblaDial(
          headingDeg: heading,
          bearingDeg: bearing,
          turnDeg: turn,
          aligned: aligned,
          northLabel: 'ش',
          isDark: false,
        ),
      ),
    );
  }

  testWidgets('dial shows live heading and turn arrow', (tester) async {
    await tester.pumpWidget(
      dial(heading: 140, bearing: 136, turn: -4),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('140°'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_upward_rounded), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_rounded), findsNothing);
  });

  testWidgets('aligned dial shows check instead of arrow', (tester) async {
    await tester.pumpWidget(
      dial(heading: 136, bearing: 136, turn: 0, aligned: true),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
    expect(find.byIcon(Icons.arrow_upward_rounded), findsNothing);
  });

  testWidgets('null heading renders placeholder without crashing',
      (tester) async {
    await tester.pumpWidget(dial());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('…'), findsOneWidget);
  });
}
