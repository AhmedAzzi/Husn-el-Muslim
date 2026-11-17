import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;

import '../data/edition.dart';
import '../data/edition_packs.dart';
import '../data/light_index.dart';
import '../data/markers.dart';
import '../data/models.dart';
import '../data/mushaf_db.dart';
import '../data/mushaf_db_schema.dart';
import '../data/quran_store.dart';
import '../data/repository.dart';
import 'mushaf_settings_controller.dart';

/// Edition data loading, ported from quran_app's Riverpod
/// `dbFamily`/`dbProvider`, `boxesFamily`/`boxesProvider`,
/// `markersFamily`/`markersProvider` and `timingsFamily`/
/// `warshTimingsProvider`.
///
/// Staged for instant open, per edition (mirroring the reference
/// image-line readers that paint pages with zero database reads):
///
/// * Page images paint immediately from a generated `001..604` list —
///   no JSON parsed before first paint.
/// * Tap boxes land next (~10 MB asset, off-thread parse): pages become
///   tappable. The word-data store kicks off in parallel.
/// * Markers + the light ayah index follow (sync taps, search, surah
///   jumps — main.dart usually warms both at startup already).
/// * Reciter timings load lazily on first audio use, never at startup.
/// * The word-data store ([store]) follows: a SQLite window over
///   `quran.db` ([PagedQuranStore]) when the downloaded pack file is
///   available, else the legacy full-JSON parse ([MemoryQuranStore]). Either way the UI reads one
///   [QuranStore] contract, so reopening never re-parses in-session.
///   Windows hold narrow word shells (no payload decode while
///   swiping); full word rows land on detail open.
///
/// Reactive snapshots (`store`, `boxes`, `timings`, `loading`, errors)
/// always describe the currently selected edition.
class MushafDataController extends GetxController {
  final _memCache = <MushafEdition, QuranRepository>{};
  final _storeCache = <MushafEdition, QuranStore>{};
  final _boxesCache = <MushafEdition, Map<String, PageBoxes>>{};
  final _markersCache = <MushafEdition, Map<String, List<AyahMarker>>>{};
  final _timingsCache = <MushafEdition, Map<String, Map<String, double>>>{};
  final _lightCache = <MushafEdition, MushafLightIndex>{};
  final _inFlight = <String, Future<void>>{};
  bool _watchingPage = false;
  static bool _ffiReady = false;

  /// Current edition snapshots for `Obx` UIs.
  final store = Rxn<QuranStore>();
  final storeError = RxnString();
  final loading = false.obs;

  /// True while a word-detail window is being pulled in (arrow-walk or
  /// early tap): detail sheets show progress instead of stale content.
  final windowLoading = false.obs;

  /// Bumps every time the published store's window changes so `Obx`
  /// readers rebuild (spinner → content).
  final storeVersion = 0.obs;

  /// Fast-path error (boxes/markers/timings/light index). Shown with a
  /// retry affordance while the reader has no pages at all.
  final boxesError = RxnString();

  final boxes = RxMap<String, PageBoxes>({});
  final timings = RxMap<String, Map<String, double>>({});
  final lightIndex = Rxn<MushafLightIndex>();

  /// True once the fast path landed: the reader can paint pages.
  bool get isReaderReady => boxes.isNotEmpty;

  MushafEdition get _current {
    try {
      if (Get.isRegistered<MushafSettingsController>()) {
        return Get.find<MushafSettingsController>().edition.value;
      }
    } catch (_) {}
    return MushafEdition.warshAzraq;
  }

  /// Starts loading the current edition unless its data is already
  /// present (or a load is in flight). Safe to call from `initState`.
  /// Paints page images instantly from the generated fallback list,
  /// then streams boxes → markers/light → word store in the background
  /// (the store self-kicks once boxes land). Timings stay lazy for
  /// audio. There is intentionally no auto-load in `onInit`: the
  /// reader page starts it on first visit, so widget tests that seed
  /// data never race a background load.
  void ensureLoaded() {
    final ed = _current;
    var started = false;
    // NB: the gate is the boxes map itself, NOT page availability —
    // fallback pages paint with zero data parsed, so gating on pages
    // would skip the boxes load entirely and leave nothing tappable.
    if (boxes.isEmpty && !_inFlight.containsKey('fast:${ed.id}')) {
      started = true;
      ensureFastLoaded();
    }
    if (!started) _syncLoading();
  }

