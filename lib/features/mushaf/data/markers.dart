import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'edition.dart';
import 'edition_packs.dart';

/// Ayah-end marker (roundel) tap spots, ported from quran_app
/// `data/markers.dart` (Riverpod providers split out into
/// [MushafDataController]).
///
/// Asset per edition: `assets/mushafs/<id>/data/page_markers.json`:
/// `{ "020": [{"a": "2:132", "x": cx, "y": cy, "r": r, "s": 0|1}] }`
/// with x/y center fractions of page size and r the hit radius as a
/// fraction of page height.
class AyahMarker {
  final String page;
  final String ayahKey;
  final double x;
  final double y;
  final double r;
  const AyahMarker({
    required this.page,
    required this.ayahKey,
    required this.x,
    required this.y,
    required this.r,
  });

  factory AyahMarker.fromJson(String page, Map<String, dynamic> j) =>
      AyahMarker(
        page: page,
        ayahKey: (j['a'] ?? '') as String,
        x: (j['x'] as num?)?.toDouble() ?? 0,
        y: (j['y'] as num?)?.toDouble() ?? 0,
        r: (j['r'] as num?)?.toDouble() ?? 0,
      );
}

/// In-memory marker map per edition, warmed at startup so tap hit-tests
/// can read it synchronously.
final Map<MushafEdition, Map<String, List<AyahMarker>>> _cache = {};

Map<String, List<AyahMarker>>? markersSync(
        [MushafEdition ed = MushafEdition.warshAzraq]) =>
    _cache[ed];

Future<Map<String, List<AyahMarker>>> loadMarkers(
    [MushafEdition ed = MushafEdition.warshAzraq]) async {
  final hit = _cache[ed];
  if (hit != null) return hit;
  final raw = await loadPackText(ed, 'page_markers.json');
  // Off the UI thread like boxes/timings: keeps first paint smooth.
  return _cache[ed] = await compute(_parseMarkers, raw);
}

Map<String, List<AyahMarker>> _parseMarkers(String raw) {
  final j = jsonDecode(raw) as Map<String, dynamic>;
  final out = <String, List<AyahMarker>>{};
  j.forEach((page, list) {
    if (list is List) {
      out[page] = [
        for (final e in list)
          if (e is Map)
            AyahMarker.fromJson(page, e.cast<String, dynamic>()),
      ];
    }
  });
  return out;
}
