import 'dart:io';

import 'package:get/get.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/edition_pack_controller.dart';
import 'package:small_husn_muslim/features/mushaf/data/edition.dart';
import 'package:small_husn_muslim/features/mushaf/data/edition_packs.dart';

/// Seeds a fake *downloaded* Warsh pack for widget tests.
///
/// Page images no longer ship in the APK (all editions are on-demand),
/// so `PageImageView` would render `_MissingImage` (zero `WordBoxTap`s)
/// under test. This builds a temp pack dir with the real `001.jpg` /
/// `020.jpg` scans copied from the repo checkout plus stub data files
/// and a `.ready` marker, points the [EditionPackController] at it, and
/// waits until it reports ready — `FileImage` then decodes real JPEGs.
///
/// Must be called after `initMushafControllers()` (it uses `Get.find`).
Future<void> seedFakeWarshPack({
  List<String> pages = const ['001', '020'],
}) async {
  final packs = Get.find<EditionPackController>();
  final tmp = await Directory.systemTemp.createTemp('mushaf_pack_test');
  final dir = Directory('${tmp.path}/warsh');
  await Directory('${dir.path}/data').create(recursive: true);
  await Directory('${dir.path}/pages').create(recursive: true);
  for (final n in kPackDataFiles) {
    await File('${dir.path}/data/$n').writeAsString('{}');
  }
  for (final p in pages) {
    final src = File('assets/mushafs/warsh/pages/$p.jpg');
    if (await src.exists()) {
      await src.copy('${dir.path}/pages/$p.jpg');
    }
  }
  await File('${dir.path}/.ready').writeAsString('ok');
  packs.setDirOverride(MushafEdition.warshAzraq, dir.path);
  for (var i = 0;
      i < 200 &&
          packs.stateFor(MushafEdition.warshAzraq).status !=
              PackStatus.ready;
      i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}
