import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:small_husn_muslim/core/navigation/main_destinations.dart';
import 'package:small_husn_muslim/core/navigation/main_nav_controller.dart';
import 'package:small_husn_muslim/core/services/shared_prefs_cache.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/mushaf_data_controller.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/mushaf_settings_controller.dart';
import 'package:small_husn_muslim/features/mushaf/data/models.dart';
import 'package:small_husn_muslim/features/mushaf/data/repository.dart';
import 'package:small_husn_muslim/features/mushaf/presentation/reader_page.dart';
import 'package:small_husn_muslim/features/mushaf/presentation/reader_sheets.dart';

// One-time mushaf beta notice: shows on reader open until the user
// checks "don't show again" and confirms.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late QuranRepository repo;
  late Map<String, PageBoxes> boxMap;

  setUpAll(() async {
    final raw = await File('assets/mushafs/warsh/data/quran_db.json')
        .readAsString();
    repo =
        QuranRepository.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    final braw = await File('assets/mushafs/warsh/data/page_boxes.json')
        .readAsString();
    final j = jsonDecode(braw) as Map<String, dynamic>;
    boxMap = {
      for (final e in (j['pages'] as Map).entries)
        '${e.key}': PageBoxes.fromJson(
            (e.value as Map).cast<String, dynamic>())
    };
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    SharedPrefsCache.init(await SharedPreferences.getInstance());
    initMushafControllers();
    final data = Get.find<MushafDataController>();
    data.debugSeedForTests(repo: repo, boxesMap: {'020': boxMap['020']!});
    Get.find<MushafSettingsController>().currentPage.value = '020';
  });

  tearDown(() {
    Get.reset();
  });

  Future<void> pumpReader(WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: ReaderPage()),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('beta dialog shows on first open', (tester) async {
    await pumpReader(tester);

    expect(find.text('نسخة تجريبية'), findsOneWidget);
    expect(find.text('عدم الإظهار مرة أخرى'), findsOneWidget);
    expect(find.text('فهمت'), findsOneWidget);

    // Close it: a leaked open dialog would trip the re-entrancy guard
    // for every later test in this file.
    await tester.tap(find.text('فهمت'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('نسخة تجريبية'), findsNothing);
  });

  testWidgets('plain OK closes but does not persist', (tester) async {
    await pumpReader(tester);
    expect(find.text('نسخة تجريبية'), findsOneWidget);

    await tester.tap(find.text('فهمت'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('نسخة تجريبية'), findsNothing);
    expect(
        SharedPrefsCache.instance.getBool(kMushafBetaNoticeKey) ?? false,
        isFalse);
  });

  testWidgets('checking the box persists and suppresses reopen',
      (tester) async {
    await pumpReader(tester);
    expect(find.text('نسخة تجريبية'), findsOneWidget);

    await tester.tap(find.byType(CheckboxListTile));
    await tester.pump();
    await tester.tap(find.text('فهمت'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('نسخة تجريبية'), findsNothing);
    expect(SharedPrefsCache.instance.getBool(kMushafBetaNoticeKey), isTrue);

    // Next reader open stays quiet.
    await pumpReader(tester);
    expect(find.text('نسخة تجريبية'), findsNothing);
  });

  testWidgets('same page reshows after a nav away-and-back until opt-out',
      (tester) async {
    Get.put(MainNavController());
    final nav = Get.find<MainNavController>();
    await pumpReader(tester);
    expect(find.text('نسخة تجريبية'), findsOneWidget);

    // Plain OK: gone for now, not persisted.
    await tester.tap(find.text('فهمت'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('نسخة تجريبية'), findsNothing);

    // Leaving and returning to the mushaf (same kept-alive page) shows
    // the notice again.
    nav.goTo(MainDestination.adhkar);
    await tester.pump();
    nav.goTo(MainDestination.quran);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('نسخة تجريبية'), findsOneWidget);

    // Close it so the guard doesn't leak into the next test.
    await tester.tap(find.text('فهمت'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('نسخة تجريبية'), findsNothing);
  });

  testWidgets('opt-out survives nav switches', (tester) async {
    Get.put(MainNavController());
    final nav = Get.find<MainNavController>();
    await pumpReader(tester);
    expect(find.text('نسخة تجريبية'), findsOneWidget);

    await tester.tap(find.byType(CheckboxListTile));
    await tester.pump();
    await tester.tap(find.text('فهمت'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('نسخة تجريبية'), findsNothing);

    nav.goTo(MainDestination.adhkar);
    await tester.pump();
    nav.goTo(MainDestination.quran);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('نسخة تجريبية'), findsNothing);
  });
}
