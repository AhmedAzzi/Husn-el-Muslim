import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Offline-first file cache for Warsh per-ayah audio, mirroring the APK's
/// audio download manager (`AudioDownloadProvider`): one file per ayah
/// part, so replay works with no network.
///
/// Layout: `<docs>/warsh_audio/<reciterId>/<SSSAAA[p]>.mp3` — the same
/// filenames the servers use, so a cached file is proof the upstream file
/// exists (no phantom entries like `0040441.mp3` can ever be cached).
class WarshAudioCache {
  static const _root = 'warsh_audio';

  static Future<Directory> dirFor(String reciterId) async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/$_root/$reciterId');
    await dir.create(recursive: true);
    return dir;
  }

  static Future<File> fileFor(String reciterId, String fileName) async {
    final dir = await dirFor(reciterId);
    return File('${dir.path}/$fileName');
  }

  static Future<bool> isCached(String reciterId, String fileName) async {
    try {
      final dir = await dirFor(reciterId);
      final f = File('${dir.path}/$fileName');
      return f.existsSync() && f.lengthSync() > 0;
    } catch (_) {
      return false;
    }
  }

  /// Best-effort cache wipe for one reciter (used by a future settings
  /// "clear offline audio" action).
  static Future<void> clear(String reciterId) async {
    try {
      final dir = await dirFor(reciterId);
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (_) {}
  }
}
