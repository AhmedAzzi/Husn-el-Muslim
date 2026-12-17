// Group-B sheet signatures used by this file (group B owns these files;
// WidgetRef params are dropped — sheets read GetX controllers internally):
//   reader_sheets.dart:
//     void showReaderBookmarksSheet(BuildContext context);
//     void showPageAudioSheet(BuildContext context, QuranStore store, String page);
//     void showHdPagesSheet(BuildContext context);
//   surah_sheets.dart:
//     void showSurahPickerSheet(BuildContext context, QuranStore store);
//   edition_sheets.dart:
//     void showEditionPickerSheet(BuildContext context);
// Group-C assumption (verified present):
//   detail/detail_sheet.dart declares `DetailSheet({super.key, initialTab = 0})`.

import 'dart:async';
import 'dart:io';
import 'dart:math';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:small_husn_muslim/core/navigation/main_destinations.dart';
import 'package:small_husn_muslim/core/navigation/main_nav_controller.dart';
import 'package:small_husn_muslim/core/theme/app_theme.dart';
import 'package:small_husn_muslim/core/theme/husn_style.dart';
import 'package:small_husn_muslim/core/widgets/app_drawer.dart';
import 'package:small_husn_muslim/core/widgets/husn_app_bar.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/edition_pack_controller.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/hd_pages_controller.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/mushaf_audio_controller.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/mushaf_bookmark_controller.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/mushaf_data_controller.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/mushaf_settings_controller.dart';
import 'package:small_husn_muslim/features/mushaf/data/edition.dart';
import 'package:small_husn_muslim/features/mushaf/data/markers.dart';
import 'package:small_husn_muslim/features/mushaf/data/models.dart';
import 'package:small_husn_muslim/features/mushaf/data/quran_store.dart';
import 'package:small_husn_muslim/features/mushaf/mushaf_theme.dart';

import 'detail/detail_sheet.dart';
import 'ayah_search_screen.dart';
import 'mini_player.dart';
import 'reader_sheets.dart';
import 'surah_sheets.dart';

void openWordSheet(
  BuildContext context,
  String key, {
  int initialTab = 0,
}) {
  final settings = Get.find<MushafSettingsController>();
  settings.selectedWord.value = key;
  showDialog(
    context: context,
    builder: (_) => DetailSheet(initialTab: initialTab),
  ).whenComplete(() {
    // Dismissing the dialog clears any highlight behind it.
    settings.selectedWord.value = null;
    settings.selectedMarker.value = null;
  });
}

/// Image-only mushaf reader: each page is its JPG with invisible
/// tappable word boxes. No Quran text is rendered; tapping a box
/// opens that word's detail sheet.
class ReaderPage extends StatefulWidget {
  const ReaderPage({super.key});

  @override
  State<ReaderPage> createState() => _ReaderPageState();
}

class _ReaderPageState extends State<ReaderPage> {
  /// Re-shows the beta notice on every arrival (the shell keeps this page
  /// alive in an IndexedStack, so initState runs only on the first visit).
  Worker? _navWorker;

