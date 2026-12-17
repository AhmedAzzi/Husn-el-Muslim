import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:small_husn_muslim/l10n/app_localizations.dart';

/// Guards the ARB plural layer: every `{var}` must render the number
/// (regression test for the literal-`#` bug — gen-l10n emits `pluralLogic`,
/// which never substitutes `#`).
void main() {
  AppLocalizations loc(String code) =>
      lookupAppLocalizations(Locale(code));

  group('arabic plurals interpolate the count', () {
    final ar = loc('ar');

    test('trackDays', () {
      expect(ar.trackDays(0), '0 أيام');
      expect(ar.trackDays(1), '1 يوم');
      expect(ar.trackDays(2), '2 يومان');
      expect(ar.trackDays(5), '5 أيام');
    });

    test('sheetMinutes', () {
      expect(ar.sheetMinutes(1), '1 دقيقة');
      expect(ar.sheetMinutes(2), '2 دقيقتان');
      expect(ar.sheetMinutes(15), '15 دقائق');
    });

    test('sheetHours', () {
      expect(ar.sheetHours(1), '1 ساعة');
      expect(ar.sheetHours(2), '2 ساعتان');
      expect(ar.sheetHours(7), '7 ساعات');
    });

    test('sheetHoursMinutes', () {
      expect(ar.sheetHoursMinutes(ar.sheetHours(1), ar.sheetMinutes(10)),
          '1 ساعة و 10 دقائق');
      expect(ar.sheetHoursMinutes(ar.sheetHours(2), ar.sheetMinutes(5)),
          '2 ساعتان و 5 دقائق');
    });

    test('nsDndMinutes', () {
      expect(ar.nsDndMinutes(1), '1 دقيقة');
      expect(ar.nsDndMinutes(2), '2 دقيقتان');
      expect(ar.nsDndMinutes(20), '20 دقائق');
    });

    test('mmMosqueCount', () {
      expect(ar.mmMosqueCount(1), '1 مسجد');
      expect(ar.mmMosqueCount(2), '2 مسجداً');
      expect(ar.mmMosqueCount(7), '7 مسجد');
    });

    test('azTimes', () {
      expect(ar.azTimes(1), 'مرة واحدة');
      expect(ar.azTimes(2), '2 مرتان');
      expect(ar.azTimes(3), '3 مرات');
    });

    test('stEveryMinutes', () {
      expect(ar.stEveryMinutes(1), 'كل 1 دقيقة');
      expect(ar.stEveryMinutes(30), 'كل 30 دقائق');
    });

    test('nsBedtimeRelativeSub', () {
      expect(ar.nsBedtimeRelativeSub(1), 'الفجر − 1 ساعة');
      expect(ar.nsBedtimeRelativeSub(7), 'الفجر − 7 ساعات');
    });

    test('chMemorySubtitle', () {
      expect(ar.chMemorySubtitle(4), 'اقلب البطاقات وطابق 4 أزواج');
      expect(ar.chMemorySubtitle(6), 'اقلب البطاقات وطابق 6 أزواج');
      expect(ar.chMemorySubtitle(8), 'اقلب البطاقات وطابق 8 أزواج');
    });
  });

  test('no rendered plural contains a literal #', () {
    for (final l in [loc('ar')]) {
      for (final s in [
        l.trackDays(0),
        l.trackDays(2),
        l.sheetMinutes(3),
        l.sheetHours(2),
        l.sheetHoursMinutes(l.sheetHours(1), l.sheetMinutes(10)),
        l.chMemorySubtitle(4),
        l.sheetQuestions(1),
        l.sheetQuestions(3),
        l.nsDndMinutes(10),
        l.mmMosqueCount(2),
        l.azTimes(2),
        l.stEveryMinutes(5),
        l.nsBedtimeRelativeSub(2),
      ]) {
        expect(s.contains('#'), isFalse, reason: s);
      }
    }
  });
}
