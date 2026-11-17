import 'models.dart';
import 'mushaf_db.dart';
import 'repository.dart';

/// UI-facing Quran contract. Two backends:
///
/// * [MemoryQuranStore] — the full parsed database (downloaded-pack v1
///   fallback, tests). Everything is in memory.
/// * [PagedQuranStore] — a SQLite window over `quran.db`: compact global
///   metadata (surahs, std bridge, ayah texts, key order, word→page)
///   loads eagerly (a few MB); word/ayah payloads (meanings, sarf, irab,
///   tafsirs, extras) load per visible page. Payload reads assume the
///   key's page is windowed (the controller keeps visible pages plus
///   arrow-walk targets loaded); misses degrade to null/empty, and
///   [PagedQuranStore.ensureWord] pulls a missing page on demand.
abstract class QuranStore {
  List<String> get pages;
  List<String> ayahsOfPage(String page);
  String? firstPageOfSurah(int surah);
  int ayahCountOfSurah(int surah);

  /// Every edition ayah key of [surah] in reading order (recitation
  /// queues, surah-level jumps).
  List<String> ayahKeysOfSurah(int surah);
  String surahName(int surah);
  List<String> wordsOfAyah(String ayahKey);
  WordEntry? wordOf(String key);
  AyahEntry? ayahOf(String key);
  String ayahText(String ayahKey);
  List<String> ayahKeysForStd(String stdKey);
  String ayahTextForStd(String stdKey);

  /// The Fatiha Basmala (standard `1:1`): unnumbered — and therefore
  /// keyless — in Warsh. Canonical fixed text, identical in every print.
  static const kBasmalaAyah = 'بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ';

  List<String> insightsForAyah(AyahEntry a);
  String pageTranslation(String page);
  String? prevKey(String key);
  String? nextKey(String key);

  /// Edition page holding a word (global, window-independent).
  String? wordPage(String key);

  /// Surah dossier for the Surah tab (null when the edition has none).
  SurahDetail? surahDetailOf(String surah);

  /// Concordance: same root when known, else same normalized skeleton.
  /// The selected word comes first.
  Future<List<ConcordanceHit>> concordanceOf(WordEntry w,
      {int limit = 200});
}

/// One concordance row with everything its tile renders (no follow-up
/// queries needed even on the paged backend).
class ConcordanceHit {
  const ConcordanceHit({
    required this.key,
    required this.ayahKey,
    required this.ayahText,
    required this.surah,
    required this.ayahApp,
    required this.page,
    required this.ref,
  });

  final String key;
  final String ayahKey;
  final String ayahText;
  final int surah;
  final int ayahApp;
  final String? page;
  final String ref;
}

/// Full-database backend (legacy JSON packs, tests).
class MemoryQuranStore extends QuranStore {
  MemoryQuranStore(this.repo);
  final QuranRepository repo;

  @override
  List<String> get pages => repo.pages;

  @override
  List<String> ayahsOfPage(String page) => repo.ayahsOfPage(page);

  @override
  List<String> ayahKeysOfSurah(int surah) {
    final out = repo.db.ayahs.values
        .where((a) => a.surah == surah)
        .map((a) => a.key)
        .toList();
    out.sort(
        (a, b) => ayahKeyOrder(a).compareTo(ayahKeyOrder(b)));
    return out;
  }

  @override
  String? firstPageOfSurah(int surah) => repo.firstPageOfSurah(surah);

  @override
  int ayahCountOfSurah(int surah) => repo.ayahCountOfSurah(surah);

  @override
  String surahName(int surah) => repo.surahName(surah);

  @override
  List<String> wordsOfAyah(String ayahKey) => repo.wordsOfAyah(ayahKey);

  @override
  WordEntry? wordOf(String key) => repo.db.words[key];

  @override
  AyahEntry? ayahOf(String key) => repo.db.ayahs[key];

  @override
  String ayahText(String ayahKey) => repo.ayahText(ayahKey);

  @override
  List<String> ayahKeysForStd(String stdKey) =>
      repo.ayahKeysForStd(stdKey);

  @override
  String ayahTextForStd(String stdKey) => repo.ayahTextForStd(stdKey);

  @override
  List<String> insightsForAyah(AyahEntry a) => repo.insightsForAyah(a);

  @override
  String pageTranslation(String page) => repo.pageTranslation(page);

  @override
  String? prevKey(String key) => repo.prevKey(key);