  @override
  void initState() {
    super.initState();
    // Kick off the edition database load on first visit (no-op when
    // tests pre-seed data or a load is already in flight).
    try {
      Get.find<MushafDataController>().ensureLoaded();
    } catch (_) {}
    // Beta notice (dialog, post-first-frame like all inherited
    // reads here). Suppressed forever once the user checks the box;
    // otherwise it returns on every visit (see [_navWorker] below).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) showMushafBetaDialog(context);
    });
    try {
      if (Get.isRegistered<MainNavController>()) {
        final nav = Get.find<MainNavController>();
        _navWorker = ever<MainDestination>(nav.destination, (next) {
          // Direct call (no post-frame hop): goTo() only fires from user
          // gestures, never mid-build — same context as a button onPressed.
          if (next == MainDestination.quran && mounted) {
            unawaited(showMushafBetaDialog(context));
          }
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _navWorker?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = Get.find<MushafSettingsController>();
    final data = Get.find<MushafDataController>();
    final bookmarks = Get.find<MushafBookmarkController>();
    // App (global) theme, captured above the mushaf override below:
    // the drawer keeps following it while only the mushaf page follows
    // its own light / night theme.
    final ambientTheme = Theme.of(context);
    return Obx(() {
      final store = data.store.value;
      final storeError = data.storeError.value;
      final boxesError = data.boxesError.value;
      final loading = data.loading.value;
      final boxesReady = data.boxes.isNotEmpty;
      final full = settings.fullScreen.value;
      final ed = settings.edition.value;
      final mode = settings.themeMode.value;
      final dim = settings.dimOpacity.value;
      final pagesReady = data.pageListFor(ed).isNotEmpty;
      final current = settings.currentPage.value;
      final pageSaved = current != null && bookmarks.isPageSaved(current);
      // The mushaf follows its own display theme (light / night),
      // independent of the app-wide dark mode. Sheets, dialogs and the
      // mini-player opened from here inherit it via context.
      return Theme(
        data: mode.isDark ? darkTheme : lightTheme,
        child: SafeArea(
          child: Scaffold(
            // Only the global drawer: the reader's own drawer was removed
            // and its entries live in the Quran settings page. It is
            // re-themed to the ambient app theme so it does NOT inherit
            // the forced-light mushaf override.
            drawer: full
                ? null
                : Theme(data: ambientTheme, child: const AppDrawer()),
            appBar: full
                ? null
                : HusnAppBar(
                    title: ed.shortName,
                    // Per-page reading actions; riwaya + HD pages stay in
                    // the drawer while display (theme/dim) lives both here
                    // and in the Quran settings page.
                    actions: [
                      // Ayah search: offline full-text search over the
                      // light ayah index — works before the full word
                      // database finishes loading, jumps to the hit page.
                      IconButton(
                        icon: const Icon(Icons.search_outlined),
                        tooltip: 'بحث',
                        onPressed: () => Get.to(() => const AyahSearchScreen()),
                      ),
                      // Same dialogue as Husn's AppBar audio button: shared
                      // reciter + whole-page / whole-surah choices for the
                      // currently visible page.
                      IconButton(
                        icon: const Icon(Icons.volume_up_outlined),
                        tooltip: 'التلاوة',
                        onPressed: store == null || current == null
                            ? null
                            : () =>
                                showPageAudioSheet(context, store, current),
                      ),
                      // Surah picker: jump to a surah's first page.
                      IconButton(
                        icon: const Icon(Icons.format_list_numbered_outlined),
                        tooltip: 'السور',
                        onPressed: store == null
                            ? null
                            : () => showSurahPickerSheet(context, store),
                      ),
                      // Super bookmark hub (Husn mushaf_screen): toggle the
                      // visible page + jump to saved pages.
                      IconButton(
                        icon: Icon(
                          pageSaved
                              ? Icons.bookmark
                              : Icons.bookmark_add_outlined,
                        ),
                        tooltip: 'العلامات',
                        onPressed: () => showReaderBookmarksSheet(context),
                      ),
                      // Display: paper theme (light / night) +
                      // brightness reducer, without leaving the page.
                      IconButton(
                        icon: const Icon(Icons.brightness_6_outlined),
                        tooltip: 'المظهر',
                        onPressed: () => showMushafDisplaySheet(context),
                      ),
                      // Quick full-screen toggle (also in the drawer).
                      IconButton(
                        icon: const Icon(Icons.fullscreen),
                        tooltip: 'ملء الشاشة',
                        onPressed: () => settings.setFullScreen(true),
                      ),
                    ],
                  ),
            body: _FullscreenShell(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: !_isReaderReady(
                            boxesReady, pagesReady, loading, boxesError)
                        ? _ReaderLoadingState(
                            loading: loading,
                            boxesError: boxesError,
                            onRetry: () => data.ensureLoaded(),
                          )
                        : Stack(
                            children: [
                              Positioned.fill(
                                child: _ReaderBody(store: store),
                              ),
                              // Word data still loading in the
                              // background: thin progress pill on top —
                              // pages stay fully interactive. On failure
                              // it becomes a retry chip instead.
                              if (store == null)
                                Positioned(
                                  top: 8,
                                  left: 0,
                                  right: 0,
                                  child: Center(
                                    child: _DbBackgroundChip(
                                      error: storeError,
                                      onRetry: () => data.ensureStoreLoaded(),
                                    ),
                                  ),
                                ),
                              // Brightness reducer: black overlay over the
                              // pages (below chips/player). IgnorePointer
                              // so page swipes and word taps pass through.
                              if (dim > 0)
                                Positioned.fill(
                                  child: IgnorePointer(
                                    child: Container(
                                      color: Colors.black.withValues(alpha: dim),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                  ),
                  // Bottom mini-player while mushaf audio is loading/playing
                  // (Husn `_MushafMiniPlayer`).
                  const Positioned(
                    left: 12,
                    right: 12,
                    bottom: 12,
                    child: MushafMiniPlayer(),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    });
  }
}

/// Fast-path gate: the reader paints as soon as any page list exists
/// (generated fallback, light index, boxes, or store) — never waiting
/// on the 200+ MB word database. The spinner shows only when no page
/// can paint yet (undownloaded pack, corrupt assets).
bool _isReaderReady(
    bool boxesReady, bool pagesReady, bool loading, String? boxesError) {
  if (boxesReady || pagesReady) return true;
  if (boxesError != null) return false;
  return !loading;
}

/// Full-screen spinner / boxes-error retry shown only while no page
/// can paint yet (first install, corrupt assets).
class _ReaderLoadingState extends StatelessWidget {
  final bool loading;
  final String? boxesError;
  final VoidCallback onRetry;
  const _ReaderLoadingState({
    required this.loading,
    required this.boxesError,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    if (boxesError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'تعذر تحميل صفحات المصحف: $boxesError',
                textAlign: TextAlign.center,
                textDirection: TextDirection.rtl,
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: onRetry,
                child: const Text('إعادة المحاولة'),
              ),
            ],
          ),
        ),
      );
    }
    return const Center(
      child: CircularProgressIndicator(color: HusnTheme.primary),
    );
  }
}

/// Background word-database status pill over the live reader.
class _DbBackgroundChip extends StatelessWidget {
  final String? error;
  final VoidCallback onRetry;
  const _DbBackgroundChip({required this.error, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    if (error != null) {
      return GestureDetector(
        onTap: onRetry,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: const Color(0x991E1E28),
            borderRadius: BorderRadius.circular(16),
          ),
          child: const Text(
            'تعذر تحميل بيانات الكلمات — اضغط لإعادة المحاولة',
            style: TextStyle(color: Colors.white, fontSize: 12),
            textDirection: TextDirection.rtl,
          ),
        ),
      );
    }
    return Container(
      width: 120,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0x991E1E28),
        borderRadius: BorderRadius.circular(16),
      ),
      child: const LinearProgressIndicator(
        color: HusnTheme.gold,
        backgroundColor: Colors.white24,
        minHeight: 3,
      ),
    );
  }
}

/// Full-screen shell: the exit-fullscreen button shows when entering
/// full-screen mode, auto-hides after a few seconds, and reappears
/// every time a finger touches the screen.
class _FullscreenShell extends StatefulWidget {
  final Widget child;
  const _FullscreenShell({required this.child});

  @override
  State<_FullscreenShell> createState() => _FullscreenShellState();
}

class _FullscreenShellState extends State<_FullscreenShell> {
  static const _hideAfter = Duration(seconds: 3);
  bool _visible = false;
  Timer? _hideTimer;
  bool _wasFull = false;
  Worker? _fullWorker;

  @override
  void initState() {
    super.initState();
    final settings = Get.find<MushafSettingsController>();
    _wasFull = settings.fullScreen.value;
    _fullWorker = ever<bool>(settings.fullScreen, (now) {
      if (now && !_wasFull) {
        // Just entered: reveal immediately so the way out is
        // discoverable, then auto-hide on the usual timer.
        _reveal();
      } else if (!now) {
        _hideTimer?.cancel();
        if (_visible && mounted) setState(() => _visible = false);
      }
      _wasFull = now;
    });
  }

  @override
  void dispose() {
    _fullWorker?.dispose();
    _hideTimer?.cancel();
    super.dispose();
  }

  void _reveal() {
    _hideTimer?.cancel();
    if (mounted && !_visible) setState(() => _visible = true);
    _hideTimer = Timer(_hideAfter, () {
      if (mounted) setState(() => _visible = false);
    });
  }

  /// Reveal on finger-DOWN, not tap-release: a real fingertip always
  /// jitters past the tap slop, which starves onTap (release needs a
  /// perfectly still press) while onTapDown has already fired — the
  /// same reason word taps use onTapDown and keep working. Fires for
  /// swipes/zooms too (a press precedes them); the button then simply
  /// lingers for its 3 seconds.
  void _onTapDown(bool full) {
    if (!full) return;
    _reveal();
  }

  @override
  Widget build(BuildContext context) {
    final settings = Get.find<MushafSettingsController>();
    return Obx(() {
      final full = settings.fullScreen.value;
      return Stack(
        children: [
          GestureDetector(
            behavior: HitTestBehavior.translucent,
            // Down, not tap: word taps still open their sheets on top;
            // the button waits underneath and fades on its own timer.
            onTapDown: (_) => _onTapDown(full),
            child: widget.child,
          ),
          // Exit-fullscreen affordance: the app bar is hidden in
          // full-screen mode, so this is the way back out.
          if (full && _visible)
            Positioned(
              top: MediaQuery.paddingOf(context).top + 12,
              left: 12,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0x991E1E28),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: HusnTheme.gold.withValues(alpha: 0.45),
                    width: 1,
                  ),
                ),
                child: IconButton(
                  icon: const Icon(
                    Icons.fullscreen_exit,
                    color: MushafColors.goldLight,
                  ),
                  tooltip: 'خروج من ملء الشاشة',
                  onPressed: () => settings.setFullScreen(false),
                ),
              ),
            ),
        ],
      );
    });
  }
}