  /// Fast path only: boxes first (tappable pages), then markers and
  /// the light ayah index. Publishes progressively; safe to await
  /// before first paint (first paint needs none of it). Reciter
  /// timings stay out — see [ensureTimings].
  Future<void> ensureFastLoaded() => loadFast(_current);

  /// Word-data store only (SQLite window preferred, JSON fallback).
  /// The reader stays interactive while it loads.
  Future<void> ensureStoreLoaded() => loadStore(_current);

  /// Legacy full-database loader (downloaded pack wins, else bundle,
  /// parsed off the UI thread). Kept for the v1 JSON-pack fallback and
  /// for khatma-overlay bridges; the reader prefers [storeFor].
  Future<QuranRepository> dbFor(MushafEdition ed) async {
    final hit = _memCache[ed];
    if (hit != null) return hit;
    final repo = await loadRepository(ed);
    _memCache[ed] = repo;
    return repo;
  }

  Future<QuranStore> storeFor(MushafEdition ed) async {
    final hit = _storeCache[ed];
    if (hit != null) return hit;
    final file = await _dbFileFor(ed);
    if (file != null) {
      final mdb = await _openDbFile(file);
      try {
        final paged = PagedQuranStore(mdb);
        await paged.open();
        _storeCache[ed] = paged;
        return paged;
      } catch (_) {
        try {
          await mdb.close();
        } catch (_) {}
      }
    }
    final mem = MemoryQuranStore(await dbFor(ed));
    _storeCache[ed] = mem;
    return mem;
  }

  /// SQLite file for [ed]: the downloaded pack file (v2 packs) first,
  /// then a best-effort bundled-asset copy (dev/test assets or a legacy
  /// APK that still shipped them). Null when neither exists — callers
  /// fall back to the JSON database.
  Future<File?> _dbFileFor(MushafEdition ed) async {
    try {
      final dir = await packDirFor(ed);
      final f = dir == null ? null : File('${dir.path}/data/quran.db');
      if (f != null && await f.exists() && await f.length() > 0) {
        return f;
      }
    } catch (_) {}
    return _ensureBundledDbCopy(ed);
  }

  Future<File?> _ensureBundledDbCopy(MushafEdition ed) async {
    try {
      final docs = await getApplicationDocumentsDirectory();
      final dir = Directory('${docs.path}/mushaf_db');
      await dir.create(recursive: true);
      final f = File('${dir.path}/${ed.id}_quran_v$kMushafDbVersion.db');
      if (await f.exists() && await f.length() > 0) return f;
      try {
        final data =
            await rootBundle.load('assets/mushafs/${ed.id}/data/quran.db');
        await f.writeAsBytes(data.buffer.asUint8List(), flush: true);
      } catch (_) {
        // Dev/test checkout: source db on disk but not bundled.
        final src = File('assets/mushafs/${ed.id}/data/quran.db');
        if (!await src.exists()) return null;
        await src.copy(f.path);
      }
      // Best-effort cleanup of older-version copies.
      try {
        await for (final e in dir.list()) {
          if (e is File &&
              e.path != f.path &&
              e.path.contains('${ed.id}_quran_v')) {
            await e.delete();
          }
        }
      } catch (_) {}
      return f;
    } catch (_) {
      return null;
    }
  }

  Future<MushafDb> _openDbFile(File f) async {
    if (!kIsWeb && (Platform.isWindows || Platform.isLinux)) {
      if (!_ffiReady) {
        ffi.sqfliteFfiInit();
        _ffiReady = true;
      }
      return MushafDb.openFile(f.path,
          readOnly: true, factory: ffi.databaseFactoryFfi);
    }
    return MushafDb.openFile(f.path,
        readOnly: true, factory: sqflite.databaseFactory);
  }

