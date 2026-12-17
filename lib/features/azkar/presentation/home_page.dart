import 'package:material_ui/material_ui.dart';
import 'package:small_husn_muslim/core/widgets/husn_feedback_widgets.dart';
import 'package:get/get.dart';
import 'package:just_audio/just_audio.dart';
import 'package:small_husn_muslim/core/navigation/main_nav_helper.dart';
import 'package:small_husn_muslim/core/services/notification_service.dart';
import 'package:small_husn_muslim/features/prayer_times/services/prayer_notification_helper.dart';
import 'package:small_husn_muslim/core/constants/strings.dart';
import 'package:small_husn_muslim/core/constants/notification_ids.dart';
import 'package:small_husn_muslim/core/utils/audio_utils.dart';
import 'package:small_husn_muslim/features/azkar/presentation/azkar_details_screen.dart';
import 'package:small_husn_muslim/features/fajr_challenge/presentation/fajr_challenge_screen.dart';
import 'package:small_husn_muslim/core/widgets/app_drawer.dart';
import 'package:small_husn_muslim/core/widgets/husn_app_bar.dart';
import 'package:small_husn_muslim/features/azkar/controllers/azkar_controller.dart';
import 'package:small_husn_muslim/core/utils/l10n_ext.dart';

class MyHomePageScreen extends StatefulWidget {
  /// Kept for backward compatibility. Inside [MainShell] every main section
  /// always shows the drawer and never a Back button; secondary pushes of
  /// this screen (none currently) would still render without a drawer only
  /// if explicitly requested via [isHomeScreen] = false.
  final bool isRoot;
  final bool isHomeScreen;
  final bool isDarkMode;

  const MyHomePageScreen({
    super.key,
    this.isRoot = true,
    this.isHomeScreen = true,
    this.isDarkMode = true,
  });

  @override
  MyHomePageScreenState createState() => MyHomePageScreenState();
}

class MyHomePageScreenState extends State<MyHomePageScreen> {
  final AzkarController _azkarController = Get.put(AzkarController());
  final _player = AudioPlayer();
  final TextEditingController searchController = TextEditingController();
  final FocusNode searchFocusNode = FocusNode();
  bool toggle = true;

