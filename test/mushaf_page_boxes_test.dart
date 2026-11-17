import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:small_husn_muslim/features/mushaf/data/models.dart';
import 'package:small_husn_muslim/features/mushaf/data/repository.dart';

// Ported from quran_app `page_boxes_test.dart`: box-geometry contract
// across all 604 mushaf pages. Every tap box must lie inside the page
// with positive size, carry a unique key per page, and resolve to a
// genuine word — so strict inside-only tap detection can neither miss a
// word nor hit a phantom box on any page.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Map<String, PageBoxes> boxMap;
  late QuranRepository repo;

  setUpAll(() async {
    final braw = await File('assets/mushafs/warsh/data/page_boxes.json')
        .readAsString();
    final j = jsonDecode(braw) as Map<String, dynamic>;
    boxMap = {
      for (final e in (j['pages'] as Map).entries)
        '${e.key}': PageBoxes.fromJson(
            (e.value as Map).cast<String, dynamic>()),
    };
    final raw = await File('assets/mushafs/warsh/data/quran_db.json')
        .readAsString();
    repo = QuranRepository.fromJson(
        jsonDecode(raw) as Map<String, dynamic>);
  });

  test('all 604 pages present with box data', () {
    expect(boxMap.length, 604);
    for (final entry in boxMap.entries) {
      expect(entry.value.boxes, isNotEmpty, reason: 'page ${entry.key}');
    }
  });

  test('every box is inside the page with positive size', () {
    const eps = 1e-9;
    var count = 0;
    for (final entry in boxMap.entries) {
      for (final b in entry.value.boxes) {
        count++;
        expect(b.x, greaterThanOrEqualTo(-eps), reason: '${entry.key} ${b.key} x');
        expect(b.y, greaterThanOrEqualTo(-eps), reason: '${entry.key} ${b.key} y');
        expect(b.w, greaterThan(0), reason: '${entry.key} ${b.key} w');
        expect(b.h, greaterThan(0), reason: '${entry.key} ${b.key} h');
        expect(b.x + b.w, lessThanOrEqualTo(1.0 + eps),
            reason: '${entry.key} ${b.key} right');
        expect(b.y + b.h, lessThanOrEqualTo(1.0 + eps),
            reason: '${entry.key} ${b.key} bottom');
      }
    }
    expect(count, greaterThan(70000));
  });

  test('box keys are unique per page and resolve to real words', () {
    for (final entry in boxMap.entries) {
      final keys = [for (final b in entry.value.boxes) b.key];
      expect(keys.toSet().length, keys.length,
          reason: 'duplicate box key on page ${entry.key}');
      for (final k in keys) {
        final w = repo.db.words[k];
        expect(w, isNotNull, reason: 'page ${entry.key} box $k');
        expect(w!.text.trim(), isNot('۞'),
            reason: 'page ${entry.key} box $k is an ornament mark');
      }
    }
  });
}
