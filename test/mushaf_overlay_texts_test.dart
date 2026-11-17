import 'package:flutter_test/flutter_test.dart';
import 'package:small_husn_muslim/features/mushaf/data/edition.dart';
import 'package:small_husn_muslim/features/mushaf/data/overlay_texts.dart';
import 'package:small_husn_muslim/features/mushaf/data/repository.dart'
    show normalizeAr;

// Compact khatma-overlay tables (tool/build_mushaf_overlay_texts.dart):
// tiny, safe on every device, no 233 MB parse on the overlay path.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('warsh compact tables load with basmala + spot texts', () async {
    final tables =
        await loadOverlayTexts(MushafEdition.warshAzraq);
    expect(tables, isNotNull);
    // Keyless Basmala (fresh khatmas start here).
    expect(tables!.textFor('1:1'), contains('بِسْمِ'));
    // Warsh/Hafs numbering bridge baked in (warsh 1:1 == std 1:2).
    // (Warsh orthography carries extra diacritics, so compare normalized.)
    expect(normalizeAr(tables.textFor('1:2')), contains('الحمد'));
    expect(normalizeAr(tables.textFor('2:255')), contains('الله'));
    expect(tables.textFor('114:6'), isNotEmpty);
    // Drift spots honestly empty (never fabricated).
    expect(tables.textFor('11:82'), isEmpty);
    // Short gloss present for covered ayahs.
    expect(tables.tafsirFor('1:2'), isNotEmpty);
    // Memory-cached second load resolves instantly.
    final again = await loadOverlayTexts(MushafEdition.warshAzraq);
    expect(identical(again, tables), isTrue);
  });

  test('missing edition asset resolves to null (fallback path)', () async {
    // Hafs/Asbahani ship no compact tables until downloaded as packs.
    expect(await loadOverlayTexts(MushafEdition.hafs), isNull);
  });

  test('capOverlayTafsir keeps short glosses, caps long ones', () {
    expect(capOverlayTafsir('short'), 'short');
    final long = List.filled(kOverlayTafsirCap + 100, 'x').join();
    final capped = capOverlayTafsir(long);
    expect(capped.length, lessThanOrEqualTo(kOverlayTafsirCap + 1));
    expect(capped.endsWith('…'), isTrue);
    expect(capOverlayTafsir(long, 10).length, lessThanOrEqualTo(11));
  });
}
