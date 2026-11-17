import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:small_husn_muslim/features/mushaf/data/repository.dart';

// Standard-numbering bridge: khatma tracks position in Hafs numbering
// while the bundled database is keyed by Warsh numbering. A direct
// `s:a` lookup would show the wrong verse (Warsh Fatiha 1:1 is standard
// 1:2), so text must resolve through [QuranRepository.ayahTextForStd].
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late QuranRepository repo;

  setUpAll(() async {
    final raw = await File('test/fixtures/sample_db.json').readAsString();
    repo = QuranRepository.fromJson(
        jsonDecode(raw) as Map<String, dynamic>);
  });

  test('warsh keys map to their standard keys', () {
    // Warsh does not number the Fatiha basmala: warsh 1:1 == std 1:2.
    expect(repo.ayahKeysForStd('1:2'), ['1:1']);
    expect(repo.ayahKeysForStd('1:3'), ['1:2']);
  });

  test('split ayahs join in reading order', () {
    // Both warsh 1:6 and 1:7 carry standard 1:7.
    expect(repo.ayahKeysForStd('1:7'), ['1:6', '1:7']);
    final text = repo.ayahTextForStd('1:7');
    expect(text, contains(repo.ayahText('1:6')));
    expect(text, contains(repo.ayahText('1:7')));
  });

  test('unmapped standard keys resolve to nothing (never fabricated)', () {
    expect(repo.ayahKeysForStd('114:6'), isEmpty);
    expect(repo.ayahTextForStd('114:6'), isEmpty);
    expect(repo.ayahTextForStd('oops'), isEmpty);
  });

  test('keyless basmala (std 1:1) resolves to the canonical text', () {
    // Warsh leaves the Fatiha Basmala unnumbered: no edition row maps
    // it, yet every new khatma starts exactly here — the overlay must
    // not fail on it.
    expect(repo.ayahKeysForStd('1:1'), isEmpty);
    expect(repo.ayahTextForStd('1:1'), QuranRepository.kBasmalaAyah);
    expect(QuranRepository.kBasmalaAyah, contains('بِسْمِ'));
  });

  test('direct s:a lookup would mismatch (bridge required)', () {
    // Guard against regressing to a direct lookup: warsh 1:1 is NOT
    // standard 1:1's text.
    expect(repo.ayahText('1:1'), isNot(repo.ayahTextForStd('1:1')));
    expect(repo.ayahTextForStd('1:2'), repo.ayahText('1:1'));
  });
}