  @override
  void dispose() {
    _player.dispose();
    searchController.dispose();
    searchFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Build the main scaffold content
    Widget scaffoldContent = SafeArea(
      child: Scaffold(
        appBar: HusnAppBar(
          // Main section inside MainShell: the drawer hamburger opens the
          // primary navigation. No Back button between main sections.
          title: toggle ? context.loc.navAdhkar : null,
          titleWidget: toggle
              ? null
              : Container(
                  height: 40,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: TextField(
                    controller: searchController,
                    focusNode: searchFocusNode,
                    autofocus: true,
                    onChanged: (value) {
                      _azkarController.updateSearchQuery(value);
                    },
                    decoration: InputDecoration(
                      hintStyle: TextStyle(
                        color: Colors.white.withValues(alpha: 0.6),
                        fontFamily: fontFamily,
                        fontSize: 16,
                      ),
                      hintText: search,
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 15, vertical: 8),
                    ),
                    style: const TextStyle(
                      color: Colors.white,
                      fontFamily: 'Amiri',
                      fontSize: 18,
                    ),
                  ),
                ),
          actions: toggle ? _toggleSearchIcon() : _clearSearchAction(),
        ),
          drawer: const AppDrawer(),
          body: Obx(() {
            if (_azkarController.isLoading.value) {
              return const HusnLoading();
            }

            final list = _azkarController.filteredAzkarList;
            if (list.isEmpty) {
              return Center(
                child: Text(
                  context.loc.azEmpty,
                  style: TextStyle(fontFamily: fontFamily, fontSize: 18),
                ),
              );
            }

            return ListView.builder(
              itemCount: list.length,
              itemBuilder: (context, index) {
                final azkar = list[index];
                return Column(
                  children: [
                    ListTile(
                      trailing: IconButton(
                        icon: const Icon(Icons.headset_mic_sharp),
                        onPressed: () {
                          setupAudioPlayer(_player, azkar.audio);

                          Get.dialog(
                            Directionality(
                              textDirection: TextDirection.rtl,
                              child: AlertDialog(
                                title: Text(
                                  azkar.category,
                                  style: TextStyle(
                                    fontFamily: fontFamily,
                                    fontSize: fontSize24d,
                                  ),
                                ),
                                content: Row(
                                  children: [
                                    Expanded(
                                      flex: 4,
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 20),
                                        child: progressBar(_player),
                                      ),
                                    ),
                                    Expanded(
                                      flex: 1,
                                      child: playbackControlButton(_player),
                                    ),
                                  ],
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () {
                                      _player.stop();
                                      Get.back();
                                    },
                                    child: Text(
                                      leave,
                                      style: TextStyle(
                                        fontSize: fontSize18d,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ).then((value) => _player.stop());
                        },
                      ),
                      leading: const Icon(Icons.ac_unit_sharp),
                      title: Text(
                        azkar.category,
                        style: TextStyle(
                          fontSize: fontSize18d,
                          fontFamily: fontFamily,
                        ),
                      ),
                      onTap: () async {
                        await Get.to(
                          () => AzkarDetailsScreen(azkarInfo: azkar),
                        )?.then((value) => _azkarController.loadAzkarData());
                      },
                    ),
                    const Divider(height: 1, thickness: 0.3)
                  ],
                );
              },
            );
          }),
      ),
    );

    return scaffoldContent;
  }

  @override
  void initState() {
    super.initState();
    _initializeNotifications();
  }

  void _initializeNotifications() {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final pendingPayload = NotificationService().pendingPayload;
      if (pendingPayload != null) {
        if (pendingPayload == 'Fajr_Challenge') {
          Get.to(() => const FajrChallengeScreen());
        } else if (pendingPayload == NotificationIds.morningAdhkarPayload ||
            pendingPayload == NotificationIds.eveningAdhkarPayload ||
            pendingPayload == NotificationIds.wakeupAdhkarPayload ||
            pendingPayload == NotificationIds.sleepAdhkarPayload ||
            pendingPayload == NotificationIds.afterPrayerAdhkarPayload) {
          NotificationService().handleAdhkarNotification(pendingPayload);
        }
        NotificationService().pendingPayload = null;
      }

      final pendingScreen = await PrayerNotificationHelper.getPendingScreen();
      if (pendingScreen != null) {
        if (pendingScreen == 'prayer_times') {
          MainNavHelper.goToMawaqit();
        } else if (pendingScreen == 'adhkar_after_prayer') {
          NotificationService().handleAdhkarNotification(
              NotificationIds.afterPrayerAdhkarPayload);
        } else if (pendingScreen == 'adhkar_sleep') {
          NotificationService().handleAdhkarNotification(
              NotificationIds.sleepAdhkarPayload);
        }
      }
    });
  }

  List<Widget> _clearSearchAction() {
    // Single button: clears the query while text is present, exits search
    // mode once the field is already empty (previously two ✕ buttons
    // showed side by side whenever a query was present).
    return [
      Obx(() {
        final hasQuery = _azkarController.searchQuery.isNotEmpty;
        return IconButton(
          icon: Icon(hasQuery ? Icons.clear : Icons.close),
          onPressed: () {
            searchController.clear();
            _azkarController.clearSearch();
            if (!hasQuery) setState(() => toggle = true);
          },
        );
      }),
    ];
  }

  List<Widget> _toggleSearchIcon() {
    return [
      Padding(
        padding: const EdgeInsets.all(8.0),
        child: IconButton(
          icon: const Icon(Icons.search),
          onPressed: () => setState(() {
            toggle = false;
          }),
        ),
      ),
    ];
  }
}
