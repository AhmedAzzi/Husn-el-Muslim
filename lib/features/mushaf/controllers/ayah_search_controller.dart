import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

import '../../../../core/logic/quran_index.dart';
import '../data/edition.dart';
import '../data/light_index.dart';
import '../data/quran_store.dart';
import '../data/repository.dart';
import 'mushaf_data_controller.dart';
import 'mushaf_settings_controller.dart';

/// One ayah search hit.
class AyahSearchHit {
  const AyahSearchHit({
    required this.surah,
    required this.ayah,
    required this.text,
    required this.page,
  });

  final int surah;
  final int ayah;
  final String text;

  /// Edition page id ('020'); '' when unknown (tap disabled).
  final String page;
}

/// Corpus ayah: standard-numbered text plus the edition page to jump to.
class _CorpusAya {
  const _CorpusAya({
    required this.surah,
    required this.ayah,
    required this.text,
    required this.page,
  });

  final int surah;
  final int ayah;
  final String text;
  final String page;
}

/// Smart offline ayah search over the loaded edition database (no network).
///
/// Smart behaviors:
/// - Arabic-insensitive matching: tashkeel/tatweel/Quranic marks stripped,
///   alef forms, taa marbuta, hamza seats, kaf/yeh variants unified, bare
///   hamza dropped — on both sides, so typing without tashkeel just works.
/// - Uthmani-tolerant tiers: exact phrase → all-words AND → alef-insensitive
///   skeleton (رحمان finds الرحمن, ذالك finds ذلك) → weak-letter skeleton
///   (الصلاة finds الصلوة, السماوات finds السموات).
/// - Multi-word AND: every query word must appear (any order); exact phrase
///   matches rank first.
/// - Direct references: `2:255`, `2-255`, `٢:٢٥٥` jump straight to the ayah.
/// - Results carry their edition page for one-tap opening.
/// - `totalCount` holds the full match count even when the displayed list is
///   capped at [resultLimit].
class AyahSearchController extends GetxController {
  static const int resultLimit = 120;
  static const Duration debounce = Duration(milliseconds: 350);

  final query = ''.obs;
  final hits = <AyahSearchHit>[].obs;
  final isLoading = false.obs;
  final hasSearched = false.obs;
  final totalCount = 0.obs;

  QuranRepository? _corpusRepo;
  MushafEdition? _corpusEdition;
  bool _corpusFromLight = false;
  List<_CorpusAya> _corpus = const [];
  final Map<String, String> _normCache = {};
  final Map<String, String> _skelCache = {};
  final Map<String, String> _consCache = {};
  Timer? _debounce;

  // Hoisted: identical patterns, compiled once instead of per call.
  // Covers harakat/shadda/sukun/maddah (U+064B-065F), other vocalization
  // marks (U+0610-061A), superscript alef (U+0670), tatweel (U+0640),
  // Quranic annotation/waqf signs (U+06D6-06ED), extended Quranic marks
  // (U+08D3-08FF), and zero-width joiners (U+200C-200D).
  static final RegExp _diacritics = RegExp(
    '[\u0610-\u061A\u0640\u064B-\u065F\u0670\u06D6-\u06ED\u08D3-\u08FF\u200C\u200D]',
  );
  static final RegExp _alefForms = RegExp('[أإآٱ\u0672\u0673\u0675]');
  static final RegExp _kafForms = RegExp('[ك\u06A9]');
  static final RegExp _yehForms = RegExp('[ي\u06CC\u06D0\u06D2]');
  static final RegExp _tehForms = RegExp('[ة\u06C3]');
  static final RegExp _weakLetters = RegExp('[اوي]');
  static final RegExp _whitespace = RegExp(r'\s+');

  void setQuery(String q) {
    query.value = q;
    _debounce?.cancel();
    _debounce = Timer(debounce, () => search(q));
  }

