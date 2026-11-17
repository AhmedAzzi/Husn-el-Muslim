import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'arabic_norm.dart';
import 'edition.dart';
import 'edition_packs.dart';
import 'models.dart';

export 'arabic_norm.dart' show normalizeAr, cleanTafsir;

/// Full offline word database (all 604 pages).
/// Tests use the small `sample_db.json` fixture instead.
String dbAssetFor(MushafEdition ed) => 'assets/mushafs/${ed.id}/data/quran_db.json';

/// Warsh reciter timing table asset (APK `times` table).
const String kWarshTimingsAsset =
    'assets/mushafs/warsh/data/timings.json';

/// Loads the edition database (downloaded pack wins, else bundle).
/// The 200+ MB payload parses off the UI thread so the reader never
/// drops frames while word details load in the background.
Future<QuranRepository> loadRepository(MushafEdition ed) async {
  final raw = await loadPackText(ed, 'quran_db.json');
  return compute(_parseRepository, raw);
}

QuranRepository _parseRepository(String raw) =>
    QuranRepository.fromJson(jsonDecode(raw) as Map<String, dynamic>);

/// Loads the edition tap-box map (parses off the UI thread).
Future<Map<String, PageBoxes>> loadBoxes(MushafEdition ed) async {
  final raw = await loadPackText(ed, 'page_boxes.json');
  return compute(_parseBoxes, raw);
}

Map<String, PageBoxes> _parseBoxes(String raw) {
  final j = jsonDecode(raw) as Map<String, dynamic>;
  final p = j['pages'];
  if (p is! Map) return {};
  final out = <String, PageBoxes>{};
  p.forEach((k, v) {
    if (v is Map) {
      out['$k'] = PageBoxes.fromJson(v.cast<String, dynamic>());
    }
  });
  return out;
}

/// Loads the edition reciter timing table
/// (`{timesKey: {SSSAAA[part]: seconds}}`, parses off the UI thread).
Future<Map<String, Map<String, double>>> loadTimings(
    MushafEdition ed) async {
  final raw = await loadPackText(ed, 'timings.json');
  return compute(_parseTimings, raw);
}

Map<String, Map<String, double>> _parseTimings(String raw) {
  final doc = jsonDecode(raw) as Map<String, dynamic>;
  final table = doc['durations'];
  if (table is! Map) return {};
  final out = <String, Map<String, double>>{};
  table.forEach((reciter, rows) {
    if (rows is! Map) return;
    out['$reciter'] = {
      for (final e in rows.entries) '${e.key}': (e.value as num).toDouble(),
    };
  });
  return out;
}

/// Bundled-asset text loader (used by tests with a custom bundle).
Future<String> loadBundledText(AssetBundle bundle, String asset) =>
    bundle.loadString(asset);

int wordKeyOrder(String k) {
  final p = k.split(':');
  if (p.length != 3) return 1 << 60;
  return (int.tryParse(p[0]) ?? 0) * 100000000 +
      (int.tryParse(p[1]) ?? 0) * 10000 +
      (int.tryParse(p[2]) ?? 0);
}

int ayahKeyOrder(String k) {
  final p = k.split(':');
  if (p.length != 2) return 1 << 60;
  return (int.tryParse(p[0]) ?? 0) * 100000 +
      (int.tryParse(p[1]) ?? 0);
}

class QuranRepository {
  final QuranDb db;
  late final List<String> orderedWordKeys = db.words.keys.toList()
    ..sort((a, b) => wordKeyOrder(a).compareTo(wordKeyOrder(b)));
  late final List<String> pages = {
    for (final a in db.ayahs.values) if (a.page != null) a.page!
  }.toList()
    ..sort();
  Map<String, List<String>>? _rootIndex;
  Map<String, List<String>>? _normIndex;
  Map<String, List<String>>? _stdIndex;

  QuranRepository(this.db);
  factory QuranRepository.fromJson(Map<String, dynamic> j) =>
      QuranRepository(QuranDb.fromJson(j));

  List<String> ayahsOfPage(String page) {
    final out = db.ayahs.values
        .where((a) => a.page == page)
        .map((a) => a.key)
        .toList();
    out.sort((a, b) => ayahKeyOrder(a).compareTo(ayahKeyOrder(b)));
    return out;
  }

  /// First mushaf page holding ayahs of [surah], or null when unknown.
  /// Drives the surah picker jump (same across editions: each edition
  /// resolves it from its own ayah→page map).
  String? firstPageOfSurah(int surah) {
    String? first;
    for (final a in db.ayahs.values) {
      if (a.surah != surah || a.page == null) continue;
      if (first == null || a.page!.compareTo(first) < 0) first = a.page;
    }
    return first;
  }

  /// Number of ayahs of [surah] in this edition's numbering.
  int ayahCountOfSurah(int surah) =>
      db.ayahs.values.where((a) => a.surah == surah).length;

  /// Surah display name, falling back to "سورة" plus its number.
  String surahName(int surah) =>
      db.surahs['$surah'] ?? 'سورة $surah';

  List<String> wordsOfAyah(String ayahKey) {
    final out = db.words.values
        .where((w) => w.ayahKey == ayahKey)
        .map((w) => w.key)
        .toList();
    out.sort((a, b) => wordKeyOrder(a).compareTo(wordKeyOrder(b)));
    return out;
  }

