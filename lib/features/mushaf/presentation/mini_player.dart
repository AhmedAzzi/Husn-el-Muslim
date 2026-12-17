import 'package:material_ui/material_ui.dart';
import 'package:get/get.dart';
import 'package:small_husn_muslim/core/theme/husn_style.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/mushaf_audio_controller.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/mushaf_data_controller.dart';
import 'package:small_husn_muslim/features/mushaf/controllers/mushaf_settings_controller.dart';
import 'package:small_husn_muslim/features/mushaf/data/edition_reciters.dart';
import 'package:small_husn_muslim/features/mushaf/data/quran_store.dart';

/// Bottom mini-player shown only while mushaf audio is loading/playing,
/// mirroring Husn-el-Muslim's `_MushafMiniPlayer`: play/pause, speed,
/// skip-next, stop, live progress with seek, and error row.
class MushafMiniPlayer extends StatefulWidget {
  const MushafMiniPlayer({super.key});

  @override
  State<MushafMiniPlayer> createState() => _MushafMiniPlayerState();
}

class _MushafMiniPlayerState extends State<MushafMiniPlayer> {
  /// Slider drag value (0..1) while scrubbing; null otherwise so the live
  /// position drives the thumb without fighting the gesture.
  double? _dragValue;

  /// Player title without technical keys: surah name + ayah number.
  String _title(MushafAudioState audio, QuranStore? store) {
    final cur = store == null
        ? 'السورة ${audio.playingSurah} • الآية ${audio.playingAyah}'
        : '${store.surahName(audio.playingSurah)} • الآية ${audio.playingAyah}';
    if (audio.queueLabel.isNotEmpty) return '${audio.queueLabel} • $cur';
    return cur;
  }

  @override
  Widget build(BuildContext context) {
    final audioCtl = Get.find<MushafAudioController>();
    final data = Get.find<MushafDataController>();
    final settings = Get.find<MushafSettingsController>();
    return Obx(() {
      final audio = audioCtl.state.value;
      final store = data.store.value;
      if (!audio.active && !audio.isLoading) {
        return const SizedBox.shrink();
      }
      final reciter = EditionReciters.ofId(
          settings.edition.value, settings.reciterId.value);
      final loading = audio.isLoading && !audio.isPlaying;
      final err = audio.error;
      final isDark = Theme.of(context).brightness == Brightness.dark;
      // Burgundy accents turn muddy on dark cards — use gold there.
      final accent = isDark ? HusnTheme.gold : HusnTheme.primary;
      return Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  if (loading)
                    const SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else
                    IconButton(
                      icon: Icon(
                        audio.isPlaying
                            ? Icons.pause_circle_filled
                            : Icons.play_circle_filled,
                        color: accent,
                        size: 32,
                      ),
                      tooltip: audio.isPlaying ? 'إيقاف مؤقت' : 'تشغيل',
                      onPressed: () {
                        if (audio.isPlaying) {
                          audioCtl.pause();
                        } else {
                          audioCtl.resume();
                        }
                      },
                    ),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _title(audio, store),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: HusnTheme.fontFamily,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          [
                            if (audio.queueProgress != null)
                              audio.queueProgress!,
                            reciter.titleFor('ar'),
                            // APK `times` total for the queue (offline,
                            // bundled) — informational only; the highlight
                            // always follows the engine's currentIndex.
                            if (audio.totalDuration != null)
                              '≈ ${MushafAudioController.formatDuration(audio.totalDuration!)}',
                          ].join(' • '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: HusnTheme.fontFamily,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<double>(
                    tooltip: 'سرعة التلاوة',
                    initialValue: audio.speed,
                    onSelected: audioCtl.setSpeed,
                    itemBuilder: (_) => [
                      for (final s in MushafAudioController.speedPresets)
                        CheckedPopupMenuItem<double>(
                          value: s,
                          checked: (s - audio.speed).abs() < 0.001,
                          child: Text(
                            s == s.truncateToDouble()
                                ? '${s.toInt()}x'
                                : '${s}x',
                            style: const TextStyle(
                              fontFamily: HusnTheme.fontFamily,
                            ),
                          ),
                        ),
                    ],
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: accent.withValues(alpha: 0.4),
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        audio.speed == audio.speed.truncateToDouble()
                            ? '${audio.speed.toInt()}x'
                            : '${audio.speed}x',
                        style: TextStyle(
                          fontFamily: HusnTheme.fontFamily,
                          fontSize: 12,
                          color: accent,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  if (audio.hasQueue)
                    IconButton(
                      icon: const Icon(Icons.skip_previous_outlined),
                      tooltip: 'الآية السابقة',
                      onPressed: audioCtl.skipPrevious,
                    ),
                  if (audio.hasQueue)
                    IconButton(
                      icon: const Icon(Icons.skip_next_outlined),
                      tooltip: 'الآية التالية',
                      onPressed: audioCtl.skipNext,
                    ),
                  IconButton(
                    icon: const Icon(Icons.stop_circle_outlined),
                    tooltip: 'إيقاف',
                    onPressed: audioCtl.stop,
                  ),
                ],
              ),
              if (err != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.error_outline,
                        size: 16,
                        color: Colors.red,
                      ),
                      const SizedBox(width: 6),
                      const Expanded(
                        child: Text(
                          'تعذّر تشغيل الصوت',
                          style: TextStyle(
                            fontFamily: HusnTheme.fontFamily,
                            fontSize: 12,
                            color: Colors.red,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, size: 16),
                        tooltip: 'إغلاق',
                        visualDensity: VisualDensity.compact,
                        onPressed: audioCtl.stop,
                      ),
                    ],
                  ),
                ),
              _ProgressRow(
                dragValue: _dragValue,
                onDrag: (v) => setState(() => _dragValue = v),
                onSeekEnd: (v) {
                  final total = audioCtl.duration?.inMilliseconds ?? 0;
                  if (total > 0) {
                    audioCtl.seek(
                      Duration(milliseconds: (total * v).round()),
                    );
                  }
                  setState(() => _dragValue = null);
                },
              ),
            ],
          ),
        ),
      );
    });
  }
}