class _ReaderBody extends StatefulWidget {
  final QuranStore? store;
  const _ReaderBody({required this.store});

  @override
  State<_ReaderBody> createState() => _ReaderBodyState();
}

class _ReaderBodyState extends State<_ReaderBody> {
  PageController? _portraitController;
  PageController? _landscapeController;

  @override
  void dispose() {
    _portraitController?.dispose();
    _landscapeController?.dispose();
    super.dispose();
  }

  Widget _singlePage(
    Map<String, PageBoxes>? boxesMap,
    String page,
  ) {
    final pageBoxes = boxesMap?[page];
    if (pageBoxes == null) {
      // Boxes still parsing in the background: paint the page image
      // alone (no taps yet) instead of a spinner — first paint needs
      // zero JSON parsed.
      return _UnboxedPageImage(
        key: ValueKey('unboxed-$page'),
        page: page,
      );
    }
    if (pageBoxes.boxes.isEmpty) {
      return _MissingBoxes(page: page);
    }
    return PageImageView(
      // Fresh view (and fresh zoom/pan) per page: without
      // this, InteractiveViewer keeps the previous page's
      // transform and boxes drift away from the words.
      key: ValueKey('page-$page'),
      store: widget.store,
      page: page,
      boxes: pageBoxes,
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = Get.find<MushafSettingsController>();
    final data = Get.find<MushafDataController>();
    final audioCtl = Get.find<MushafAudioController>();
    return Obx(() {
      final Map<String, PageBoxes>? boxesMap =
          data.boxes.isEmpty ? null : data.boxes;
      // Pages resolve from the cheapest ready source: tap boxes first
      // (fast path), then the light index, then the published store,
      // then the generated fallback (`001..604`) — so the reader paints
      // before any JSON or database finishes loading.
      final lightPages = data.lightIndex.value?.pages;
      final pages = (boxesMap?.keys.toList() ??
              lightPages ??
              widget.store?.pages ??
              data.fallbackPages(settings.edition.value) ??
              const <String>[])
          .toList()
        ..sort();
      if (pages.isEmpty) {
        return const Center(child: Text('لا توجد صفحات'));
      }
      // Landscape = open-book spread (two pages side by side) at natural
      // aspect inside a vertical scroll view — never squeezed to fit.
      // Portrait keeps the single full-bleed leaf.
      final isLandscape =
          MediaQuery.of(context).orientation == Orientation.landscape;
      final spreadCount = (pages.length + 1) ~/ 2;
      final itemCount = isLandscape ? spreadCount : pages.length;

      final current = settings.currentPage.value;
      // Follows the recitation (Husn `_followAudio`): when the playing ayah
      // lives on another page, jump straight to it. The PageView sync below
      // moves the controller to [currentPage]. In landscape the
      // sync compares spread indices, so moving within the visible spread
      // updates the provider without a page jump.
      final audio = audioCtl.state.value;
      // Follows the recitation via the light ayah index (surah/ayah →
      // edition page) so it works before word data lands. The PageView
      // sync below moves the controller to [currentPage].
      final lightAyahs = data.lightIndex.value?.ayahs.values;
      if (audio.active && lightAyahs != null) {
        String? targetPage;
        for (final a in lightAyahs) {
          if (a.surah == audio.playingSurah && a.ayahApp == audio.playingAyah) {
            targetPage = a.page;
            break;
          }
        }
        if (targetPage != null &&
            targetPage != current &&
            pages.contains(targetPage)) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              settings.currentPage.value = targetPage;
            }
          });
        }
      }
      var currentIdx = current == null ? 0 : pages.indexOf(current);
      if (currentIdx < 0) currentIdx = 0;
      final initialIndex = isLandscape ? currentIdx ~/ 2 : currentIdx;

