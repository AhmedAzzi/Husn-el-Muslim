import 'dart:convert';

import 'edition.dart';
import 'edition_packs.dart';

/// Compact khatma-overlay text tables, prebuilt by
/// `tool/build_mushaf_overlay_texts.dart` from the full word database.
///
/// The full `quran_db.json` (~233 MB) OOM-crashes low-end devices when
/// parsed on the overlay path; this asset (~2 MB) carries exactly what
/// the floating ayah needs: per-standard-ayah body text plus the short
/// Mukhtasar gloss. Editions without the asset fall back to the full
/// database bridge in `QuranRepository`.
class MushafOverlayTexts {
  const MushafOverlayTexts({
    required this.texts,
    required this.tafsir,
  });

  final Map<String, String> texts;
  final Map<String, String> tafsir;

  /// Body text for the standard ayah [stdKey] (`'s:a'`), or ''.
  String textFor(String stdKey) => texts[stdKey] ?? '';

  /// Short gloss for [stdKey], or ''.
  String tafsirFor(String stdKey) => tafsir[stdKey] ?? '';

  factory MushafOverlayTexts.fromJson(Map<String, dynamic> j) {
    Map<String, String> section(String k) {
      final v = j[k];
      if (v is! Map) return {};
      return v.map((a, b) => MapEntry('$a', '$b'));
    }

    return MushafOverlayTexts(
      texts: section('texts'),
      tafsir: section('tafsir'),
    );
  }
}

final Map<MushafEdition, MushafOverlayTexts> _overlayCache = {};
final Map<MushafEdition, Future<MushafOverlayTexts?>> _overlayInflight = {};

/// Loads the compact overlay tables for [ed] (memory-cached, in-flight
/// deduplicated). Returns null when the asset is absent or unreadable —
/// callers fall back to the full-database bridge.
Future<MushafOverlayTexts?> loadOverlayTexts(MushafEdition ed) {
  final hit = _overlayCache[ed];
  if (hit != null) return Future.value(hit);
  final flight = _overlayInflight[ed];
  if (flight != null) return flight;
  final fut = _readOverlayTexts(ed);
  _overlayInflight[ed] = fut;
  fut.whenComplete(() => _overlayInflight.remove(ed));
  return fut;
}

Future<MushafOverlayTexts?> _readOverlayTexts(MushafEdition ed) async {
  try {
    final raw = await loadPackText(ed, 'overlay_texts.json');
    final parsed =
        MushafOverlayTexts.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    if (parsed.texts.isEmpty) return null;
    return _overlayCache[ed] = parsed;
  } catch (_) {
    return null;
  }
}

/// Overlay-sized tafsir cap (also keeps Binder transactions small on the
/// native overlay path). Mirrors the builder in
/// `tool/build_mushaf_overlay_texts.dart` — keep the two in sync.
const kOverlayTafsirCap = 1200;

/// Truncates [s] to [cap] chars with an ellipsis when longer.
String capOverlayTafsir(String s, [int cap = kOverlayTafsirCap]) {
  if (s.length <= cap) return s;
  return '${s.substring(0, cap).trimRight()}…';
}