  String ayahText(String ayahKey) {
    final a = db.ayahs[ayahKey];
    if (a == null) return '';
    return a.words.join(' ');
  }

  /// Standard-numbering bridge: edition ayah keys (`s:a` in this
  /// edition's own numbering, e.g. Warsh where Fatiha 1:1 is standard
  /// 1:2) grouped by their standard key. Several edition ayahs may map
  /// to one standard ayah (splits); each list is in reading order.
  /// Used by features that track position in standard numbering
  /// (khatma) but read text from an edition database.
  Map<String, List<String>> get stdIndex {
    final cached = _stdIndex;
    if (cached != null) return cached;
    final idx = <String, List<String>>{};
    for (final a in db.ayahs.values) {
      for (final std in a.stdKeys) {
        idx.putIfAbsent(std, () => []).add(a.key);
      }
    }
    for (final list in idx.values) {
      list.sort((a, b) => ayahKeyOrder(a).compareTo(ayahKeyOrder(b)));
    }
    return _stdIndex = idx;
  }

  /// Edition ayah keys carrying the standard ayah [stdKey] (`'s:a'`),
  /// in reading order. Empty when this edition has no words for it
  /// (e.g. the Fatiha Basmala `1:1`, unnumbered in Warsh).
  List<String> ayahKeysForStd(String stdKey) =>
      stdIndex[stdKey] ?? const [];

  /// The Fatiha Basmala (standard `1:1`): unnumbered — and therefore
  /// keyless — in Warsh, so no edition row carries it. Canonical fixed
  /// text, identical in every print; kept as a constant (like the
  /// hardcoded surah names in `QuranIndex`) rather than fabricated.
  static const kBasmalaAyah = 'بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ';

  /// Full text of the standard ayah [stdKey], joining every mapped
  /// edition part with a space. Empty when unmapped (callers degrade
  /// instead of showing another verse's text).
  String ayahTextForStd(String stdKey) {
    if (stdKey == '1:1') return kBasmalaAyah;
    final keys = ayahKeysForStd(stdKey);
    if (keys.isEmpty) return '';
    return [
      for (final k in keys) ayahText(k),
    ].where((t) => t.isNotEmpty).join(' ');
  }

  Map<String, List<String>> get rootIndex {
    if (_rootIndex != null) return _rootIndex!;
    final idx = <String, List<String>>{};
    for (final w in db.words.values) {
      final r = w.root;
      if (r == null || r.isEmpty) continue;
      idx.putIfAbsent(r, () => []).add(w.key);
    }
    for (final list in idx.values) {
      list.sort((a, b) => wordKeyOrder(a).compareTo(wordKeyOrder(b)));
    }
    return _rootIndex = idx;
  }

  Map<String, List<String>> get normIndex {
    if (_normIndex != null) return _normIndex!;
    final idx = <String, List<String>>{};
    for (final w in db.words.values) {
      final n = normalizeAr(w.text);
      if (n.isEmpty) continue;
      idx.putIfAbsent(n, () => []).add(w.key);
    }
    for (final list in idx.values) {
      list.sort((a, b) => wordKeyOrder(a).compareTo(wordKeyOrder(b)));
    }
    return _normIndex = idx;
  }

  /// Concordance: same root when known, else same normalized skeleton.
  /// The selected word comes first.
  List<String> occurrencesOf(WordEntry w) {
    List<String>? hits;
    if (w.root != null && w.root!.isNotEmpty) {
      hits = rootIndex[w.root];
    }
    hits ??= normIndex[normalizeAr(w.text)] ?? const [];
    final out = hits.toList();
    out.remove(w.key);
    return [w.key, ...out];
  }

  /// Page insights (fawaed): app page -> std ayahs -> std pages -> bullets.
  List<String> insightsForAyah(AyahEntry a) {
    final stdPages = <int>{};
    for (final std in a.stdKeys) {
      final p = db.stdPages[std];
      if (p != null) stdPages.add(p);
    }
    final out = <String>[];
    final sorted = stdPages.toList()..sort();
    for (final p in sorted) {
      out.addAll(db.pageInsights['$p'] ?? const []);
    }
    return out;
  }

  /// Full-page sequential translation (Mukhtasar EN per ayah).
  String pageTranslation(String page) {
    final buf = StringBuffer();
    for (final ak in ayahsOfPage(page)) {
      final a = db.ayahs[ak];
      if (a == null) continue;
      final men = a.tafsirs['men'];
      final line = men == null || men.isEmpty
          ? null
          : cleanTafsir(men.entries.first.value);
      if (line != null && line.isNotEmpty) buf.writeln('$line\n');
    }
    return buf.toString().trim();
  }

  String? prevKey(String key) {
    final i = orderedWordKeys.indexOf(key);
    return i > 0 ? orderedWordKeys[i - 1] : null;
  }

  String? nextKey(String key) {
    final i = orderedWordKeys.indexOf(key);
    return i >= 0 && i + 1 < orderedWordKeys.length
        ? orderedWordKeys[i + 1]
        : null;
  }
}