      // First launch: currentPage starts null and onPageChanged only
      // fires after a swipe, which left the AppBar audio/bookmark actions
      // disabled until the first pagination. Publish the page already on
      // screen so they work immediately (right page of the spread).
      if (current == null) {
        final resolved = pages[currentIdx];
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && settings.currentPage.value == null) {
            settings.currentPage.value = resolved;
          }
        });
      }

      // One controller per orientation so rotating never disposes the live
      // controller mid-build; the sync below jumps the (possibly stale)
      // controller to the spread holding [current].
      PageController controller;
      if (isLandscape) {
        _landscapeController ??=
            PageController(initialPage: initialIndex.clamp(0, spreadCount - 1));
        controller = _landscapeController!;
      } else {
        _portraitController ??= PageController(
            initialPage: initialIndex.clamp(0, pages.length - 1));
        controller = _portraitController!;
      }

      // Sync external page changes (e.g. restored state) with the PageView.
      if (controller.hasClients) {
        final viewed = controller.page?.round();
        if (viewed != null &&
            viewed >= 0 &&
            viewed < itemCount &&
            viewed != initialIndex) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && controller.hasClients) {
              controller.jumpToPage(initialIndex);
            }
          });
        }
      }

      final isZoomed = settings.pageZoomed.value;

      // Explicit RTL pagination (mushaf book feel): page 0 lays out
      // rightmost, swiping right (drag finger right) advances to the
      // next page. Independent of ambient Directionality. In landscape
      // the Row's first child lays out rightmost, so [rightPage] is read
      // first, then [leftPage] — spread k holds pages (2k, 2k+1).
      return Directionality(
        textDirection: TextDirection.rtl,
        child: PageView.builder(
          // Fresh PageView per orientation so itemCount/controller swap
          // cleanly instead of reusing stale scroll extents.
          key: ValueKey('reader-${isLandscape ? 'spread' : 'single'}'),
          controller: controller,
          scrollDirection: Axis.horizontal,
          reverse: false,
          itemCount: itemCount,
          physics: isZoomed
              ? const NeverScrollableScrollPhysics()
              : const PageScrollPhysics(),
          onPageChanged: (i) {
            final resolved = isLandscape ? pages[i * 2] : pages[i];
            settings.currentPage.value = resolved;
            settings.selectedWord.value = null;
            settings.selectedMarker.value = null;
            settings.pageZoomed.value = false;
          },
          itemBuilder: (context, index) {
            if (!isLandscape) {
              return _singlePage(boxesMap, pages[index]);
            }
            final rightIdx = index * 2;
            final leftIdx = rightIdx + 1;
            final rightPage = pages[rightIdx];
            final leftPage = leftIdx < pages.length ? pages[leftIdx] : null;
            return _landscapeSpread(boxesMap, rightPage, leftPage);
          },
        ),
      );
    });
  }

  /// Landscape spread: the two pages side by side, each half the width and
  /// as tall as its true page aspect dictates ([PageBoxes] dimensions), in
  /// a vertical scroll view. Nothing is ever squeezed: portrait-aspect
  /// pages always overflow a short landscape viewport, so the spread
  /// scrolls — only landscape scrolls; portrait stays full-bleed fit.
  /// Vertical scrolling never fights the horizontal page-turn PageView,
  /// and tap boxes keep aligning (image and boxes share the same box).
  Widget _landscapeSpread(
    Map<String, PageBoxes>? boxesMap,
    String rightPage,
    String? leftPage,
  ) {
    // Obx so paper/gap colors follow the mushaf theme without a swipe:
    // PageView caches built spreads, so the parent Obx rebuild alone
    // would not repaint the visible leaves.
    return Obx(() {
      final mode = Get.find<MushafSettingsController>().themeMode.value;
      return LayoutBuilder(
        builder: (context, c) {
        const gapW = 1.5;
        final pageW = (c.maxWidth - gapW) / 2;
        double heightFor(String? page) {
          final b = page == null ? null : boxesMap?[page];
          // Pre-boxes estimate (true page ratio lands with the boxes);
          // portrait mushaf leaves are ~1.42x taller than wide.
          if (b == null || b.w <= 0 || b.h <= 0) return pageW * 1.42;
          return pageW * b.h / b.w;
        }

        final rightH = heightFor(rightPage);
        final leftH = leftPage == null ? rightH : heightFor(leftPage);
        final contentH = max(rightH, leftH);
        Widget leaf(String? page, double h) {
          if (page == null) {
            return Container(
              width: pageW,
              height: contentH,
              color: mode.pageBackground,
            );
          }
          return SizedBox(
            width: pageW,
            height: h,
            child: _singlePage(boxesMap, page),
          );
        }

        return SingleChildScrollView(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              leaf(rightPage, rightH),
              Container(
                width: gapW,
                height: contentH,
                color: mode.isDark
                    ? HusnTheme.gold.withValues(alpha: 0.45)
                    : Colors.grey.withValues(alpha: 0.5),
              ),
              leaf(leftPage, leftH),
            ],
          ),
        );
        },
      );
    });
  }
}