  Future<void> search(String raw) async {
    final q = raw.trim();
    if (q.isEmpty) {
      hits.clear();
      totalCount.value = 0;
      hasSearched.value = false;
      return;
    }
    isLoading.value = true;
    try {
      await _ensureCorpus();
      final ref = parseReference(q);
      if (ref != null) {
        final hit = _referenceHit(ref.$1, ref.$2);
        hits.value = hit == null ? [] : [hit];
        totalCount.value = hits.length;
      } else {
        hits.value = _corpus.isEmpty ? [] : _filter(q);
      }
      hasSearched.value = true;
    } finally {
      isLoading.value = false;
    }
  }

  /// `surah:ayah` in Latin or Arabic-Indic digits (`٢:٢٥٥`), separators `: - /`.
  static (int, int)? parseReference(String q) {
    const arabic = '٠١٢٣٤٥٦٧٨٩';
    final latin = q.split('').map((c) {
      final i = arabic.indexOf(c);
      return i == -1 ? c : '$i';
    }).join();
    final m =
        RegExp(r'^\s*(\d{1,3})\s*[:\-/]\s*(\d{1,3})\s*$').firstMatch(latin);
    if (m == null) return null;
    final s = int.parse(m.group(1)!);
    final a = int.parse(m.group(2)!);
    final meta = QuranIndex.instance.surahMeta(s);
    if (meta == null || a < 1 || a > meta.ayahCount) return null;
    return (s, a);
  }

  AyahSearchHit? _referenceHit(int surah, int ayah) {
    for (final c in _corpus) {
      if (c.surah == surah && c.ayah == ayah) {
        return AyahSearchHit(
          surah: surah,
          ayah: ayah,
          text: c.text,
          page: c.page,
        );
      }
    }
    return null;
  }

  /// Builds the corpus once per source (rebuilt when the repo instance
  /// changes, e.g. edition switch, or when the edition changes while on
  /// the light index). Prefers the loaded memory store (exact legacy
  /// behavior); on the SQLite backend — or while word data is still
  /// loading — builds from the ~3 MB light ayah index instead so search
  /// works from the first second. A null store (still loading) keeps
  /// any previously built corpus instead of wiping it.
  Future<void> _ensureCorpus() async {
    MushafDataController? data;
    try {
      data = Get.find<MushafDataController>();
    } catch (_) {}
    final st = data?.store.value;
    final repo = st is MemoryQuranStore ? st.repo : null;
    if (repo != null) {
      if (identical(repo, _corpusRepo)) return;
      _corpusRepo = repo;
      _corpusFromLight = false;
      _corpusEdition = null;
      _buildCorpus(repo);
      return;
    }
    if (_corpus.isNotEmpty) return;
    MushafEdition ed = MushafEdition.warshAzraq;
    try {
      ed = Get.find<MushafSettingsController>().edition.value;
    } catch (_) {}
    if (_corpusFromLight && _corpusEdition == ed) return;
    final built = await _buildFromLightIndex(ed);
    if (built) {
      _corpusEdition = ed;
      _corpusFromLight = true;
    }
  }

  /// Corpus from the light index: standard-numbered texts plus the
  /// edition page to jump to. False when the index is unavailable
  /// (Hafs/Asbahani v1 packs) — callers then wait for the full repo.
  Future<bool> _buildFromLightIndex(MushafEdition ed) async {
    MushafLightIndex? idx;
    try {
      idx = await Get.find<MushafDataController>().lightIndexFor(ed);
    } catch (_) {
      return false;
    }
    if (idx == null || idx.ayahs.isEmpty) return false;
    final out = <_CorpusAya>[];
    final norm = <String, String>{};
    final skel = <String, String>{};
    final cons = <String, String>{};
    final index = QuranIndex.instance;
    for (var g = 1; g <= index.totalAyahs; g++) {
      final loc = index.locationOf(g);
      if (loc == null) continue;
      final stdKey = '${loc.surah}:${loc.ayah}';
      final text = idx.ayahTextForStd(stdKey);
      if (text.isEmpty) continue;
      out.add(_CorpusAya(
        surah: loc.surah,
        ayah: loc.ayah,
        text: text,
        page: idx.pageOfStd(stdKey),
      ));
      final n = normAr(text);
      norm[stdKey] = n;
      skel[stdKey] = n.replaceAll('ا', '');
      cons[stdKey] = n.replaceAll(_weakLetters, '');
    }
    if (out.isEmpty) return false;
    _corpus = out;
    _normCache
      ..clear()
      ..addAll(norm);
    _skelCache
      ..clear()
      ..addAll(skel);
    _consCache
      ..clear()
      ..addAll(cons);
    return true;
  }

