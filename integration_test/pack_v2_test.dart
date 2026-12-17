import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:small_husn_muslim/core/services/shared_prefs_cache.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/edition_pack_controller.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/mushaf_data_controller.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/mushaf_settings_controller.dart';
import 'package:small_husn_muslim/features/mushaf/data/edition.dart';
import 'package:small_husn_muslim/features/mushaf/data/edition_packs.dart';
import 'package:small_husn_muslim/features/mushaf/data/quran_store.dart';

// Packs activation check on a real device: drives the production
// download → native extract → readiness gate → SQLite open path for
// all three on-demand editions (live seg-tool packs URLs, real network).
// Heavy (~230 MB downloads): run on demand, not per commit.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final prefs = await SharedPreferences.getInstance();
    SharedPrefsCache.init(prefs);
    initMushafControllers();
  });

  for (final ed in MushafEdition.values) {
    testWidgets('${ed.id} downloads, extracts and opens (v2)',
        (tester) async {
      await tester.pumpWidget(const SizedBox());
      expect(ed.packZipUrl, contains('quran-seg-tool'));

      final packs = Get.find<EditionPackController>();
      final data = Get.find<MushafDataController>();
      // Wait for pack-dir init (async; production UI observes it over
      // frames before any download can start).
      for (var i = 0;
          i < 200 && packs.stateFor(ed).dirPath == null;
          i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(packs.stateFor(ed).dirPath, isNotNull);
      // Fresh download every run (no resume shortcut).
      await packs.delete(ed);
      expect(packs.stateFor(ed).status, PackStatus.notDownloaded);

      unawaited(packs.download(ed));
      final deadline =
          DateTime.now().add(const Duration(minutes: 15));
      PackStatus status() => packs.stateFor(ed).status;
      while (status() != PackStatus.ready &&
          DateTime.now().isBefore(deadline)) {
        await tester.pump(const Duration(seconds: 2));
        final st = packs.stateFor(ed);
        if (st.error != null) {
          fail('download failed for ${ed.id}: ${st.error}');
        }
      }
      expect(status(), PackStatus.ready, reason: '${ed.id} pack ready');

      final store = await data.storeFor(ed);
      expect(store, isA<PagedQuranStore>());
      expect(store.pages.length, 604);
      // Point the settings at this edition so windowing follows it.
      Get.find<MushafSettingsController>().edition.value = ed;
      await data.loadStore(ed);
      final first = store.pages.first;
      await (store as PagedQuranStore).ensureWindow([first]);
      final ayahs = store.ayahsOfPage(first);
      expect(ayahs, isNotEmpty);
      final wk = store.wordsOfAyah(ayahs.first).first;
      expect(store.wordOf(wk)?.text, isNotEmpty);
    }, timeout: const Timeout(Duration(minutes: 18)));
  }
}
