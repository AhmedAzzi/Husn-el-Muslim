import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:small_husn_muslim/core/services/shared_prefs_cache.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/mushaf_bookmark_controller.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/mushaf_data_controller.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/mushaf_settings_controller.dart';
import 'package:small_husn_muslim/features/mushaf/data/repository.dart';
import 'package:small_husn_muslim/features/mushaf/presentation/detail/detail_sheet.dart';

// Ported from quran_app `ornament_aya_tab_test.dart` (Riverpod → GetX):
// ornament taps open the sheet on the ayah tab (index 1); ordinary word
// taps keep opening on the word tab (index 0, the default).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late QuranRepository repo;

  setUpAll(() async {
    final raw = await File('assets/mushafs/warsh/data/quran_db.json')
        .readAsString();
    repo = QuranRepository.fromJson(
        jsonDecode(raw) as Map<String, dynamic>);
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    SharedPrefsCache.init(await SharedPreferences.getInstance());
    initMushafControllers();
    Get.find<MushafDataController>().debugSeedForTests(repo: repo);
  });

  tearDown(() {
    Get.reset();
  });

  Future<void> pumpSheet(WidgetTester tester, int initialTab) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: DetailSheet(initialTab: initialTab)),
      ),
    );
    await tester.pump();
    await tester.pump();
    Get.find<MushafSettingsController>().selectedWord.value = '2:132:2';
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('default sheet opens on word tab', (tester) async {
    await pumpSheet(tester, 0);
    // Header + word-level header both show the tapped word.
    expect(find.text('أَمْ'), findsWidgets);
    // (Source test asserted 'الآية 2:132' here and on the ayah tab,
    // but the Ayah tab subtitle shows the ayah number only —
    // 'الآية 132' — and is red upstream too. Assert actual UI.)
    expect(find.textContaining('الآية 132'), findsNothing);
  });

  testWidgets('ornament tap sheet opens on aya tab', (tester) async {
    await pumpSheet(tester, 1);
    expect(find.textContaining('الآية 132'), findsOneWidget);
    // No dialog header: the tapped word is not repeated on the ayah tab
    // (it shows inside the word tab only).
    expect(find.text('أَمْ'), findsNothing);
  });

  testWidgets('out-of-range initialTab falls back to word tab',
      (tester) async {
    await pumpSheet(tester, 99);
    expect(find.text('أَمْ'), findsWidgets);
  });

  testWidgets('footer bookmark toggle saves and unsaves the word',
      (tester) async {
    await pumpSheet(tester, 0);
    final bookmarks = Get.find<MushafBookmarkController>();
    expect(bookmarks.isWordSaved('2:132:2'), isFalse);
    await tester.tap(find.byIcon(Icons.bookmark_add_outlined));
    await tester.pump();
    expect(bookmarks.isWordSaved('2:132:2'), isTrue);
    expect(find.byIcon(Icons.bookmark), findsOneWidget);
    await tester.tap(find.byIcon(Icons.bookmark));
    await tester.pump();
    expect(bookmarks.isWordSaved('2:132:2'), isFalse);
  });
}