/// Progress line under the mini-player controls: time labels + a seekable
/// slider when the duration is known, otherwise a slim indeterminate bar.
class _ProgressRow extends StatelessWidget {
  const _ProgressRow({
    required this.dragValue,
    required this.onDrag,
    required this.onSeekEnd,
  });

  final double? dragValue;
  final ValueChanged<double> onDrag;
  final ValueChanged<double> onSeekEnd;

  @override
  Widget build(BuildContext context) {
    final ctl = Get.find<MushafAudioController>();
    return StreamBuilder<Duration?>(
      stream: ctl.durationStream,
      builder: (context, durSnap) {
        return StreamBuilder<Duration>(
          stream: ctl.positionStream,
          initialData: ctl.position,
          builder: (context, posSnap) {
            final total = durSnap.data?.inMilliseconds ??
                ctl.duration?.inMilliseconds ??
                0;
            final pos = posSnap.data ?? Duration.zero;
            if (total <= 0) {
              return const Padding(
                padding: EdgeInsets.only(top: 2),
                child: LinearProgressIndicator(minHeight: 2),
              );
            }
            final fraction = dragValue ??
                (pos.inMilliseconds / total).clamp(0.0, 1.0);
            return Row(
              children: [
                Text(
                  MushafAudioController.formatDuration(pos),
                  style: const TextStyle(
                    fontFamily: HusnTheme.fontFamily,
                    fontSize: 11,
                  ),
                ),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 2,
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 6,
                      ),
                      overlayShape: const RoundSliderOverlayShape(
                        overlayRadius: 12,
                      ),
                    ),
                    child: Slider(
                      value: fraction,
                      onChanged: onDrag,
                      onChangeEnd: onSeekEnd,
                    ),
                  ),
                ),
                Text(
                  MushafAudioController.formatDuration(
                    Duration(milliseconds: total),
                  ),
                  style: const TextStyle(
                    fontFamily: HusnTheme.fontFamily,
                    fontSize: 11,
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
