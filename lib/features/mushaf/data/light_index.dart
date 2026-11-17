import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'edition.dart';
import 'edition_packs.dart';

/// Lightweight per-edition Quran index: ayah → page, surah names and
/// ayah texts without the 200+ MB word-detail payload.
///
/// Source: `assets/mushafs/<id>/data/ayah_index.json` (~3 MB for Warsh:
/// 6214 ayahs with `{key, surah, ayah_app, std_keys, page, words}`).
/// Downloaded packs (Hafs/Asbahani v1) may not ship it yet — [loadLightIndex]
/// returns null then and callers fall back to the full [QuranRepository].
///
/// The reader's first paint, the surah picker jump targets and the
/// offline search corpus all resolve from here, so opening the mushaf
/// never waits on `quran_db.json`.
class LightAyah {
  const LightAyah({
    required this.key,
    required this.surah,
    required this.ayahApp,
    required this.stdKeys,
    required this.page,
    required this.words,
  });

  final String key;
  final int surah;
  final int ayahApp;
  final List<String> stdKeys;
  final String? page;
  final List<String> words;

  String get text => words.join(' ');

  factory LightAyah.fromJson(String key, Map<String, dynamic> j) {
    int asInt(Object? v) => v is num ? v.toInt() : 0;
    final sk = j['std_keys'];
    final w = j['words'];
    final page = j['page'];
    return LightAyah(
      key: key,
      surah: asInt(j['surah']),
      ayahApp: asInt(j['ayah_app']),
      stdKeys: sk is List ? sk.map((e) => '$e').toList() : const [],
      page: page is String && page.isNotEmpty ? page : null,
      words: w is List ? w.map((e) => '$e').toList() : const [],
    );
  }
}

class MushafLightIndex {
  MushafLightIndex({
    required this.surahs,
    required this.ayahs,
    required this.stdPages,
  });

  final Map<String, String> surahs;
  final Map<String, LightAyah> ayahs;
  final Map<String, int> stdPages;

  late final List<String> pages = {
    for (final a in ayahs.values)
      if (a.page != null) a.page!,
  }.toList()
    ..sort();

  Map<String, List<String>>? _stdIndex;

  /// Standard key → edition ayah keys in reading order.
  Map<String, List<String>> get stdIndex {
    final cached = _stdIndex;
    if (cached != null) return cached;
    final idx = <String, List<String>>{};
    for (final a in ayahs.values) {
      for (final std in a.stdKeys) {
        idx.putIfAbsent(std, () => []).add(a.key);
      }
    }
    int order(String k) {
      final p = k.split(':');
      if (p.length != 2) return 1 << 60;
      return (int.tryParse(p[0]) ?? 0) * 100000 +
          (int.tryParse(p[1]) ?? 0);
    }

    for (final list in idx.values) {
      list.sort((a, b) => order(a).compareTo(order(b)));
    }
    return _stdIndex = idx;
  }

  List<String> ayahsOfPage(String page) {
    final out = [
      for (final a in ayahs.values)
        if (a.page == page) a.key,
    ];
    out.sort((a, b) {
      int order(String k) {
        final p = k.split(':');
        if (p.length != 2) return 1 << 60;
        return (int.tryParse(p[0]) ?? 0) * 100000 +
            (int.tryParse(p[1]) ?? 0);
      }

      return order(a).compareTo(order(b));
    });
    return out;
  }

  String? firstPageOfSurah(int surah) {
    String? first;
    for (final a in ayahs.values) {
      if (a.surah != surah || a.page == null) continue;
      if (first == null || a.page!.compareTo(first) < 0) first = a.page;
    }
    return first;
  }

  int ayahCountOfSurah(int surah) =>
      ayahs.values.where((a) => a.surah == surah).length;

  String surahName(int surah) => surahs['$surah'] ?? 'سورة $surah';

  String ayahText(String ayahKey) => ayahs[ayahKey]?.text ?? '';

  /// Edition page holding the standard ayah [stdKey]: the edition's own
  /// ayah→page map first, the standard page table as fallback.
  String pageOfStd(String stdKey) {
    for (final k in stdIndex[stdKey] ?? const <String>[]) {
      final p = ayahs[k]?.page;
      if (p != null && p.isNotEmpty) return p;
    }
    final sp = stdPages[stdKey];
    if (sp != null && sp > 0) return '$sp'.padLeft(3, '0');
    return '';
  }

  /// Full text of the standard ayah [stdKey] from edition parts.
  /// The Fatiha Basmala (`1:1`) is unnumbered in Warsh: canonical text.
  String ayahTextForStd(String stdKey) {
    if (stdKey == '1:1') {
      return 'بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ';
    }
    final keys = stdIndex[stdKey] ?? const <String>[];
    return [
      for (final k in keys) ayahText(k),
    ].where((t) => t.isNotEmpty).join(' ');
  }
}

MushafLightIndex _parseLightIndex(String raw) {
  final j = jsonDecode(raw) as Map<String, dynamic>;
  Map<String, String> stringSection(String k) {
    final v = j[k];
    if (v is! Map) return {};
    return v.map((a, b) => MapEntry('$a', '$b'));
  }

  final ayahs = <String, LightAyah>{};
  final av = j['ayahs'];
  if (av is Map) {
    av.forEach((a, b) {
      if (b is Map) {
        ayahs['$a'] = LightAyah.fromJson(
          '$a',
          b.cast<String, dynamic>(),
        );
      }
    });
  }
  final sp = <String, int>{};
  final spv = j['std_pages'];
  if (spv is Map) {
    spv.forEach((a, b) {
      if (b is num) sp['$a'] = b.toInt();
    });
  }
  return MushafLightIndex(
    surahs: stringSection('surahs'),
    ayahs: ayahs,
    stdPages: sp,
  );
}

final Map<MushafEdition, MushafLightIndex> _lightCache = {};
final Map<MushafEdition, Future<MushafLightIndex?>> _lightInflight = {};

/// Loads the light index for [ed] (memory-cached, in-flight deduplicated).
/// Parses off the UI thread via [compute]. Returns null when the asset is
/// absent (Hafs/Asbahani v1 packs) or unreadable — callers fall back to
/// the full database.
Future<MushafLightIndex?> loadLightIndex(MushafEdition ed) {
  final hit = _lightCache[ed];
  if (hit != null) return Future.value(hit);
  final flight = _lightInflight[ed];
  if (flight != null) return flight;
  final fut = _readLightIndex(ed);
  _lightInflight[ed] = fut;
  fut.whenComplete(() => _lightInflight.remove(ed));
  return fut;
}

Future<MushafLightIndex?> _readLightIndex(MushafEdition ed) async {
  try {
    // Downloaded pack wins; packs without the file fall back to null.
    late final String raw;
    try {
      raw = await loadPackText(ed, 'ayah_index.json');
    } catch (_) {
      return null;
    }
    final parsed = await compute(_parseLightIndex, raw);
    if (parsed.ayahs.isEmpty) return null;
    return _lightCache[ed] = parsed;
  } catch (_) {
    return null;
  }
}

/// Test hook: seed the cache without asset I/O.
@visibleForTesting
void debugSeedLightIndex(MushafEdition ed, MushafLightIndex index) {
  _lightCache[ed] = index;
}