  @override
  String? nextKey(String key) => repo.nextKey(key);

  @override
  String? wordPage(String key) {
    final w = repo.db.words[key];
    return w?.page ?? repo.db.ayahs[w?.ayahKey]?.page;
  }

  @override
  SurahDetail? surahDetailOf(String surah) =>
      repo.db.surahDetail[surah];

  @override
  Future<List<ConcordanceHit>> concordanceOf(WordEntry w,
      {int limit = 200}) async {
    final keys = repo.occurrencesOf(w).take(limit).toList();
    return [
      for (final k in keys)
        ConcordanceHit(
          key: k,
          ayahKey: repo.db.words[k]?.ayahKey ?? '',
          ayahText: ayahText(repo.db.words[k]?.ayahKey ?? ''),
          surah: repo.db.words[k]?.surah ?? 0,
          ayahApp: repo.db.words[k]?.ayahApp ?? 0,
          page: wordPage(k),
          ref: _hitRef(repo, k),
        ),
    ];
  }

  static String _hitRef(QuranRepository repo, String k) {
    final w = repo.db.words[k];
    if (w == null) return '';
    return '${repo.surahName(w.surah)} • الآية ${w.ayahApp}';
  }
}

/// SQLite-window backend over `quran.db`.
///
/// Staged for instant open, like the reference image-line readers:
///
/// * [open] runs only narrow indexed scans (surahs, ayah texts, page
///   map — a few MB, milliseconds). It never scans the giant `words`
///   table: the old `wordKeysByAyahAll` / `orderedWordKeys` /
///   `wordPagesAll` eager maps (3 full scans of ~80k heavy rows) are
///   gone; per-word answers resolve through cached shells and
///   point lookups instead.
/// * [ensureWindow] pages in two batched queries per page: full ayah
///   rows (~10/page, tafsirs included so the ayah tab and the page
///   translation work immediately) plus narrow word shells (no
///   `payload_json` decoding while swiping).
/// * Word payloads (meanings, sarf, irab) land via [ensureDetail] when
///   a detail sheet opens ([isWordReady] gates its spinner).
class PagedQuranStore extends QuranStore {
  PagedQuranStore(this.db);

  final MushafDb db;

  bool _open = false;
  final _words = <String, WordEntry>{};
  final _ayahs = <String, AyahEntry>{};
  final _windowPages = <String>{};
  static const _maxWindowPages = 8;

  /// Word keys whose FULL payload row is cached (detail sheets wait
  /// for this, not just the shell).
  final _fullWords = <String>{};

  /// Per-word page cache, filled by windows and point lookups.
  final _keyPageCache = <String, String>{};

  /// Per-ayah word-key lists, filled by windows and [ensureAyahWords].
  final _ayahWordKeys = <String, List<String>>{};

  Map<String, String> _surahs = const {};
  Map<String, int> _stdPages = const {};
  Map<String, List<String>> _insights = const {};
  Map<String, SurahDetail> _surahDetail = const {};
  Map<String, List<String>> _stdIndex = const {};
  Map<String, String> _ayahTexts = const {};
  Map<String, List<String>> _pageAyahs = const {};
  List<String> _pages = const [];

  /// Global ayah reading order (pages sorted, ayahs in page order) for
  /// cross-ayah arrow walks without a word-table scan.
  List<String> _orderedAyahs = const [];
  Map<String, int> _ayahOrderIndex = const {};

  /// Surah → edition ayah keys (reading order) and first page,
  /// precomputed once from [_pageAyahs] (cheap: ~6k ayahs).
  Map<String, List<String>> _surahAyahs = const {};
  Map<String, String> _surahFirstPage = const {};

  final _pageFlight = <String, Future<void>>{};
  final _detailFlight = <String, Future<bool>>{};
  final _ayahKeysFlight = <String, Future<void>>{};

