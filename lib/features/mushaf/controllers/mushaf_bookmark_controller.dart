import 'package:get/get.dart';

import '../../../core/services/shared_prefs_cache.dart';
import '../data/edition.dart';
import 'mushaf_settings_controller.dart';

/// Offline bookmark stores, ported from quran_app `data/bookmarks.dart`
/// (Hive → [SharedPrefsCache]).
///
/// Word keys (`s:a:w`) mean different words in different editions, so each
/// edition gets its own key (Warsh keeps the legacy keys; newer editions
/// use suffixed keys). Page bookmarks keep insertion order (newest first)
/// for the sheet list; the set drives the AppBar icon.
class MushafBookmarkController extends GetxController {
  String _wordsKey(MushafEdition ed) =>
      ed == MushafEdition.warshAzraq ? 'mushaf_words' : 'mushaf_words_${ed.id}';

  String _pagesKey(MushafEdition ed) =>
      ed == MushafEdition.warshAzraq ? 'mushaf_pages' : 'mushaf_pages_${ed.id}';

  MushafEdition get _current {
    try {
      if (Get.isRegistered<MushafSettingsController>()) {
        return Get.find<MushafSettingsController>().edition.value;
      }
    } catch (_) {}
    return MushafEdition.warshAzraq;
  }

  /// Membership sets for the current edition (rebuild on edition switch).
  final wordBookmarks = RxSet<String>({});
  final pageBookmarkSet = RxSet<String>({});

  /// Insertion order (newest first) for the sheet list.
  final pageBookmarkOrder = RxList<String>([]);

  @override
  void onInit() {
    super.onInit();
    _load(_current);
    try {
      if (Get.isRegistered<MushafSettingsController>()) {
        ever(Get.find<MushafSettingsController>().edition, _load);
      }
    } catch (_) {}
  }

  void _load(MushafEdition ed) {
    try {
      final prefs = SharedPrefsCache.instance;
      final words = prefs.getStringList(_wordsKey(ed)) ?? const [];
      wordBookmarks.assignAll(words.toSet());
      final pages = prefs.getStringList(_pagesKey(ed)) ?? const [];
      pageBookmarkOrder.assignAll(pages);
      pageBookmarkSet.assignAll(pages.toSet());
    } catch (_) {
      wordBookmarks.clear();
      pageBookmarkSet.clear();
      pageBookmarkOrder.clear();
    }
  }

  Future<void> _persistWords(MushafEdition ed) async {
    try {
      await SharedPrefsCache.instance
          .setStringList(_wordsKey(ed), wordBookmarks.toList());
    } catch (_) {}
  }

  Future<void> _persistPages(MushafEdition ed) async {
    try {
      await SharedPrefsCache.instance
          .setStringList(_pagesKey(ed), pageBookmarkOrder.toList());
    } catch (_) {}
  }

  bool isWordSaved(String wordKey) => wordBookmarks.contains(wordKey);

  Future<void> toggleWord(String wordKey) async {
    final ed = _current;
    if (wordBookmarks.contains(wordKey)) {
      wordBookmarks.remove(wordKey);
    } else {
      wordBookmarks.add(wordKey);
    }
    await _persistWords(ed);
  }

  bool isPageSaved(String page) => pageBookmarkSet.contains(page);

  /// Toggles a whole-page bookmark. Returns true when added.
  Future<bool> togglePage(String page) async {
    final ed = _current;
    if (pageBookmarkSet.contains(page)) {
      pageBookmarkOrder.remove(page);
      pageBookmarkSet.assignAll(pageBookmarkOrder.toSet());
      await _persistPages(ed);
      return false;
    }
    pageBookmarkOrder.insert(0, page);
    pageBookmarkSet.assignAll(pageBookmarkOrder.toSet());
    await _persistPages(ed);
    return true;
  }

  Future<void> removePage(String page) async {
    final ed = _current;
    pageBookmarkOrder.remove(page);
    pageBookmarkSet.assignAll(pageBookmarkOrder.toSet());
    await _persistPages(ed);
  }

  List<String> get orderedPages => pageBookmarkOrder.toList();

  static MushafBookmarkController get to =>
      Get.find<MushafBookmarkController>();
}
