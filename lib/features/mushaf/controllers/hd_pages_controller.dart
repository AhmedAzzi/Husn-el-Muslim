import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:get/get.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/services/shared_prefs_cache.dart';
import '../data/edition.dart';

/// HD mushaf page images, ported from quran_app `hd_pages.dart`
/// (Riverpod family → one GetX controller with per-edition state).
///
/// Same print and layout as the bundled scans, so the existing word-box
/// fractions transfer unchanged — **no re-segmentation**. Download-once
/// into `<docs>/hd_pages[_<id>]/<N>.jpg`; the HD file is used only when
/// the toggle is on AND the file is cached, otherwise the bundled asset.
const kHdBaseWarsh =
    'https://pub-2c9250476682477b9396d119c306fa11.r2.dev/warshHDAzra9';

/// Kept for backward compatibility (Warsh was the first HD bucket).
const kHdBase = kHdBaseWarsh;

const kHdBaseHafs =
    'https://raw.githubusercontent.com/brmhmh/jfkdsj7afs/upup/fjkf7afs';

const kHdBaseAsbahani =
    'https://raw.githubusercontent.com/brmhmh/-asbahaniiihhhh/upup/Asbahani%20HD';

const kHdPageCount = 604;

/// `https://…/warshHDAzra9/20.jpg` — plain (unpadded) page numbers,
/// exactly like the APKs (zero-padded `020.jpg` 404s).
String hdUrlFor(int page) => '$kHdBase/$page.jpg';

/// Per-edition HD file URL: `{base}/{page}.jpg`, plain numbers 1..604.
String? hdUrlForEdition(MushafEdition ed, int page) {
  final b = hdBaseFor(ed);
  if (b == null) return null;
  return '$b/$page.jpg';
}

String hdFileName(int page) => '$page.jpg';

/// Page keys are zero-padded (`'020'`); the server wants plain ints.
int hdPageNumberOf(String pageKey) => int.tryParse(pageKey) ?? 0;

/// HD host per edition. All three buckets are live and share one
/// scheme: `{base}/{page}.jpg` with plain numbers 1..604.
String? hdBaseFor(MushafEdition ed) => switch (ed) {
      MushafEdition.warshAzraq => kHdBaseWarsh,
      MushafEdition.hafs => kHdBaseHafs,
      MushafEdition.warshAsbahani => kHdBaseAsbahani,
    };

class HdEditionState {
  HdEditionState({
    this.useHd = false,
    Set<int>? cached,
    this.dirPath,
    this.downloading = false,
    this.done = 0,
    this.total = 0,
    this.bytesDone = 0,
    this.failed = 0,
    this.error,
  }) : cached = cached ?? <int>{};

  bool useHd;
  Set<int> cached;
  String? dirPath;
  bool downloading;
  int done;
  int total;
  int bytesDone;
  int failed;
  String? error;

  /// Local HD path for [pageKey] (`'020'`), or null when HD is off,
  /// uninitialized, or that page isn't cached.
  String? fileFor(String pageKey) {
    final dir = dirPath;
    if (!useHd || dir == null) return null;
    final n = hdPageNumberOf(pageKey);
    if (n < 1 || n > kHdPageCount || !cached.contains(n)) return null;
    return '$dir/${hdFileName(n)}';
  }
}

class HdPagesController extends GetxController {
  static const _concurrency = 5;

  /// Hive toggle key, namespaced per edition (Warsh keeps the legacy
  /// `use_hd_pages` key so existing installs keep their setting).
  String _keyFor(MushafEdition ed) => ed == MushafEdition.warshAzraq
      ? 'mushaf_use_hd_pages'
      : 'mushaf_use_hd_pages_${ed.id}';

  /// Cache dir, namespaced per edition.
  String _dirNameFor(MushafEdition ed) =>
      ed == MushafEdition.warshAzraq
          ? 'hd_pages'
          : 'hd_pages_${ed.id}';

  final _states = <MushafEdition, HdEditionState>{};
  final _cancel = <MushafEdition, bool>{};

  /// Reactive generation counter: UIs watching [version] rebuild when any
  /// per-edition HD state changes.
  final version = 0.obs;

  void _touch() => version.value++;

  HdEditionState stateFor(MushafEdition ed) {
    var st = _states[ed];
    if (st == null) {
      st = HdEditionState();
      _states[ed] = st;
      _init(ed);
    }
    return st;
  }

  /// Local HD path for [pageKey] in [ed], or null. Call inside `Obx`
  /// after touching [version] via [stateFor].
  String? fileFor(MushafEdition ed, String pageKey) =>
      stateFor(ed).fileFor(pageKey);

