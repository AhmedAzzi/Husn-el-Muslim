import 'package:material_ui/material_ui.dart';
import 'package:small_husn_muslim/core/widgets/husn_feedback_widgets.dart';
import 'package:get/get.dart';

import '../../../../core/l10n/l10n.dart';
import '../../../../core/theme/husn_style.dart';
import '../../../../core/widgets/husn_app_bar.dart';
import '../../data/models/khatma_models.dart';
import '../../domain/services/khatma_service.dart';
import '../controllers/nakhtem_controller.dart';

/// Shows all khatmas (active, paused, completed) and lets the user switch /
/// resume / pause / finish a pass.
class KhatmaBoardScreen extends StatefulWidget {
  const KhatmaBoardScreen({super.key});

  @override
  State<KhatmaBoardScreen> createState() => _KhatmaBoardScreenState();
}

class _KhatmaBoardScreenState extends State<KhatmaBoardScreen> {
  // Perf-only: create the combined future once so parent rebuilds do not
  // re-issue the same DB reads. Refresh still works because setState after
  // setActive rebuilds list content from the same future identity... plus
  // explicit refresh below re-creates it.
  late Future<List<dynamic>> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<List<dynamic>> _load() {
    final service = Get.find<KhatmaService>();
    return Future.wait([service.all(), service.active()]);
  }

  void _refresh() {
    setState(() {
      _future = _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final service = Get.find<KhatmaService>();
    final l = L10n.of(khatmaLang());

    return Directionality(
      textDirection: TextDirection.rtl,
      child: SafeArea(
        child: Scaffold(
          backgroundColor: Theme.of(context).scaffoldBackgroundColor,
          appBar: HusnAppBar.back(title: l.t('khatma')),
          body: FutureBuilder<List<dynamic>>(
            future: _future,
            builder: (context, snap) {
              if (!snap.hasData) {
                return const HusnLoading();
              }
              final list = (snap.data![0] as List).cast<Khatma>();
              final active = snap.data![1] as Khatma?;
              if (list.isEmpty) {
                return Center(child: Text(l.t('no_khatma')));
              }
              return ListView.builder(
                padding: const EdgeInsets.symmetric(vertical: 8),
                itemCount: list.length,
                itemBuilder: (context, i) {
                  final k = list[i];
                  final isActive = k.id == active?.id;
                  final dark =
                      Theme.of(context).brightness == Brightness.dark;
                  final badgeColor = k.isCompleted
                      ? Colors.green
                      : isActive
                          ? HusnTheme.gold
                          : Colors.grey;
                  final badgeLabel = k.isCompleted
                      ? 'مكتملة'
                      : isActive
                          ? 'النشطة'
                          : (k.status == KhatmaStatus.paused
                              ? 'مؤجلة'
                              : 'جاهزة');
                  final pct = (k.versesRead / 6236).clamp(0.0, 1.0);
                  return Container(
                    margin: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: dark ? const Color(0xFF1E1E28) : Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: isActive
                            ? HusnTheme.gold.withValues(alpha: 0.55)
                            : (dark
                                ? Colors.white.withValues(alpha: 0.06)
                                : Colors.black.withValues(alpha: 0.05)),
                        width: isActive ? 1.4 : 1,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black
                              .withValues(alpha: dark ? 0.25 : 0.05),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () async {
                        if (!k.isCompleted) {
                          await service.setActive(k.id);
                          await Get.find<NakhtemController>().refresh();
                          _refresh();
                        }
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: HusnTheme.gold
                                        .withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Icon(
                                    k.isCompleted
                                        ? Icons.task_alt_outlined
                                        : Icons.menu_book_outlined,
                                    size: 20,
                                    color: isActive
                                        ? HusnTheme.gold
                                        : Theme.of(context).iconTheme.color,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    k.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontFamily: HusnTheme.fontFamily,
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: badgeColor.withValues(alpha: 0.13),
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color: badgeColor.withValues(alpha: 0.4),
                                    ),
                                  ),
                                  child: Text(
                                    badgeLabel,
                                    style: TextStyle(
                                      fontFamily: HusnTheme.fontFamily,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      color: badgeColor,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: LinearProgressIndicator(
                                value: pct,
                                minHeight: 7,
                                backgroundColor: dark
                                    ? Colors.white10
                                    : Colors.black.withValues(alpha: 0.07),
                                valueColor:
                                    const AlwaysStoppedAnimation<Color>(
                                  HusnTheme.gold,
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _subtitle(k),
                              style: TextStyle(
                                fontFamily: HusnTheme.fontFamily,
                                fontSize: 13,
                                color: dark ? Colors.white60 : Colors.black54,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }

  String _subtitle(Khatma k) {
    final status = k.isCompleted
        ? 'مكتملة'
        : (k.status == KhatmaStatus.paused ? 'مؤجلة' : 'نشطة');
    return '$status • ${k.versesRead} آية';
  }
}