class _MissingBoxes extends StatelessWidget {
  final String page;
  const _MissingBoxes({required this.page});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          'لا توجد صناديق كلمات معتمدة لهذه الصفحة ($page)',
          textAlign: TextAlign.center,
          style: Theme.of(
            context,
          ).textTheme.bodyLarge?.copyWith(color: MushafColors.muted),
        ),
      ),
    );
  }
}

/// Pre-boxes page leaf: the page image alone, painted from the
/// deterministic asset path before `page_boxes.json` finishes parsing.
/// No word taps yet — the parent swaps in [PageImageView] the moment
/// boxes land. HD and downloaded-pack overrides apply identically.
class _UnboxedPageImage extends StatefulWidget {
  final String page;
  const _UnboxedPageImage({super.key, required this.page});

  @override
  State<_UnboxedPageImage> createState() => _UnboxedPageImageState();
}

class _UnboxedPageImageState extends State<_UnboxedPageImage> {
  bool _missing = false;

  @override
  Widget build(BuildContext context) {
    if (_missing) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'حمّل حزمة المصحف لعرض هذه الصفحة',
            textAlign: TextAlign.center,
            textDirection: TextDirection.rtl,
            style: Theme.of(
              context,
            ).textTheme.bodyLarge?.copyWith(color: MushafColors.muted),
          ),
        ),
      );
    }
    final settings = Get.find<MushafSettingsController>();
    final hd = Get.find<HdPagesController>();
    final packs = Get.find<EditionPackController>();
    return Obx(() {
      final ed = settings.edition.value;
      // Subscribe to HD/pack progress so the leaf swaps to sharper
      // scans the moment they land on disk.
      hd.version.value;
      packs.version.value;
      final hdPath = hd.stateFor(ed).fileFor(widget.page);
      final data = Get.find<MushafDataController>();
      final packPath = hdPath == null
          ? packs
              .stateFor(ed)
              .pageFile(data.fallbackImageAsset(ed, widget.page))
          : null;
      final ImageProvider<Object> provider;
      if (hdPath != null) {
        provider = FileImage(File(hdPath));
      } else if (packPath != null) {
        provider = FileImage(File(packPath));
      } else {
        // Best-effort bundled asset (dev assets or a legacy APK that
        // still shipped them): missing assets fall back to the download
        // prompt via [_missing].
        provider =
            AssetImage(data.fallbackImageAsset(ed, widget.page));
      }
      final nightPage = settings.themeMode.value == MushafThemeMode.dark;
      final img = Image(
        image: provider,
        fit: BoxFit.fill,
        errorBuilder: (context, error, stack) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) setState(() => _missing = true);
          });
          return const SizedBox.shrink();
        },
      );
      return Container(
        color: settings.themeMode.value.pageBackground,
        child: nightPage
            ? ColorFiltered(
                colorFilter:
                    const ColorFilter.matrix(MushafText.nightPageMatrix),
                child: img,
              )
            : img,
      );
    });
  }
}

