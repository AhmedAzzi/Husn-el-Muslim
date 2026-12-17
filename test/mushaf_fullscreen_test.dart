import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:small_husn_muslim/core/services/shared_prefs_cache.dart';
import 'package:small_husn_muslim/core/widgets/husn_app_bar.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/mushaf_data_controller.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/mushaf_settings_controller.dart';
import 'package:small_husn_muslim/features/mushaf/data/models.dart';
import 'package:small_husn_muslim/features/mushaf/data/repository.dart';
import 'package:small_husn_muslim/features/mushaf/presentation/reader_page.dart';
import 'package:small_husn_muslim/features/mushaf/presentation/reader_sheets.dart';

// Ported from quran_app `fullscreen_toggle_test.dart` (Riverpod → GetX).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late QuranRepository repo;
  late Map<String, PageBoxes> boxMap;

  setUpAll(() async {
    final raw = await File('assets/mushafs/warsh/data/quran_db.json')
        .readAsString();
    repo = QuranRepository.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    final braw = await File('assets/mushafs/warsh/data/page_boxes.json')
        .readAsString();
    final j = jsonDecode(braw) as Map<String, dynamic>;
    boxMap = {
      for (final e in (j['pages'] as Map).entries)
        '${e.key}':
            PageBoxes.fromJson((e.value as Map).cast<String, dynamic>())
    };
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    SharedPrefsCache.init(await SharedPreferences.getInstance());
    // Beta notice is covered by mushaf_beta_dialog_test; keep it out
    // of this flow (it would cover the app bar under test).
    await SharedPrefsCache.instance.setBool(kMushafBetaNoticeKey, true);
    initMushafControllers();
    final data = Get.find<MushafDataController>();
    // Seed ONLY page 020 (mirrors the source provider override), so the
    // reader shows one leaf and fixed tap coordinates stay exact.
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

  /// Full-screen is a per-session reader action on the app bar (the
  /// reader drawer was removed; its settings live in Quran settings).
  Future<void> enterFullscreen(WidgetTester tester) async {
    expect(find.byType(HusnAppBar), findsOneWidget);
    await tester.tap(find.byTooltip('ملء الشاشة'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('appbar fullscreen button toggles fullscreen mode',
      (tester) async {
    await pumpReader(tester);

    await enterFullscreen(tester);

    expect(find.byType(HusnAppBar), findsNothing);
    expect(find.byIcon(Icons.fullscreen_exit), findsOneWidget);

    await tester.tap(find.byIcon(Icons.fullscreen_exit));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(HusnAppBar), findsOneWidget);
    expect(find.byIcon(Icons.menu), findsOneWidget);

    // Leave test env with system UI restored (best-effort, unawaited:
    // the platform channel never answers inside widget-test fake async
    // and awaiting it hangs the runner).
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  });

  testWidgets('exit button auto-hides then reappears on touch',
      (tester) async {
    await pumpReader(tester);

    // Entering reveals the button immediately.
    await enterFullscreen(tester);
    expect(find.byIcon(Icons.fullscreen_exit), findsOneWidget);

    // It auto-hides after a few seconds.
    await tester.pump(const Duration(seconds: 4));
    expect(find.byIcon(Icons.fullscreen_exit), findsNothing);

    // A finger on the screen (press, not a perfect still tap) brings
    // it back. The press may land on a word box and open its sheet on
    // top; close that first, the button waits underneath.
    await tester.tapAt(const Offset(20, 200));
    await tester.pump();
    if (find.byType(Dialog).evaluate().isNotEmpty) {
      await tester.tap(find.byIcon(Icons.close));
      await tester.pump();
    }
    expect(find.byIcon(Icons.fullscreen_exit), findsOneWidget);

    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  });
}