  /// Reciter timings, loaded lazily on first audio use (the ~1 MB
  /// table never blocks reader startup). Concurrent callers share one
  /// in-flight load; already-loaded editions resolve synchronously.
  Future<void> ensureTimings([MushafEdition? ed]) {
    final target = ed ?? _current;
    if (_timingsCache.containsKey(target)) return Future.value();
    final existing = _inFlight['timings:${target.id}'];
    if (existing != null) return existing;
    final fut = _loadTimings(target);
    _inFlight['timings:${target.id}'] = fut;
    fut.whenComplete(() {
      _inFlight.remove('timings:${target.id}');
    });
    return fut;
  }

  Future<void> _loadTimings(MushafEdition ed) async {
    try {
      final map = await timingsFor(ed);
      if (ed != _current) return;
      timings.assignAll(map);
    } catch (_) {
      // Audio degrades to untimed queues; the sheet retries on reopen.
    }
  }

  Future<Map<String, PageBoxes>> boxesFor(MushafEdition ed) async {
    final hit = _boxesCache[ed];
    if (hit != null) return hit;
    final map = await loadBoxes(ed);
    _boxesCache[ed] = map;
    return map;
  }

  Future<Map<String, List<AyahMarker>>> markersFor(MushafEdition ed) async {
    final hit = _markersCache[ed];
    if (hit != null) return hit;
    final map = await loadMarkers(ed);
    _markersCache[ed] = map;
    return map;
  }

  Future<Map<String, Map<String, double>>> timingsFor(
      MushafEdition ed) async {
    final hit = _timingsCache[ed];
    if (hit != null) return hit;
    final map = await loadTimings(ed);
    _timingsCache[ed] = map;
    return map;
  }

  Future<MushafLightIndex?> lightIndexFor(MushafEdition ed) async {
    final hit = _lightCache[ed];
    if (hit != null) return hit;
    final idx = await loadLightIndex(ed);
    if (idx != null) _lightCache[ed] = idx;
    return idx;
  }

  /// Page ids for [ed] from the cheapest ready source: published boxes,
  /// then the light index, then the published store, then the generated
  /// fallback (`001..604` — every edition ships 604 pages with
  /// deterministic file names, so images paint with zero JSON parsed).
  List<String> pageListFor(MushafEdition ed) {
    if (boxes.isNotEmpty) {
      return boxes.keys.toList()..sort();
    }
    final idx = lightIndex.value;
    if (idx != null && idx.pages.isNotEmpty) return idx.pages;
    final st = store.value;
    if (st != null) return st.pages;
    return fallbackPages(ed) ?? const [];
  }

  /// Deterministic page list: every edition ships 604 pages with
  /// deterministic file names (`001` … `604`). Images resolve per-tier
  /// (HD → downloaded pack → best-effort bundled asset → download
  /// prompt), so the list itself needs no I/O or readiness gate.
  List<String>? fallbackPages(MushafEdition ed) {
    return List.generate(
      kPackPageCount,
      (i) => '${i + 1}'.padLeft(3, '0'),
    );
  }

  /// Deterministic bundled-style image asset path for [page]
  /// (`assets/mushafs/<id>/pages/007.jpg`) — the same layout packs use
  /// on disk, so pack overrides resolve from the basename.
  String fallbackImageAsset(MushafEdition ed, String page) =>
      'assets/mushafs/${ed.id}/pages/${page.padLeft(3, '0')}.jpg';

  /// Loads every dataset for [ed] and publishes the snapshots.
  /// Concurrent callers share one in-flight load. Publishes the fast
  /// path first so the reader paints before word data lands.
  Future<void> loadEdition(MushafEdition ed) {
    final existing = _inFlight['all:${ed.id}'];
    if (existing != null) return existing;
    final fut = _loadEdition(ed);
    _inFlight['all:${ed.id}'] = fut;
    fut.whenComplete(() {
      _inFlight.remove('all:${ed.id}');
    });
    return fut;
  }

  /// Fast path loader with its own in-flight key.
  Future<void> loadFast(MushafEdition ed) {
    final existing = _inFlight['fast:${ed.id}'];
    if (existing != null) return existing;
    final fut = _loadFast(ed);
    _inFlight['fast:${ed.id}'] = fut;
    fut.whenComplete(() {
      _inFlight.remove('fast:${ed.id}');
    });
    return fut;
  }