/// Mushaf page image with invisible tappable word boxes.
/// [store] is null while word data loads in the background:
/// pages stay viewable and word taps kick the load, opening the detail
/// sheet (which shows its own progress until the data lands).
class PageImageView extends StatefulWidget {
  final QuranStore? store;
  final String page;
  final PageBoxes boxes;
  const PageImageView({
    super.key,
    required this.store,
    required this.page,
    required this.boxes,
  });

  @override
  State<PageImageView> createState() => _PageImageViewState();
}

class _PageImageViewState extends State<PageImageView> {
  bool _imageMissing = false;
  bool _hdFailed = false;
  bool _packFailed = false;
  late final TransformationController _trans;
  bool _zoomed = false;

  @override
  void initState() {
    super.initState();
    _trans = TransformationController();
    _trans.addListener(_onZoomChanged);
  }

  void _onZoomChanged() {
    final zoomed = _trans.value.getMaxScaleOnAxis() > 1.05;
    if (zoomed != _zoomed) {
      setState(() => _zoomed = zoomed);
      Get.find<MushafSettingsController>().pageZoomed.value = zoomed;
    }
  }

  @override
  void dispose() {
    _trans.removeListener(_onZoomChanged);
    _trans.dispose();
    super.dispose();
  }

  /// Strict word-tap detection: a dialog opens only when the tap lands
  /// directly inside a valid word box. Taps on margins, gaps, ornaments
  /// (۞), or other non-word areas do nothing — they must never resolve
  /// to a neighboring word. The one exception is a tap landing inside
  /// an ayah-end marker spot ([markersSync]): it opens the sheet on
  /// the ayah tab with the gold circle on the marker itself.
  /// Box fractions map 1:1 onto the displayed page (image and boxes
  /// share dw/dh under BoxFit.fill), and the tap position arrives in
  /// the same child space even while pinch-zoomed, so inside-tests are
  /// exact on every page.
  void _tapWordAt(BuildContext context, Offset local, double dw, double dh) {
    final settings = Get.find<MushafSettingsController>();
    final data = Get.find<MushafDataController>();
    final store = widget.store;
    for (final b in widget.boxes.boxes) {
      final left = b.x * dw;
      final top = b.y * dh;
      final inside = local.dx >= left &&
          local.dx <= left + b.w * dw &&
          local.dy >= top &&
          local.dy <= top + b.h * dh;
      if (!inside) continue;
      if (store == null) {
        // Word data still loading: open the sheet (it shows progress
        // and fills in on arrival) and make sure the load is kicked.
        try {
          data.ensureStoreLoaded();
        } catch (_) {}
        settings.selectedMarker.value = null;
        openWordSheet(context, b.key, initialTab: 0);
        return;
      }
      if (store is PagedQuranStore) {
        // Kick the window + full payload fetch for every tap: a no-op
        // when cached, otherwise the sheet shows progress via
        // `isWordReady` until the payload lands.
        try {
          unawaited(data.ensureWordVisible(b.key));
        } catch (_) {}
        if (!store.windowContains(b.key)) {
          // Page painted from boxes before its payload window landed:
          // the sheet opens on progress.
          settings.selectedMarker.value = null;
          openWordSheet(context, b.key, initialTab: 0);
          return;
        }
      }
      // Inside a box: open only for a genuine word. Ornament marks own
      // no meaning and unknown keys resolve to nothing — never a dialog.
      final w = store.wordOf(b.key);
      if (w == null || w.text.trim() == '۞') continue;
      settings.selectedMarker.value = null;
      openWordSheet(context, b.key, initialTab: 0);
      return;
    }
    // Outside every word box: only an ayah-end marker spot may answer.
    // Radius is compared in display pixels (r is a page-height fraction).
    // Synchronous map (warmed at startup): taps must resolve instantly,
    // never wait on a loader.
    final markers =
        markersSync(settings.edition.value)?[widget.page] ?? const [];
    for (final m in markers) {
      final dist = (local - Offset(m.x * dw, m.y * dh)).distance;
      if (dist > m.r * dh) continue;
      if (store == null) {
        try {
          data.ensureStoreLoaded();
        } catch (_) {}
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'جاري تحميل بيانات الكلمات… أعد المحاولة بعد لحظات',
              textDirection: TextDirection.rtl,
            ),
            duration: Duration(seconds: 2),
          ),
        );
        return;
      }
      final keys = store.wordsOfAyah(m.ayahKey);
      if (keys.isEmpty) {
        if (store is PagedQuranStore) {
          try {
            unawaited(data.ensureWordVisible(m.ayahKey));
          } catch (_) {}
        }
        continue;
      }
      settings.selectedMarker.value = m;
      openWordSheet(context, keys.first, initialTab: 1);
      return;
    }
    // Anywhere else (margins, gaps, ornaments): deliberately do nothing.
  }

  @override
  Widget build(BuildContext context) {
    if (_imageMissing) {
      return _MissingImage(boxes: widget.boxes);
    }
    final settings = Get.find<MushafSettingsController>();
    final audioCtl = Get.find<MushafAudioController>();
    final hd = Get.find<HdPagesController>();
    final packs = Get.find<EditionPackController>();
    return Obx(() {
      // Recitation highlight: the engine's currentIndex (single source of
      // truth, like the Warsh APK's AyahPlayerProvider) drives `highlightKey`
      // (`'s:a'`); every word box of that ayah on this page paints gold.
      // Split parts share their ayah's key, so 4:44 stays lit across both
      // files. Word-tap selection stays paint-free (sheet context only).
      final highlightKey = audioCtl.state.value.highlightKey;
      // Marker highlight only on its own page.
      final marker = settings.selectedMarker.value;
      final markerHere =
          marker != null && marker.page == widget.page ? marker : null;
      // Paper theme (Warsh APK mechanism for night: inverted page
      // image). Purely visual — tap fractions and boxes are untouched,
      // and overlays (gold highlight) keep their colors.
      final mode = settings.themeMode.value;
      final nightPage = mode == MushafThemeMode.dark;
      // HD page file when the toggle is on and this page is cached
      // (same print/layout as bundled — boxes transfer unchanged).
      // HD state is per edition; every edition ships a published HD
      // bucket (R2 for Warsh, GitHub mirrors for Hafs/Asbahani).
      final ed = settings.edition.value;
      // Subscribe to HD/pack progress so the page swaps to sharper
      // scans (or pack images) the moment they land on disk.
      hd.version.value;
      packs.version.value;
      final hdPath = hd.stateFor(ed).fileFor(widget.page);
      // Downloaded pack image (on-demand editions): resolved from the
      // box asset path's basename, so pack layout never drifts from the
      // bundle layout.
      final packPath = packs.stateFor(ed).pageFile(widget.boxes.image);
      Widget pageImage() {
        // Prefer HD, then the edition pack; a corrupt file falls back
        // to the next tier once instead of showing the missing-image
        // notice.
        final ImageProvider<Object> provider;
        final bool useHd;
        final String? pack;
        if (hdPath != null && !_hdFailed) {
          useHd = true;
          pack = null;
          provider = FileImage(File(hdPath));
        } else if (packPath != null && !_packFailed) {
          useHd = false;
          pack = packPath;
          provider = FileImage(File(packPath));
        } else {
          useHd = false;
          pack = null;
          provider = AssetImage(widget.boxes.image);
        }
        final img = Image(
          image: provider,
          fit: BoxFit.fill,
          errorBuilder: (context, error, stack) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              setState(() {
                if (useHd) {
                  _hdFailed = true;
                } else if (pack != null) {
                  _packFailed = true;
                } else {
                  _imageMissing = true;
                }
              });
            });
            return const SizedBox.shrink();
          },
        );
        if (!nightPage) return img;
        return ColorFiltered(
          colorFilter:
              const ColorFilter.matrix(MushafText.nightPageMatrix),
          child: img,
        );
      }

      // Full-bleed leaf: the page fills the whole available width and
      // height. Box fractions map 1:1 onto the displayed page because
      // image and boxes share the same dw/dh.
      return Container(
        color: mode.pageBackground,
        child: LayoutBuilder(
          builder: (context, c) {
            final dw = c.maxWidth;
            final dh = c.maxHeight;
            return InteractiveViewer(
              transformationController: _trans,
              // Pan only while zoomed so PageView swipe wins otherwise.
              panEnabled: _zoomed,
              boundaryMargin: const EdgeInsets.all(120),
              minScale: 0.6,
              maxScale: 5.0,
              child: SizedBox(
                width: dw,
                height: dh,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: pageImage(),
                    ),
                    // Exact tap layer: only a tap directly inside a word
                    // box opens its sheet; taps anywhere else do nothing.
                    Positioned.fill(
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onTapDown: (d) =>
                            _tapWordAt(context, d.localPosition, dw, dh),
                        child: const SizedBox.expand(),
                      ),
                    ),
                    for (final b in widget.boxes.boxes)
                      Positioned(
                        left: b.x * dw,
                        top: b.y * dh,
                        width: b.w * dw,
                        height: b.h * dh,
                        child: IgnorePointer(
                          child: WordBoxTap(
                            // Gold while this box's ayah is being recited;
                            // word-tap selection stays paint-free.
                            isSelected: highlightKey != null &&
                                widget.store?.wordOf(b.key)?.ayahKey ==
                                    highlightKey,
                            onTap: () {},
                          ),
                        ),
                      ),
                    // Gold circle on the tapped ayah-end marker itself
                    // (no word box is highlighted with it).
                    if (markerHere != null)
                      Positioned(
                        left: markerHere.x * dw - markerHere.r * dh,
                        top: markerHere.y * dh - markerHere.r * dh,
                        width: markerHere.r * dh * 2,
                        height: markerHere.r * dh * 2,
                        child: const IgnorePointer(
                          child: MarkerHighlight(),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      );
    });
  }
}

