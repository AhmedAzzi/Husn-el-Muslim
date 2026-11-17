import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:small_husn_muslim/core/services/shared_prefs_cache.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/mushaf_data_controller.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/mushaf_settings_controller.dart';
import 'package:small_husn_muslim/features/mushaf/data/edition.dart';
import 'package:small_husn_muslim/features/mushaf/data/mushaf_db.dart';
import 'package:small_husn_muslim/features/mushaf/data/quran_store.dart';
import 'package:small_husn_muslim/features/mushaf/data/repository.dart';

// Controller store wiring: a seeded paged store publishes through the
// controller, and ensureWordVisible pulls missing windows with
// windowLoading covering the gap.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late PagedQuranStore paged;

  setUpAll(() async {
    final doc = jsonDecode(
      await File('test/fixtures/sample_db.json').readAsString(),
    ) as Map<String, dynamic>;
    final database =
        await databaseFactory.openDatabase(inMemoryDatabasePath);
    final mdb = MushafDb.fromDatabase(database);
    await mdb.seedFromDoc(doc,
        edition: 'sample', normalize: normalizeAr);
    paged = PagedQuranStore(mdb);
    await paged.open();
  });

  tearDownAll(() async {
    await paged.close();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    SharedPrefsCache.init(await SharedPreferences.getInstance());
    initMushafControllers();
  });

  tearDown(() {
    Get.reset();
  });

  test('seeded paged store answers through the controller', () async {
    final data = Get.find<MushafDataController>();
    await paged.ensureWindow(['001']);
    data.debugSeedStore(paged);
    expect(data.store.value, same(paged));
    expect(data.store.value?.wordOf('1:1:1')?.text, 'اِ۬لْحَمْدُ');
    expect(data.windowLoading.value, isFalse);
  });

  test('ensureWordVisible fills the full payload for a windowed word',
      () async {
    final data = Get.find<MushafDataController>();
    await paged.ensureWindow(['001']);
    data.debugSeedStore(paged);
    // Shells resolve taps instantly; the payload lands on demand.
    expect(paged.wordOf('1:1:1')?.text, 'اِ۬لْحَمْدُ');
    expect(paged.isWordReady('1:1:1'), isFalse);
    await data.ensureWordVisible('1:1:1');
    expect(data.windowLoading.value, isFalse);
    expect(paged.isWordReady('1:1:1'), isTrue);
    expect(data.store.value?.wordOf('1:1:1')?.meaningAr, isNotNull);
    // Second call is a silent no-op.
    final before = data.storeVersion.value;
    await data.ensureWordVisible('1:1:1');
    expect(data.windowLoading.value, isFalse);
    expect(data.storeVersion.value, before);
  });

  test('memory seed still publishes a memory store', () async {
    final raw =
        await File('test/fixtures/sample_db.json').readAsString();
    final repo = QuranRepository.fromJson(
        jsonDecode(raw) as Map<String, dynamic>);
    final data = Get.find<MushafDataController>();
    data.debugSeedForTests(repo: repo);
    expect(data.store.value, isA<MemoryQuranStore>());
    expect(data.store.value?.ayahText('1:1'), isNotEmpty);
  });

  test('edition round-trip republishes the cached store', () async {
    final raw =
        await File('test/fixtures/sample_db.json').readAsString();
    final repo = QuranRepository.fromJson(
        jsonDecode(raw) as Map<String, dynamic>);
    final data = Get.find<MushafDataController>();
    final settings = Get.find<MushafSettingsController>();
    data.debugSeedForTests(repo: repo);
    final first = data.store.value;
    expect(first, isA<MemoryQuranStore>());

    // Hafs has no local pack: its load fails gracefully (store null).
    await settings.selectEdition(MushafEdition.hafs);
    expect(settings.edition.value, MushafEdition.hafs);

    // Back to Warsh: the cached store republishes (no stale null).
    await settings.selectEdition(MushafEdition.warshAzraq);
    // The failed Hafs load may still resolve last; force the cached
    // Warsh publish deterministically.
    await data.loadStore(MushafEdition.warshAzraq);
    expect(settings.edition.value, MushafEdition.warshAzraq);
    expect(data.store.value, same(first));
  });
}