  /// Word-data store loader with its own in-flight key.
  Future<void> loadStore(MushafEdition ed) {
    if (_storeCache.containsKey(ed)) {
      return _publishCachedStore(ed);
    }
    final existing = _inFlight['store:${ed.id}'];
    if (existing != null) return existing;
    final fut = _loadStore(ed);
    _inFlight['store:${ed.id}'] = fut;
    fut.whenComplete(() {
      _inFlight.remove('store:${ed.id}');
    });
    return fut;
  }

  Future<void> _publishCachedStore(MushafEdition ed) async {
    if (ed != _current) return;
    store.value = _storeCache[ed];
    storeVersion.value++;
    storeError.value = null;
    _watchPage();
    await _windowForCurrent(store.value!);
    storeVersion.value++;
    _syncLoading();
  }

  Future<void> _loadEdition(MushafEdition ed) async {
    await loadFast(ed);
    await loadStore(ed);
  }

  Future<void> _loadFast(MushafEdition ed) async {
    final isCurrent = ed == _current;
    if (isCurrent) {
      // Full-screen spinner only when no page can paint yet
      // (no boxes and no fallback pages): fallback page images paint
      // instantly, so boxes streaming in stays silent.
      if (boxes.isEmpty && pageListFor(ed).isEmpty) {
        loading.value = true;
      }
      boxesError.value = null;
    }
    try {
      // Stage 1 — tap boxes first and publish immediately: pages become
      // tappable while markers/light still parse. The word store kicks
      // off in parallel (it no longer blocks on the 6 MB boxes parse).
      final boxMap = await boxesFor(ed);
      if (ed == _current) {
        boxes.assignAll(boxMap);
        _syncLoading();
      }
      unawaited(loadStore(ed));
      // Stage 2 — markers + light index (sync taps, search, surah jumps;
      // usually already warmed at app startup by main.dart).
      final results = await Future.wait([
        markersFor(ed),
        lightIndexFor(ed),
      ]);
      if (ed != _current) return;
      final idx = results[1] as MushafLightIndex?;
      if (idx != null) lightIndex.value = idx;
      boxesError.value = null;
    } catch (e) {
      if (ed != _current) return;
      if (boxes.isEmpty) boxesError.value = e.toString();
    } finally {
      if (ed == _current) _syncLoading();
    }
  }

  Future<void> _loadStore(MushafEdition ed) async {
    final isCurrent = ed == _current;
    if (isCurrent) {
      loading.value = true;
      storeError.value = null;
    }
    try {
      final st = await storeFor(ed);
      if (ed != _current) return;
      store.value = st;
      storeVersion.value++;
      storeError.value = null;
      _watchPage();
      await _windowForCurrent(st);
      storeVersion.value++;
    } catch (e) {
      if (ed != _current) return;
      store.value = null;
      storeError.value = e.toString();
    } finally {
      if (ed == _current) _syncLoading();
    }
  }

  /// Preloads payload windows around the visible page so taps resolve
  /// synchronously (silent: pages render from boxes either way).
  Future<void> _windowForCurrent(QuranStore st) async {
    if (st is! PagedQuranStore) return;
    final ed = _current;
    final list = pageListFor(ed);
    if (list.isEmpty) return;
    String? cur;
    try {
      cur = Get.find<MushafSettingsController>().currentPage.value;
    } catch (_) {}
    final idx = cur == null ? 0 : list.indexOf(cur);
    final center = idx < 0 ? 0 : idx;
    final window = <String>{
      if (center - 1 >= 0) list[center - 1],
      list[center],
      if (center + 1 < list.length) list[center + 1],
    };
    try {
      await st.ensureWindow(window);
    } catch (_) {}
  }

