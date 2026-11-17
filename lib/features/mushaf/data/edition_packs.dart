import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'edition.dart';

/// On-demand edition packs: no edition ships inside the app.
/// Each edition ships as one zip (~120 MB: 4 data files + 604
/// page images) attached to a GitHub Release. Downloaded into app
/// storage on request and deletable from the edition picker.
///
/// Zip layout at the archive root (built from the bundled edition):
/// `data/quran_db.json`, `data/page_boxes.json`,
/// `data/page_markers.json`, `data/timings.json`,
/// `pages/001.jpg` … `pages/604.jpg` (zero-padded).
/// Pack v2 additionally ships the optional light files
/// ([kPackOptionalDataFiles]) for instant open + offline search, and
/// replaces `data/quran_db.json` with `data/quran.db` ([kPackDbFile]).
///
/// Ported from quran_app `data/edition_packs.dart`; the Riverpod
/// `packFamily` store lives in `EditionPackController`.
const List<String> kPackDataFiles = [
  'quran_db.json',
  'page_boxes.json',
  'page_markers.json',
  'timings.json',
];

/// SQLite word database file (pack v2): replaces `quran_db.json` with
/// lazy indexed queries instead of a 200+ MB parse. Either file
/// satisfies readiness ([isPackReadyDir]) during the transition.
const String kPackDbFile = 'quran.db';

/// Optional light data files shipped by pack v2 (fast open + offline
/// search without the full database). Absent in v1 packs: loaders treat
/// them as best-effort and fall back to the full database.
const List<String> kPackOptionalDataFiles = [
  'ayah_index.json',
  'overlay_texts.json',
];

const int kPackPageCount = 604;

/// `7` → `007.jpg`, matching the bundled `pages/` names.
String packPageName(int page) =>
    '${page.toString().padLeft(3, '0')}.jpg';

/// All 608 pack paths relative to the pack root
/// (`data/*` + `pages/*.jpg`).
List<String> packFileList() => [
      for (final n in kPackDataFiles) 'data/$n',
      for (var p = 1; p <= kPackPageCount; p++) 'pages/${packPageName(p)}',
    ];

enum PackStatus { bundled, notDownloaded, downloading, ready }

class EditionPackState {
  const EditionPackState({
    this.status = PackStatus.notDownloaded,
    this.dirPath,
    this.downloading = false,
    this.extracting = false,
    this.extractProgress = 0,
    this.bytesDone = 0,
    this.totalBytes = -1,
    this.error,
  });

  final PackStatus status;
  final String? dirPath;

  /// Zip bytes streaming right now.
  final bool downloading;

  /// Zip complete, native extract running.
  final bool extracting;

  /// Extract progress 0..100.
  final double extractProgress;

  /// Received zip bytes (includes resumed bytes).
  final int bytesDone;

  /// Full zip size, or -1 when the server hides it.
  final int totalBytes;
  final String? error;

  /// Local page image for a bundled-style asset path
  /// (`assets/mushafs/<id>/pages/020.jpg` → `<dir>/pages/020.jpg`),
  /// or null unless the pack is fully downloaded. Pure (no I/O):
  /// completeness is verified once at download end ([isPackReadyDir])
  /// and recorded in the `.ready` marker.
  String? pageFile(String imageAsset) {
    final dir = dirPath;
    if (status != PackStatus.ready || dir == null) return null;
    final base = imageAsset.split('/').last;
    if (base.isEmpty) return null;
    return '$dir/pages/$base';
  }

  EditionPackState copyWith({
    PackStatus? status,
    String? dirPath,
    bool? downloading,
    bool? extracting,
    double? extractProgress,
    int? bytesDone,
    int? totalBytes,
    String? error,
    bool clearError = false,
  }) {
    return EditionPackState(
      status: status ?? this.status,
      dirPath: dirPath ?? this.dirPath,
      downloading: downloading ?? this.downloading,
      extracting: extracting ?? this.extracting,
      extractProgress: extractProgress ?? this.extractProgress,
      bytesDone: bytesDone ?? this.bytesDone,
      totalBytes: totalBytes ?? this.totalBytes,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

/// Short `12 / 113 م.ب` progress label for byte counters.
String packMb(int bytes) {
  final mb = bytes / 1e6;
  return '${mb.toStringAsFixed(mb < 10 ? 1 : 0)} م.ب';
}

/// Pack directory for [ed] (`<docs>/editions/<id>`), or null when
/// storage is unavailable (widget tests).
Future<Directory?> packDirFor(MushafEdition ed) async {
  try {
    final docs = await getApplicationDocumentsDirectory();
    return Directory('${docs.path}/editions/${ed.id}');
  } catch (_) {
    return null;
  }
}

/// True when [dir] holds a complete verified pack: the `.ready`
/// marker plus every data file. The word database counts when EITHER
/// the v2 `quran.db` or the legacy v1 `quran_db.json` is present.
/// Page images are verified once at download end (608 files), not on
/// every launch.
Future<bool> isPackReadyDir(Directory dir) async {
  try {
    if (!await File('${dir.path}/.ready').exists()) return false;
    final hasDb =
        await File('${dir.path}/data/$kPackDbFile').exists() ||
            await File('${dir.path}/data/quran_db.json').exists();
    if (!hasDb) return false;
    for (final n in kPackDataFiles) {
      if (n == 'quran_db.json') continue;
      if (!await File('${dir.path}/data/$n').exists()) return false;
    }
    return true;
  } catch (_) {
    return false;
  }
}

/// Data file inside a pack dir (pure: no I/O).
File packDataFile(Directory dir, String dataName) =>
    File('${dir.path}/data/$dataName');

/// File-first text loader for edition data files: a downloaded pack
/// wins, then the bundled asset fallback (legacy APKs that still ship
/// them), then a repo-relative file read (flutter tests / dev checkout
/// where the source files exist on disk but are no longer bundled).
/// Production installs without a downloaded pack fail here and callers
/// surface the download prompt.
Future<String> loadPackText(MushafEdition ed, String dataName) {
  return packDirFor(ed).then((dir) async {
    final f = dir == null ? null : packDataFile(dir, dataName);
    if (f != null) {
      try {
        if (await f.exists()) return await f.readAsString();
      } catch (_) {}
    }
    try {
      return await rootBundle
          .loadString('assets/mushafs/${ed.id}/data/$dataName');
    } catch (_) {}
    return File('assets/mushafs/${ed.id}/data/$dataName').readAsString();
  });
}
