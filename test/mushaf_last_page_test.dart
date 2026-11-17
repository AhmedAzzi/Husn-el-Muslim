import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:small_husn_muslim/core/services/shared_prefs_cache.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/mushaf_settings_controller.dart';
import 'package:small_husn_muslim/features/mushaf/data/edition.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('last mushaf page persists across restart (020 resume)', () async {
    SharedPreferences.setMockInitialValues({});
    SharedPrefsCache.init(await SharedPreferences.getInstance());
    Get.put(MushafSettingsController(), permanent: true);
    final ctl = Get.find<MushafSettingsController>();

    // Fresh install: no page yet.
    expect(ctl.currentPage.value, isNull);

    // User reads up to page 020.
    ctl.currentPage.value = '020';
    await Future.delayed(const Duration(milliseconds: 50));
    expect(
      SharedPrefsCache.instance
          .getString(MushafSettingsController.pageKeyFor(MushafEdition.warshAzraq)),
      '020',
    );

    // Simulate app restart: drop controllers, keep the same prefs store.
    Get.reset();
    Get.put(MushafSettingsController(), permanent: true);
    final restarted = Get.find<MushafSettingsController>();
    expect(restarted.currentPage.value, '020');

    Get.reset();
  });

  test('invalid stored page is ignored', () async {
    SharedPreferences.setMockInitialValues({
      'mushaf_last_page_warsh': 'bogus',
    });
    SharedPrefsCache.init(await SharedPreferences.getInstance());
    Get.put(MushafSettingsController(), permanent: true);
    expect(Get.find<MushafSettingsController>().currentPage.value, isNull);
    Get.reset();
  });
}