class _MissingImage extends StatelessWidget {
  final PageBoxes boxes;
  const _MissingImage({required this.boxes});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          'صورة الصفحة غير مضمنة.\nأضف الملف ${boxes.image} إلى الأصول.',
          textAlign: TextAlign.center,
          textDirection: TextDirection.rtl,
          style: Theme.of(
            context,
          ).textTheme.bodyLarge?.copyWith(color: MushafColors.muted),
        ),
      ),
    );
  }
}

/// Circular gold highlight for a tapped ayah-end marker.
/// Rendered at the marker spot; mirrors the word-box highlight style.
class MarkerHighlight extends StatelessWidget {
  const MarkerHighlight({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: HusnTheme.gold.withValues(alpha: 0.35),
        border: Border.all(color: HusnTheme.gold, width: 2),
      ),
    );
  }
}

/// Invisible tap target; highlights gold only when selected.
class WordBoxTap extends StatelessWidget {
  final bool isSelected;
  final VoidCallback onTap;
  const WordBoxTap({super.key, required this.isSelected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: onTap,
      child: Container(
        decoration: isSelected
            ? BoxDecoration(
                color: HusnTheme.gold.withValues(alpha: 0.35),
                border: Border.all(color: HusnTheme.gold, width: 2),
                borderRadius: BorderRadius.circular(4),
              )
            : null,
      ),
    );
  }
}