  /// Eager compact metadata (narrow indexed scans only — the `words`
  /// table is never scanned here).
  Future<void> open() async {
    if (_open) return;
    _surahs = await db.surahsMap();
    _surahDetail = await db.surahDetailAll();
    _stdPages = await db.stdPagesAll();
    _insights = await db.insightsAll();
    _stdIndex = await db.stdIndexAll();
    _ayahTexts = await db.ayahTextsAll();
    _pageAyahs = await db.pageAyahsAll();
    _pages = _pageAyahs.keys.toList()..sort();
    final orderedAyahs = <String>[];
    final surahAyahs = <String, List<String>>{};
    final surahFirst = <String, String>{};
    for (final p in _pages) {
      for (final k in _pageAyahs[p] ?? const <String>[]) {
        orderedAyahs.add(k);
        final surah = k.split(':')[0];
        surahAyahs.putIfAbsent(surah, () => []).add(k);
        surahFirst.putIfAbsent(surah, () => p);
      }
    }
    _orderedAyahs = orderedAyahs;
    _ayahOrderIndex = {
      for (var i = 0; i < orderedAyahs.length; i++) orderedAyahs[i]: i,
    };
    _surahAyahs = surahAyahs;
    _surahFirstPage = surahFirst;
    _open = true;
  }

  Future<void> close() => db.close();

  bool windowContains(String key) {
    if (_words.containsKey(key)) return true;
    return _ayahs.containsKey(key);
  }

  /// True once the word's FULL payload row (not just its shell) is
  /// cached. Detail sheets wait for this; the reader highlight and
  /// tap detection only need shells.
  bool isWordReady(String key) => _fullWords.contains(key);

  /// Loads [pages] (ayah rows + word shells) unless already windowed.
  /// Concurrent callers share one in-flight load per page.
  Future<void> ensureWindow(Iterable<String> pages) async {
    final missing = pages
        .where((p) => p.isNotEmpty && !_windowPages.contains(p))
        .toSet();
    if (missing.isEmpty) return;
    await Future.wait(missing.map((p) {
      // NB: the whenComplete callback must NOT return the removed
      // future — awaiting it would deadlock on itself.
      return _pageFlight.putIfAbsent(p, () => _loadPage(p).whenComplete(() {
            _pageFlight.remove(p);
          }));
    }));
    while (_windowPages.length > _maxWindowPages) {
      final evict = _windowPages.firstWhere(
        (p) => !pages.contains(p),
        orElse: () => '',
      );
      if (evict.isEmpty) break;
      _evictPage(evict);
    }
  }

  /// Ensures the page holding [wordKey] is windowed (arrow-walk target).
  /// Ayah keys (`s:a`) resolve through their own page: taps on ayah-end
  /// markers warm the ayah's page instead of missing silently.
  Future<void> ensureWord(String wordKey) async {
    if (windowContains(wordKey)) return;
    final parts = wordKey.split(':');
    if (parts.length == 2) {
      final page = _pageOfAyah(wordKey);
      if (page == null || page.isEmpty) return;
      await ensureWindow([page]);
      return;
    }
    if (parts.length != 3) return;
    var page = _keyPageCache[wordKey];
    page ??= await db.wordPageOf(wordKey);
    if (page == null || page.isEmpty) return;
    _keyPageCache[wordKey] = page;
    await ensureWindow([page]);
  }

  /// Ensures the FULL payload row of [wordKey] (meanings, sarf, irab)
  /// plus its ayah row are cached. Concurrent callers share one
  /// in-flight fetch per word. Returns true when the full word is
  /// cached afterwards. Tolerates ayah keys and unknown keys (false).
  Future<bool> ensureDetail(String wordKey) {
    final hit = _detailFlight[wordKey];
    if (hit != null) return hit;
    final fut = _fetchDetail(wordKey);
    _detailFlight[wordKey] = fut;
    fut.whenComplete(() => _detailFlight.remove(wordKey));
    return fut;
  }

