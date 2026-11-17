import 'dart:async';
import 'dart:io';

import 'package:flutter_archive/flutter_archive.dart';
import 'package:get/get.dart';

import '../data/edition.dart';
import '../data/edition_packs.dart';

/// On-demand edition pack state, ported from quran_app's Riverpod
/// `packFamily`/`EditionPackController` to GetX (one controller,
/// per-edition state map + reactive [version] counter).
class EditionPackController extends GetxController {
  final _states = <MushafEdition, EditionPackState>{};
  final _dirOverrides = <MushafEdition, String>{};
  final _cancel = <MushafEdition, bool>{};
  final _inited = <MushafEdition>{};

  /// Reactive generation counter: UIs watching [version] rebuild when any
  /// per-edition pack state changes.
  final version = 0.obs;

  void _touch() => version.value++;

  /// Test hook: point [ed] at a temp dir instead of app storage.
  void setDirOverride(MushafEdition ed, String path) {
    _dirOverrides[ed] = path;
    _inited.remove(ed);
  }

  EditionPackState stateFor(MushafEdition ed) {
    var st = _states[ed];
    if (st == null) {
      st = const EditionPackState();
      _states[ed] = st;
      _init(ed);
    }
    return st;
  }

  bool isReady(MushafEdition ed) {
    return stateFor(ed).status == PackStatus.ready;
  }

  void _set(MushafEdition ed, EditionPackState st) {
    _states[ed] = st;
    _touch();
  }

  Future<void> _init(MushafEdition ed) async {
    if (!_inited.add(ed)) return;
    try {
      final dir = _dirOverrides[ed] != null
          ? Directory(_dirOverrides[ed]!)
          : await packDirFor(ed);
      if (dir == null) return;
      await dir.create(recursive: true);
      final ready = await isPackReadyDir(dir);
      _set(
        ed,
        stateFor(ed).copyWith(
          dirPath: dir.path,
          status: ready ? PackStatus.ready : PackStatus.notDownloaded,
        ),
      );
    } catch (_) {
      // Uninitialized plugins (widget tests) or no storage: the
      // edition simply stays unavailable.
    }
  }

  void cancel(MushafEdition ed) {
    _cancel[ed] = true;
    _touch();
  }

  /// Downloads the edition zip (resumes a partial file via HTTP Range),
  /// extracts it natively, then verifies and writes `.ready`. The zip is
  /// deleted after a verified extract; a failed run keeps the partial zip
  /// so the next run resumes.
  Future<void> download(MushafEdition ed) async {
    var st = stateFor(ed);
    if (st.downloading || st.extracting) return;
    final url = ed.packZipUrl;
    if (url == null) {
      _set(ed, st.copyWith(error: 'pack_host_unset'));
      return;
    }
    final dirPath = st.dirPath;
    if (dirPath == null) {
      _set(ed, st.copyWith(error: 'pack_no_storage'));
      return;
    }
    final dir = Directory(dirPath);
    final zip = File('${dir.path}/${ed.id}.zip');
    _cancel[ed] = false;
    var startBytes = 0;
    try {
      if (await zip.exists()) startBytes = await zip.length();
    } catch (_) {
      startBytes = 0;
    }
    _set(
      ed,
      st.copyWith(
        status: PackStatus.downloading,
        downloading: true,
        extracting: false,
        extractProgress: 0,
        clearError: true,
        bytesDone: startBytes,
        totalBytes: -1,
      ),
    );
    try {
      await _downloadZip(ed, Uri.parse(url), zip);
      if (_cancel[ed] == true) {
        _set(
          ed,
          stateFor(ed).copyWith(
              status: PackStatus.notDownloaded,
              downloading: false,
              extracting: false),
        );
        return;
      }
      if (await zip.length() == 0) {
        throw const FileSystemException('empty zip');
      }
      _set(
        ed,
        stateFor(ed).copyWith(
            downloading: false, extracting: true, extractProgress: 0),
      );
      var lastPct = -1;
      await ZipFile.extractToDirectory(
        zipFile: zip,
        destinationDir: dir,
        onExtracting: (entry, progress) {
          final pct = progress.round();
          if (pct != lastPct) {
            lastPct = pct;
            _set(ed, stateFor(ed).copyWith(extractProgress: progress));
          }
          return ZipFileOperation.includeItem;
        },
      );
      if (_cancel[ed] == true) {
        _set(
          ed,
          stateFor(ed).copyWith(
              status: PackStatus.notDownloaded,
              downloading: false,
              extracting: false),
        );
        return;
      }
      for (final n in kPackDataFiles) {
        // v2 packs ship quran.db instead of quran_db.json.
        if (n == 'quran_db.json' &&
            await packDataFile(dir, kPackDbFile).exists()) {
          continue;
        }
        if (!await packDataFile(dir, n).exists()) {
          throw FileSystemException('missing $n after extract');
        }
      }
      await File('${dir.path}/.ready').writeAsString('ok');
      try {
        await zip.delete();
      } catch (_) {}
      _set(
        ed,
        stateFor(ed).copyWith(
          status: PackStatus.ready,
          downloading: false,
          extracting: false,
          clearError: true,
        ),
      );
    } catch (_) {
      final extractPhase = stateFor(ed).extracting;
      _set(
        ed,
        stateFor(ed).copyWith(
          status: PackStatus.notDownloaded,
          downloading: false,
          extracting: false,
          error: extractPhase ? 'pack_extract_failed' : 'pack_download_failed',
        ),
      );
    }
  }

