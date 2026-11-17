import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/edition_pack_controller.dart';
import 'package:small_husn_muslim/features/mushaf/data/edition.dart';
import 'package:small_husn_muslim/features/mushaf/data/edition_packs.dart';

// Ported from quran_app `edition_packs_test.dart`: on-demand edition
// packs (Hafs/Asbahani) — layout, readiness, page resolution and
// deletion, all against temp dirs. No network, no path_provider. The
// GetX [EditionPackController] is driven directly (no GetX registry).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('pack file list: 608 entries, zero-padded pages', () {
    final files = packFileList();
    expect(files.length, 4 + 604);
    expect(
      files.take(4).toList(),
      [
        'data/quran_db.json',
        'data/page_boxes.json',
        'data/page_markers.json',
        'data/timings.json',
      ],
    );
    expect(files[4], 'pages/001.jpg');
    expect(files.last, 'pages/604.jpg');
    expect(packPageName(7), '007.jpg');
    expect(packPageName(604), '604.jpg');
  });

  test('all editions use on-demand release zip URLs', () {
    expect(MushafEdition.warshAzraq.bundled, isFalse);
    expect(MushafEdition.hafs.bundled, isFalse);
    expect(MushafEdition.warshAsbahani.bundled, isFalse);
    expect(
      MushafEdition.warshAzraq.packZipUrl,
      'https://github.com/AhmedAzzi/quran-seg-tool/releases/download/packs/warsh.zip',
    );
    expect(
      MushafEdition.hafs.packZipUrl,
      'https://github.com/AhmedAzzi/quran-seg-tool/releases/download/packs/hafs.zip',
    );
    expect(
      MushafEdition.warshAsbahani.packZipUrl,
      'https://github.com/AhmedAzzi/quran-seg-tool/releases/download/packs/asbahani.zip',
    );
  });

  test('packMb formats byte counters', () {
    expect(packMb(0), '0.0 م.ب');
    expect(packMb(113100000), '113 م.ب');
    expect(packMb(5500000), '5.5 م.ب');
  });

  test('readiness needs the marker plus every data file', () async {
    final tmp = await Directory.systemTemp.createTemp('pack_ready');
    final dir = Directory('${tmp.path}/hafs');
    await Directory('${dir.path}/data').create(recursive: true);
    expect(await isPackReadyDir(dir), isFalse);
    for (final n in kPackDataFiles) {
      await File('${dir.path}/data/$n').writeAsString('{}');
    }
    expect(await isPackReadyDir(dir), isFalse); // marker missing
    await File('${dir.path}/.ready').writeAsString('ok');
    expect(await isPackReadyDir(dir), isTrue);
    expect(packDataFile(dir, 'quran_db.json').path,
        '${dir.path}/data/quran_db.json');
  });

  test('readiness accepts the v2 sqlite database either way', () async {
    Future<Directory> packWith(List<String> dbFiles) async {
      final tmp = await Directory.systemTemp.createTemp('pack_v2');
      final dir = Directory('${tmp.path}/hafs');
      await Directory('${dir.path}/data').create(recursive: true);
      for (final n in ['page_boxes.json', 'page_markers.json', 'timings.json']) {
        await File('${dir.path}/data/$n').writeAsString('{}');
      }
      for (final n in dbFiles) {
        await File('${dir.path}/data/$n').writeAsString('x');
      }
      await File('${dir.path}/.ready').writeAsString('ok');
      return dir;
    }

    expect(await isPackReadyDir(await packWith(['quran.db'])), isTrue);
    expect(await isPackReadyDir(await packWith(['quran_db.json'])), isTrue);
    expect(await isPackReadyDir(await packWith(['quran.db', 'quran_db.json'])),
        isTrue);
    expect(await isPackReadyDir(await packWith([])), isFalse);
  });

  Future<EditionPackController> readyHafs(String root) async {
    final dir = Directory('$root/hafs');
    await Directory('${dir.path}/data').create(recursive: true);
    await Directory('${dir.path}/pages').create(recursive: true);
    for (final n in kPackDataFiles) {
      await File('${dir.path}/data/$n').writeAsString('{"k":1}');
    }
    await File('${dir.path}/pages/020.jpg').writeAsString('fake-jpg');
    await File('${dir.path}/.ready').writeAsString('ok');
    final ctl = EditionPackController();
    ctl.setDirOverride(MushafEdition.hafs, dir.path);
    for (var i = 0;
        i < 200 && ctl.stateFor(MushafEdition.hafs).dirPath == null;
        i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    return ctl;
  }

  test('controller detects a ready pack and resolves pages', () async {
    final tmp = await Directory.systemTemp.createTemp('pack_ctl');
    final ctl = await readyHafs(tmp.path);
    expect(
        ctl.stateFor(MushafEdition.hafs).status, PackStatus.ready);
    expect(
      ctl
          .stateFor(MushafEdition.hafs)
          .pageFile('assets/mushafs/hafs/pages/020.jpg'),
      '${tmp.path}/hafs/pages/020.jpg',
    );
  });

  test('pageFile is null until the pack is ready', () async {
    final tmp = await Directory.systemTemp.createTemp('pack_empty');
    final ctl = EditionPackController();
    ctl.setDirOverride(MushafEdition.hafs, '${tmp.path}/hafs');
    for (var i = 0;
        i < 200 && ctl.stateFor(MushafEdition.hafs).dirPath == null;
        i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(ctl.stateFor(MushafEdition.hafs).status,
        PackStatus.notDownloaded);
    expect(
        ctl
            .stateFor(MushafEdition.hafs)
            .pageFile('assets/mushafs/hafs/pages/020.jpg'),
        isNull);
  });

  test('delete clears a downloaded pack', () async {
    final tmp = await Directory.systemTemp.createTemp('pack_del');
    final ctl = await readyHafs(tmp.path);
    await ctl.delete(MushafEdition.hafs);
    expect(ctl.stateFor(MushafEdition.hafs).status,
        PackStatus.notDownloaded);
    expect(await isPackReadyDir(Directory('${tmp.path}/hafs')), isFalse);
    expect(
        File('${tmp.path}/hafs/pages/020.jpg').existsSync(), isFalse);
  });

  test('download without storage reports an error', () async {
    // Fresh controller with no dir init yet (dirPath null): exercises
    // the no-storage guard without touching the network.
    final ctl = EditionPackController();
    // NB: stateFor lazily kicks _init (async); download before dirPath
    // lands must report pack_no_storage, not start networking.
    await ctl.download(MushafEdition.warshAzraq);
    final st = ctl.stateFor(MushafEdition.warshAzraq);
    expect(st.error, 'pack_no_storage');
  });
}