  Future<bool> _fetchDetail(String wordKey) async {
    try {
      final parts = wordKey.split(':');
      if (parts.length != 3) return false;
      final full = await db.wordRow(wordKey);
      if (full == null) return false;
      _words[wordKey] = full;
      _fullWords.add(wordKey);
      final ayahKey = full.ayahKey;
      if (ayahKey.isNotEmpty && !_ayahs.containsKey(ayahKey)) {
        final a = await db.ayahRow(ayahKey);
        if (a != null) _ayahs[ayahKey] = a;
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Ensures every ayah row on [page] is cached (full rows already land
  /// with the window; this only refills rows lost to eviction).
  /// Returns true when at least the page's ayahs are cached.
  Future<bool> ensurePageDetail(String page) async {
    try {
      var changed = false;
      for (final k in _pageAyahs[page] ?? const <String>[]) {
        if (_ayahs.containsKey(k)) continue;
        final a = await db.ayahRow(k);
        if (a != null) {
          _ayahs[k] = a;
          changed = true;
        }
      }
      return changed || (_pageAyahs[page]?.isNotEmpty ?? false);
    } catch (_) {
      return false;
    }
  }

  /// Ensures the word-key list of one ayah is cached (arrow-walk
  /// neighbor across a window edge). Returns true when cached.
  Future<bool> ensureAyahWords(String ayahKey) {
    final hit = _ayahKeysFlight[ayahKey];
    if (hit != null) return hit.then((_) => true);
    final fut = _fetchAyahWords(ayahKey);
    _ayahKeysFlight[ayahKey] = fut;
    fut.whenComplete(() => _ayahKeysFlight.remove(ayahKey));
    return fut.then((_) => true);
  }

  Future<void> _fetchAyahWords(String ayahKey) async {
    try {
      if (_ayahWordKeys.containsKey(ayahKey)) return;
      _ayahWordKeys[ayahKey] = await db.wordKeysOfAyah(ayahKey);
    } catch (_) {}
  }

  Future<void> _loadPage(String page) async {
    final ayahs = await db.ayahRowsOfPage(page);
    for (final a in ayahs) {
      _ayahs[a.key] = a;
    }
    final shells = await db.wordShellsOfPage(page);
    for (final w in shells) {
      _words[w.key] = w;
      final p = w.page;
      if (p != null && p.isNotEmpty) _keyPageCache[w.key] = p;
    }
    final byAyah = <String, List<String>>{};
    for (final w in shells) {
      byAyah.putIfAbsent(w.ayahKey, () => []).add(w.key);
    }
    for (final e in byAyah.entries) {
      _ayahWordKeys[e.key] = e.value;
    }
    _windowPages.add(page);
  }

  void _evictPage(String page) {
    _windowPages.remove(page);
    _words.removeWhere((_, w) => !_windowPages.contains(w.page));
    _ayahs.removeWhere((_, a) => !_windowPages.contains(a.page));
    for (final k in _pageAyahs[page] ?? const <String>[]) {
      _ayahWordKeys.remove(k);
    }
    _fullWords.removeWhere((k) => !_words.containsKey(k));
    _keyPageCache.removeWhere((k, _) => !_words.containsKey(k));
  }

  @override
  List<String> get pages => _pages;

  @override
  List<String> ayahsOfPage(String page) => _pageAyahs[page] ?? const [];

  @override
  List<String> ayahKeysOfSurah(int surah) =>
      List.of(_surahAyahs['$surah'] ?? const <String>[]);

  @override
  String? firstPageOfSurah(int surah) => _surahFirstPage['$surah'];

  @override
  int ayahCountOfSurah(int surah) => _surahAyahs['$surah']?.length ?? 0;

  @override
  String surahName(int surah) => _surahs['$surah'] ?? 'سورة $surah';

  @override
  List<String> wordsOfAyah(String ayahKey) =>
      _ayahWordKeys[ayahKey] ?? const [];

  @override
  WordEntry? wordOf(String key) => _words[key];

  @override
  AyahEntry? ayahOf(String key) => _ayahs[key];

  @override
  String ayahText(String ayahKey) => _ayahTexts[ayahKey] ?? '';

  @override
  List<String> ayahKeysForStd(String stdKey) =>
      _stdIndex[stdKey] ?? const [];

  @override
  String ayahTextForStd(String stdKey) {
    if (stdKey == '1:1') return QuranStore.kBasmalaAyah;
    final keys = ayahKeysForStd(stdKey);
    if (keys.isEmpty) return '';
    return [
      for (final k in keys) ayahText(k),
    ].where((t) => t.isNotEmpty).join(' ');
  }

  @override
  List<String> insightsForAyah(AyahEntry a) {
    final stdPages = <int>{};
    for (final std in a.stdKeys) {
      final p = _stdPages[std];
      if (p != null) stdPages.add(p);
    }
    final out = <String>[];
    final sorted = stdPages.toList()..sort();
    for (final p in sorted) {
      out.addAll(_insights['$p'] ?? const []);
    }
    return out;
  }

  @override
  String pageTranslation(String page) {
    final buf = StringBuffer();
    for (final ak in ayahsOfPage(page)) {
      final a = _ayahs[ak];
      if (a == null) continue;
      final men = a.tafsirs['men'];
      final line = men == null || men.isEmpty
          ? null
          : cleanTafsir(men.entries.first.value);
      if (line != null && line.isNotEmpty) buf.writeln('$line\n');
    }
    return buf.toString().trim();
  }

  /// Ensures the word-key lists around [wordKey]'s ayah are cached so
  /// cross-ayah arrow walks resolve without windowing whole pages.
  /// Returns true when any list arrived (caller bumps its version so
  /// footer arrows enable).
  Future<bool> ensureNeighbors(String wordKey) async {
    try {
      final parts = wordKey.split(':');
      if (parts.length != 3) return false;
      final ayahKey = '${parts[0]}:${parts[1]}';
      final ai = _ayahOrderIndex[ayahKey];
      if (ai == null) return false;
      var changed = false;
      for (final ni in [ai - 1, ai, ai + 1]) {
        if (ni < 0 || ni >= _orderedAyahs.length) continue;
        final ak = _orderedAyahs[ni];
        if (!_ayahWordKeys.containsKey(ak)) {
          _ayahWordKeys[ak] = await db.wordKeysOfAyah(ak);
          changed = true;
        }
      }
      return changed;
    } catch (_) {
      return false;
    }
  }

  String? _pageOfAyah(String ayahKey) {
    for (final p in _pages) {
      if (_pageAyahs[p]?.contains(ayahKey) ?? false) return p;
    }
    return null;
  }

  /// Arrow-walk neighbors from cached key lists: same-ayah siblings
  /// first, then the adjacent ayah in global reading order. A neighbor
  /// whose ayah is not windowed yet returns null (the footer arrow
  /// stays disabled) — the caller pulls it via [ensureAyahWords] and
  /// rebuilds on arrival.
  @override
  String? prevKey(String key) => _neighborKey(key, -1);

  @override
  String? nextKey(String key) => _neighborKey(key, 1);

  String? _neighborKey(String key, int dir) {
    final parts = key.split(':');
    if (parts.length != 3) return null;
    final ayahKey = '${parts[0]}:${parts[1]}';
    final keys = _ayahWordKeys[ayahKey];
    if (keys != null) {
      final i = keys.indexOf(key);
      if (i >= 0) {
        final j = i + dir;
        if (j >= 0 && j < keys.length) return keys[j];
      }
    }
    final ai = _ayahOrderIndex[ayahKey];
    if (ai == null) return null;
    final ni = ai + dir;
    if (ni < 0 || ni >= _orderedAyahs.length) return null;
    final nKeys = _ayahWordKeys[_orderedAyahs[ni]];
    if (nKeys == null || nKeys.isEmpty) return null;
    return dir < 0 ? nKeys.last : nKeys.first;
  }

  @override
  String? wordPage(String key) => _keyPageCache[key];

  @override
  SurahDetail? surahDetailOf(String surah) => _surahDetail[surah];

  @override
  Future<List<ConcordanceHit>> concordanceOf(WordEntry w,
      {int limit = 200}) async {
    List<String>? hits;
    if (w.root != null && w.root!.isNotEmpty) {
      hits = await db.wordsWithRoot(w.root!);
    }
    hits ??= await db.wordsWithNorm(normalizeAr(w.text));
    final out = hits.toList();
    out.remove(w.key);
    final ordered = [w.key, ...out].take(limit).toList();
    // Pages resolve with one narrow batch query (the old eager
    // 80k-row map is gone); the shell cache covers windowed words.
    Map<String, String> hitPages = const {};
    try {
      hitPages = await db.wordPagesOf(ordered);
    } catch (_) {}
    String refOf(String k) {
      // surah/ayahApp resolve from the word key prefix (s:a:p).
      final p = k.split(':');
      final s = int.tryParse(p[0]) ?? 0;
      final a = p.length > 1 ? int.tryParse(p[1]) ?? 0 : 0;
      return '${surahName(s)} • الآية $a';
    }

    return [
      for (final k in ordered)
        ConcordanceHit(
          key: k,
          ayahKey: _ayahKeyOf(k),
          ayahText: _ayahTexts[_ayahKeyOf(k)] ?? '',
          surah: int.tryParse(k.split(':')[0]) ?? 0,
          ayahApp: k.split(':').length > 1
              ? int.tryParse(k.split(':')[1]) ?? 0
              : 0,
          page: hitPages[k] ?? _keyPageCache[k],
          ref: refOf(k),
        ),
    ];
  }

  String _ayahKeyOf(String wordKey) {
    final p = wordKey.split(':');
    if (p.length != 3) return '';
    return '${p[0]}:${p[1]}';
  }
}