  Future<void> _init(MushafEdition ed) async {
    try {
      final docs = await _docsDir();
      if (docs == null) return;
      final dir = Directory('${docs.path}/${_dirNameFor(ed)}');
      await dir.create(recursive: true);
      final cached = <int>{};
      await for (final e in dir.list()) {
        if (e is! File) continue;
        final n = int.tryParse(
            e.path.split(Platform.pathSeparator).last.split('.').first);
        if (n != null &&
            n >= 1 &&
            n <= kHdPageCount &&
            await e.length() > 0) {
          cached.add(n);
        }
      }
      final useHd = SharedPrefsCache.instance.getBool(_keyFor(ed)) == true;
      final st = stateFor(ed);
      st.dirPath = dir.path;
      st.cached = cached;
      st.useHd = useHd;
      _touch();
    } catch (_) {
      // No storage: stay in bundled-asset mode; readers fall back.
    }
  }

  Future<Directory?> _docsDir() async {
    try {
      return await getApplicationDocumentsDirectory();
    } catch (_) {
      // Uninitialized plugins (widget tests) or no storage: stay in
      // bundled-asset mode; every reader falls back automatically.
      return null;
    }
  }

  Future<void> setUseHd(MushafEdition ed, bool value) async {
    stateFor(ed).useHd = value;
    _touch();
    try {
      await SharedPrefsCache.instance.setBool(_keyFor(ed), value);
    } catch (_) {}
  }

  void cancel(MushafEdition ed) {
    _cancel[ed] = true;
  }

  /// Downloads every missing HD page (skips cached files → resumable).
  /// Files stream straight to disk; progress is per-file.
  Future<void> downloadMissing(MushafEdition ed) async {
    final st = stateFor(ed);
    if (st.downloading || st.dirPath == null) return;
    final b = hdBaseFor(ed);
    if (b == null) {
      st.error = 'لا توجد صفحات عالية الدقة لهذه الرواية بعد';
      _touch();
      return;
    }
    final missing = [
      for (var n = 1; n <= kHdPageCount; n++)
        if (!st.cached.contains(n)) n,
    ];
    if (missing.isEmpty) return;
    _cancel[ed] = false;
    st
      ..downloading = true
      ..error = null
      ..done = 0
      ..total = missing.length
      ..bytesDone = 0
      ..failed = 0;
    _touch();
    final queue = Queue<int>.of(missing);
    final client = HttpClient();
    try {
      Future<void> worker() async {
        while (queue.isNotEmpty) {
          if (_cancel[ed] == true) return;
          final n = queue.removeFirst();
          await _fetchOne(client, ed, n);
          if (_cancel[ed] == true) return;
        }
      }

      await Future.wait([for (var i = 0; i < _concurrency; i++) worker()]);
    } finally {
      client.close(force: true);
    }
    if (_cancel[ed] == true) {
      st.downloading = false;
    } else if (st.failed > 0) {
      st
        ..downloading = false
        ..error =
            'تعذر تنزيل ${st.failed} صفحة — تحقق من الاتصال ثم أعد المحاولة';
    } else {
      st.downloading = false;
    }
    _touch();
  }

  Future<void> _fetchOne(HttpClient client, MushafEdition ed, int n) async {
    final st = stateFor(ed);
    try {
      final b = hdBaseFor(ed);
      if (b == null) throw const FileSystemException('no hd host');
      final req = await client.getUrl(Uri.parse('$b/$n.jpg'));
      final resp = await req.close();
      if (resp.statusCode != 200) throw HttpException('${resp.statusCode}');
      final dir = st.dirPath;
      if (dir == null) throw const FileSystemException('no cache dir');
      final tmp = File('$dir/$n.jpg.part');
      await resp.pipe(tmp.openWrite());
      final len = await tmp.length();
      if (len == 0) throw const FileSystemException('empty file');
      await tmp.rename('$dir/${hdFileName(n)}');
      st
        ..done = st.done + 1
        ..bytesDone = st.bytesDone + len;
      st.cached = {...st.cached, n};
      _touch();
    } catch (_) {
      st
        ..done = st.done + 1
        ..failed = st.failed + 1;
      _touch();
    }
  }

  /// Deletes all cached HD pages (the toggle is kept as-is).
  Future<void> clearCache(MushafEdition ed) async {
    final st = stateFor(ed);
    if (st.downloading) return;
    try {
      final dir = st.dirPath;
      if (dir != null) {
        final d = Directory(dir);
        if (await d.exists()) {
          await for (final e in d.list()) {
            try {
              await e.delete();
            } catch (_) {}
          }
        }
      }
    } catch (_) {}
    st
      ..cached = <int>{}
      ..done = 0
      ..total = 0
      ..bytesDone = 0
      ..failed = 0
      ..error = null;
    _touch();
  }

  static HdPagesController get to => Get.find<HdPagesController>();
}