  /// Streams [url] into [dest], resuming from its current length via HTTP
  /// Range and following release-asset redirects. Updates progress
  /// (throttled) when the server reports sizes.
  Future<void> _downloadZip(MushafEdition ed, Uri url, File dest) async {
    var start = 0;
    try {
      if (await dest.exists()) start = await dest.length();
    } catch (_) {
      start = 0;
    }
    final client = HttpClient();
    try {
      var current = url;
      for (var hop = 0; hop < 5; hop++) {
        if (_cancel[ed] == true) {
          throw StateError('cancelled');
        }
        final req = await client.getUrl(current);
        if (start > 0) {
          req.headers.set(HttpHeaders.rangeHeader, 'bytes=$start-');
        }
        final resp = await req.close();
        if (resp.statusCode == 301 ||
            resp.statusCode == 302 ||
            resp.statusCode == 303 ||
            resp.statusCode == 307 ||
            resp.statusCode == 308) {
          final loc = resp.headers.value(HttpHeaders.locationHeader);
          await resp.drain();
          if (loc == null) throw const HttpException('redirect w/o location');
          current = current.resolve(loc);
          continue;
        }
        if (resp.statusCode == HttpStatus.requestedRangeNotSatisfiable) {
          await resp.drain();
          _set(ed, stateFor(ed).copyWith(bytesDone: start, totalBytes: start));
          return;
        }
        if (resp.statusCode == HttpStatus.partialContent) {
          final total =
              resp.contentLength < 0 ? -1 : resp.contentLength + start;
          _set(ed, stateFor(ed).copyWith(totalBytes: total));
          await _pipeWithProgress(
              ed, resp, dest.openWrite(mode: FileMode.append), start);
          return;
        }
        if (resp.statusCode == HttpStatus.ok) {
          start = 0;
          _set(ed,
              stateFor(ed).copyWith(bytesDone: 0, totalBytes: resp.contentLength));
          await _pipeWithProgress(ed, resp, dest.openWrite(), 0);
          return;
        }
        await resp.drain();
        throw HttpException('HTTP ${resp.statusCode}');
      }
      throw const HttpException('too many redirects');
    } finally {
      client.close(force: true);
    }
  }

  /// Pipes [resp] into [sink] with throttled progress updates.
  Future<void> _pipeWithProgress(
      MushafEdition ed, HttpClientResponse resp, IOSink sink, int start) async {
    var received = start;
    var lastPush = start;
    try {
      await for (final chunk in resp) {
        if (_cancel[ed] == true) throw StateError('cancelled');
        sink.add(chunk);
        received += chunk.length;
        if (received - lastPush > 256 * 1024) {
          lastPush = received;
          _set(ed, stateFor(ed).copyWith(bytesDone: received));
        }
      }
    } finally {
      try {
        await sink.flush();
        await sink.close();
      } catch (_) {}
    }
    _set(ed, stateFor(ed).copyWith(bytesDone: received));
  }

  /// Deletes a downloaded pack. Callers switch away from the edition
  /// first when it is current.
  Future<void> delete(MushafEdition ed) async {
    final st = stateFor(ed);
    if (st.downloading || st.extracting) return;
    try {
      final dirPath = st.dirPath;
      if (dirPath != null) {
        final d = Directory(dirPath);
        if (await d.exists()) await d.delete(recursive: true);
        await d.create(recursive: true);
      }
    } catch (_) {}
    _set(
      ed,
      stateFor(ed).copyWith(
        status: PackStatus.notDownloaded,
        downloading: false,
        extracting: false,
        extractProgress: 0,
        bytesDone: 0,
        totalBytes: -1,
        clearError: true,
      ),
    );
  }

  static EditionPackController get to => Get.find<EditionPackController>();
}
