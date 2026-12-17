import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:small_husn_muslim/core/widgets/app_sheets.dart';

// AppSheets.show draws its own handle pill, so the theme's drag handle
// must stay off (showDragHandle: false) — otherwise two handles stack
// above sheets like the prayer-source picker (reported in مصدر المواقيت).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => Get.reset());

  testWidgets('AppSheets.show draws exactly one drag handle', (tester) async {
    await tester.pumpWidget(
      GetMaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => AppSheets.show(
                  context,
                  title: 'title',
                  subtitle: 'subtitle',
                  child: const Text('option'),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // The sheet content renders and its only drag handle sits inside it.
    expect(find.text('option'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('sheet_drag_handle')),
      findsOneWidget,
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
