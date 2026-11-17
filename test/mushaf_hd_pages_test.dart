import 'package:flutter_test/flutter_test.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/hd_pages_controller.dart';
import 'package:small_husn_muslim/features/mushaf/data/edition.dart';

// Ported from quran_app `hd_pages_test.dart`: HD pages — pure
// URL/mapping/state logic. No network, no plugins.
void main() {
  group('HD hosting scheme (verified against the publisher APKs)', () {
    test('builds exact file URLs with plain page numbers', () {
      expect(hdUrlFor(1),
          'https://pub-2c9250476682477b9396d119c306fa11.r2.dev/warshHDAzra9/1.jpg');
      expect(hdUrlFor(604),
          'https://pub-2c9250476682477b9396d119c306fa11.r2.dev/warshHDAzra9/604.jpg');
      expect(hdUrlFor(20),
          'https://pub-2c9250476682477b9396d119c306fa11.r2.dev/warshHDAzra9/20.jpg');
    });

    test('every edition has a live HD bucket (same {base}/{page}.jpg shape)',
        () {
      expect(
          hdUrlForEdition(MushafEdition.warshAzraq, 20),
          'https://pub-2c9250476682477b9396d119c306fa11.r2.dev/warshHDAzra9/20.jpg');
      expect(hdUrlForEdition(MushafEdition.hafs, 1),
          'https://raw.githubusercontent.com/brmhmh/jfkdsj7afs/upup/fjkf7afs/1.jpg');
      expect(hdUrlForEdition(MushafEdition.hafs, 604),
          'https://raw.githubusercontent.com/brmhmh/jfkdsj7afs/upup/fjkf7afs/604.jpg');
      expect(hdUrlForEdition(MushafEdition.warshAsbahani, 1),
          'https://raw.githubusercontent.com/brmhmh/-asbahaniiihhhh/upup/Asbahani%20HD/1.jpg');
      expect(hdUrlForEdition(MushafEdition.warshAsbahani, 604),
          'https://raw.githubusercontent.com/brmhmh/-asbahaniiihhhh/upup/Asbahani%20HD/604.jpg');
      for (final ed in MushafEdition.values) {
        expect(hdBaseFor(ed), isNotNull);
        expect(hdUrlForEdition(ed, 20)!.contains('020.jpg'), isFalse);
      }
    });

    test('legacy warsh helpers still match the per-edition bucket', () {
      expect(kHdBase, kHdBaseWarsh);
      expect(hdUrlFor(20), hdUrlForEdition(MushafEdition.warshAzraq, 20));
    });

    test('page keys map to plain server numbers', () {
      expect(hdPageNumberOf('001'), 1);
      expect(hdPageNumberOf('020'), 20);
      expect(hdPageNumberOf('604'), 604);
      expect(hdPageNumberOf('oops'), 0);
      expect(hdPageNumberOf(''), 0);
    });

    test('604 pages addressed, zero-padded names rejected by shape', () {
      expect(kHdPageCount, 604);
      expect(hdFileName(20), '20.jpg');
      // The servers 404 zero-padded names — never request them.
      expect(hdUrlFor(20).contains('020.jpg'), isFalse);
    });
  });

  group('HdEditionState.fileFor', () {
    test('null when HD off, uninitialized, or page uncached', () {
      expect(HdEditionState().fileFor('020'), isNull);
      expect(
        HdEditionState(useHd: true).fileFor('020'),
        isNull,
      );
      expect(
        HdEditionState(useHd: true, dirPath: '/x', cached: {21})
            .fileFor('020'),
        isNull,
      );
    });

    test('returns the cached file path only', () {
      final s = HdEditionState(
        useHd: true,
        dirPath: '/docs/hd_pages',
        cached: {20},
      );
      expect(s.fileFor('020'), '/docs/hd_pages/20.jpg');
      expect(s.fileFor('021'), isNull);
      expect(s.fileFor('999'), isNull);
      expect(s.fileFor('nope'), isNull);
    });
  });
}