  void _buildCorpus(QuranRepository repo) {
    final out = <_CorpusAya>[];
    final norm = <String, String>{};
    final skel = <String, String>{};
    final cons = <String, String>{};
    final index = QuranIndex.instance;
    for (var g = 1; g <= index.totalAyahs; g++) {
      final loc = index.locationOf(g);
      if (loc == null) continue;
      final stdKey = '${loc.surah}:${loc.ayah}';
      final text = repo.ayahTextForStd(stdKey);
      if (text.isEmpty) continue;
      out.add(_CorpusAya(
        surah: loc.surah,
        ayah: loc.ayah,
        text: text,
        page: pageOf(repo, stdKey),
      ));
      final n = normAr(text);
      norm[stdKey] = n;
      skel[stdKey] = n.replaceAll('ا', '');
      cons[stdKey] = n.replaceAll(_weakLetters, '');
    }
    _corpus = out;
    _normCache
      ..clear()
      ..addAll(norm);
    _skelCache
      ..clear()
      ..addAll(skel);
    _consCache
      ..clear()
      ..addAll(cons);
  }

  /// Edition page id holding the standard ayah [stdKey]: the edition's own
  /// ayah→page map first (pagination-correct for the current print), the
  /// standard page table as fallback. '' when unknown.
  static String pageOf(QuranRepository repo, String stdKey) {
    for (final k in repo.ayahKeysForStd(stdKey)) {
      final p = repo.db.ayahs[k]?.page;
      if (p != null && p.isNotEmpty) return p;
    }
    final sp = repo.db.stdPages[stdKey];
    if (sp != null && sp > 0) return '$sp'.padLeft(3, '0');
    return '';
  }

  /// Test hook: build the corpus from [repo] without Get registration.
  @visibleForTesting
  void debugSeedCorpus(QuranRepository repo) {
    _corpusRepo = repo;
    _corpusFromLight = false;
    _corpusEdition = null;
    _buildCorpus(repo);
  }

  /// Test hook: corpus size (built entries with non-empty text).
  @visibleForTesting
  int get debugCorpusSize => _corpus.length;

  /// Tokenizes a raw query exactly as [_filter] does (shared so highlight
  /// code never recompiles the splitter per row).
  static List<String> queryTokens(String q) => normAr(q)
      .split(_whitespace)
      .where((t) => t.isNotEmpty)
      .toList();

  /// Alef-stripped skeleton of a raw string (Uthmani-tolerant: رحمان matches
  /// الرحمن, ذالك matches ذلك). Derived from [normAr], never for display.
  static String skeletonAr(String s) => normAr(s).replaceAll('ا', '');

  /// Weak-letter skeleton of a raw string (الصلوة/الصلاة, السموات/السماوات
  /// converge). Derived from [normAr], never for display.
  static String consonantAr(String s) =>
      normAr(s).replaceAll(_weakLetters, '');

  /// Token lists for the skeleton tiers, mirroring [queryTokens].
  static List<String> skeletonTokens(String q) => skeletonAr(q)
      .split(_whitespace)
      .where((t) => t.isNotEmpty)
      .toList();
  static List<String> consonantTokens(String q) => consonantAr(q)
      .split(_whitespace)
      .where((t) => t.isNotEmpty)
      .toList();