  void _watchPage() {
    if (_watchingPage) return;
    try {
      final settings = Get.find<MushafSettingsController>();
      _watchingPage = true;
      ever<String?>(settings.currentPage, (page) async {
        final st = store.value;
        if (st is! PagedQuranStore || page == null || page.isEmpty) {
          return;
        }
        final list = pageListFor(_current);
        final i = list.indexOf(page);
        final window = <String>{
          page,
          if (i > 0) list[i - 1],
          if (i >= 0 && i + 1 < list.length) list[i + 1],
        };
        try {
          await st.ensureWindow(window);
        } catch (_) {}
        storeVersion.value++;
      });
    } catch (_) {
      _watchingPage = false;
    }
  }

  /// Ensures the tapped/arrow-walked word is sheet-ready: its page
  /// window (shells) plus its full payload row (meanings, sarf, irab).
  /// [windowLoading] covers the gap for detail sheets, which gate on
  /// `isWordReady`. Silent no-op once the full row is cached.
  Future<void> ensureWordVisible(String wordKey) async {
    final st = store.value;
    if (st is! PagedQuranStore) return;
    if (st.isWordReady(wordKey)) return;
    windowLoading.value = true;
    try {
      await st.ensureWord(wordKey);
      await st.ensureDetail(wordKey);
    } catch (_) {
    } finally {
      windowLoading.value = false;
      storeVersion.value++;
    }
  }

  /// Ensures every ayah row on [page] is cached (page-translation tab).
  /// Full rows already land with the window; this only refills rows
  /// lost to eviction. Bumps [storeVersion] when anything arrived.
  Future<void> ensurePageDetail(String page) async {
    final st = store.value;
    if (st is! PagedQuranStore || page.isEmpty) return;
    try {
      if (await st.ensurePageDetail(page)) storeVersion.value++;
    } catch (_) {}
  }

  /// Ensures one ayah's word-key list is cached (arrow-walk across a
  /// window edge). Bumps [storeVersion] so footer arrows enable.
  Future<void> ensureAyahWords(String ayahKey) async {
    final st = store.value;
    if (st is! PagedQuranStore || ayahKey.isEmpty) return;
    try {
      if (await st.ensureAyahWords(ayahKey)) storeVersion.value++;
    } catch (_) {}
  }

  /// Ensures the word-key lists around [wordKey]'s ayah are cached so
  /// cross-ayah footer arrows resolve. Bumps [storeVersion] on arrival.
  Future<void> ensureNeighborsOf(String wordKey) async {
    final st = store.value;
    if (st is! PagedQuranStore || wordKey.isEmpty) return;
    try {
      if (await st.ensureNeighbors(wordKey)) storeVersion.value++;
    } catch (_) {}
  }

  void _syncLoading() {
    final ed = _current;
    loading.value = _inFlight.containsKey('fast:${ed.id}') ||
        _inFlight.containsKey('store:${ed.id}') ||
        _inFlight.containsKey('all:${ed.id}');
  }

  /// Reciter timing rows for the current edition, or null while loading.
  Map<String, double>? timingsForReciter(String timesKey) =>
      timings[timesKey];

  /// Test hook: pre-seed the current edition's snapshots synchronously so
  /// widget tests render a stable tree from the first pump (instead of
  /// racing a background load). The background load still completes and
  /// publishes equivalent data.
  @visibleForTesting
  void debugSeedForTests({
    QuranRepository? repo,
    Map<String, PageBoxes>? boxesMap,
    MushafLightIndex? index,
  }) {
    final ed = _current;
    if (repo != null) {
      final mem = MemoryQuranStore(repo);
      _memCache[ed] = repo;
      _storeCache[ed] = mem;
      store.value = mem;
    }
    if (boxesMap != null) {
      _boxesCache[ed] = boxesMap;
      boxes.assignAll(boxesMap);
    }
    if (index != null) {
      _lightCache[ed] = index;
      lightIndex.value = index;
    }
    storeError.value = null;
    boxesError.value = null;
    loading.value = false;
  }

  /// Test hook: publish a ready-made store (e.g. a paged store over a
  /// fixture database) without file I/O.
  @visibleForTesting
  void debugSeedStore(QuranStore store) {
    _storeCache[_current] = store;
    this.store.value = store;
    storeVersion.value++;
    storeError.value = null;
    loading.value = false;
  }

  static MushafDataController get to => Get.find<MushafDataController>();
}