  List<AyahSearchHit> _filter(String q) {
    final normQ = normAr(q);
    final tokens = queryTokens(q);
    if (tokens.isEmpty) {
      totalCount.value = 0;
      return [];
    }
    final skelQ = skeletonAr(q);
    final skelTokens = skeletonTokens(q);
    final consQ = consonantAr(q);
    final consTokens = consonantTokens(q);
    final ranked = <({AyahSearchHit hit, int rank})>[];
    for (final c in _corpus) {
      final key = '${c.surah}:${c.ayah}';
      final rank = _rank(
        _normCache[key] ?? normAr(c.text),
        normQ,
        tokens,
        _skelCache[key] ?? skeletonAr(c.text),
        skelQ,
        skelTokens,
        _consCache[key] ?? consonantAr(c.text),
        consQ,
        consTokens,
      );
      if (rank < 0) continue;
      ranked.add((
        hit: AyahSearchHit(
          surah: c.surah,
          ayah: c.ayah,
          text: c.text,
          page: c.page,
        ),
        rank: rank,
      ));
    }
    ranked.sort((a, b) {
      final r = a.rank.compareTo(b.rank);
      if (r != 0) return r;
      final s = a.hit.surah.compareTo(b.hit.surah);
      return s != 0 ? s : a.hit.ayah.compareTo(b.hit.ayah);
    });
    totalCount.value = ranked.length;
    return [for (final r in ranked.take(resultLimit)) r.hit];
  }

  /// 0 = exact phrase, 1 = all words, 2 = skeleton phrase, 3 = skeleton
  /// words, 4 = weak-letter phrase, 5 = weak-letter words, -1 = no match.
  /// Empty skeleton/weak queries are skipped so a bare-alef query can't
  /// match the whole mushaf.
  @visibleForTesting
  static int rankForTest(
    String normText,
    String normQuery,
    List<String> tokens,
    String skelText,
    String skelQuery,
    List<String> skelTokens,
    String consText,
    String consQuery,
    List<String> consTokens,
  ) =>
      _rank(normText, normQuery, tokens, skelText, skelQuery, skelTokens,
          consText, consQuery, consTokens);

  static int _rank(
    String normText,
    String normQuery,
    List<String> tokens,
    String skelText,
    String skelQuery,
    List<String> skelTokens,
    String consText,
    String consQuery,
    List<String> consTokens,
  ) {
    if (normText.contains(normQuery)) return 0;
    var all = true;
    for (final t in tokens) {
      if (!normText.contains(t)) {
        all = false;
        break;
      }
    }
    if (all) return 1;
    if (skelQuery.isNotEmpty) {
      if (skelText.contains(skelQuery)) return 2;
      if (skelTokens.isNotEmpty) {
        var sAll = true;
        for (final t in skelTokens) {
          if (!skelText.contains(t)) {
            sAll = false;
            break;
          }
        }
        if (sAll) return 3;
      }
    }
    if (consQuery.isNotEmpty) {
      if (consText.contains(consQuery)) return 4;
      if (consTokens.isNotEmpty) {
        for (final t in consTokens) {
          if (!consText.contains(t)) return -1;
        }
        return 5;
      }
    }
    return -1;
  }

  /// Arabic-insensitive normalization for search (never touches display).
  /// Strips tashkeel, tatweel, superscript alef, and Quranic waqf/annotation
  /// marks; unifies alef seats, taa marbuta, hamza seats, and kaf/yeh
  /// keyboard variants; drops the bare hamza; collapses whitespace.
  static String normAr(String s) {
    var o = s.replaceAll(_diacritics, '');
    o = o.replaceAll(_alefForms, 'ا');
    o = o.replaceAll(_kafForms, 'ك');
    o = o.replaceAll(_yehForms, 'ي');
    o = o.replaceAll('ؤ', 'و');
    o = o.replaceAll('ئ', 'ي');
    o = o.replaceAll('ء', '');
    o = o.replaceAll(_tehForms, 'ه');
    o = o.replaceAll('ۀ', 'ه');
    o = o.replaceAll('ى', 'ي');
    o = o.replaceAll(_whitespace, ' ');
    return o.trim();
  }

  @override
  void onClose() {
    _debounce?.cancel();
    super.onClose();
  }
}

void ensureAyahSearchController() {
  if (!Get.isRegistered<AyahSearchController>()) {
    Get.put(AyahSearchController(), permanent: true);
  }
}
