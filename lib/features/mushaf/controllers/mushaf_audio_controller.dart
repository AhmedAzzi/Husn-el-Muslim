import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:just_audio/just_audio.dart';

import '../data/edition_reciters.dart';
import '../data/warsh_reciters.dart';
import 'mushaf_data_controller.dart';
import 'mushaf_settings_controller.dart';
import 'warsh_cache.dart';

/// One ayah reference inside a playback queue. `part` is the APK's
/// split-ayah half (1, or 2 for 4:44, 20:86, 24:36, 24:42); every other
/// ayah has exactly one part. Parts of one ayah share the highlight key.
class QueueAya {
  const QueueAya(this.surah, this.ayah, {this.part = 1});
  final int surah;
  final int ayah;
  final int part;

  String get ayahKey => '$surah:$ayah';

  factory QueueAya.fromWarsh(WarshQueueAya q) =>
      QueueAya(q.surah, q.ayah, part: q.part);
}

/// Playback state for the mushaf reader, ported from quran_app's
/// Riverpod [StateNotifier] to GetX (same fields, same sync model).
///
/// Sync model (traced from the Warsh APK `AyahPlayerProvider`): one audio
/// source per ayah part in a gapless concatenating playlist; the engine's
/// `currentIndex` is the single source of truth for the highlighted ayah,
/// so seeking, pausing, skipping, or changing reciters can never desync
/// the highlight.
class MushafAudioState {
  const MushafAudioState({
    this.playingSurah = 0,
    this.playingAyah = 0,
    this.isLoading = false,
    this.isPlaying = false,
    this.error,
    this.queue = const [],
    this.queueIndex = 0,
    this.queueLabel = '',
    this.speed = 1.0,
    this.totalDuration,
  });

  final int playingSurah;
  final int playingAyah;
  final bool isLoading;
  final bool isPlaying;
  final String? error;
  final List<QueueAya> queue;
  final int queueIndex;
  final String queueLabel;
  final double speed;

  /// Sum of the APK per-ayah durations over the queue (null when the
  /// timings asset is unavailable or an ayah lacks a duration).
  final Duration? totalDuration;

  bool get active => playingSurah > 0;
  bool get hasQueue => queue.isNotEmpty;
  String? get queueProgress =>
      hasQueue ? '${queueIndex + 1} / ${queue.length}' : null;

  /// Key driving ayah highlight/follow: `'s:v'`, null when idle.
  /// Split parts share their ayah's key, so 4:44 stays highlighted
  /// across both files.
  String? get highlightKey =>
      active ? '$playingSurah:$playingAyah' : null;

  MushafAudioState copyWith({
    int? playingSurah,
    int? playingAyah,
    bool? isLoading,
    bool? isPlaying,
    String? error,
    bool clearError = false,
    List<QueueAya>? queue,
    int? queueIndex,
    String? queueLabel,
    double? speed,
    Duration? totalDuration,
    bool clearTotal = false,
  }) {
    return MushafAudioState(
      playingSurah: playingSurah ?? this.playingSurah,
      playingAyah: playingAyah ?? this.playingAyah,
      isLoading: isLoading ?? this.isLoading,
      isPlaying: isPlaying ?? this.isPlaying,
      error: clearError ? null : (error ?? this.error),
      queue: queue ?? this.queue,
      queueIndex: queueIndex ?? this.queueIndex,
      queueLabel: queueLabel ?? this.queueLabel,
      speed: speed ?? this.speed,
      totalDuration: clearTotal ? null : (totalDuration ?? this.totalDuration),
    );
  }
}

/// Mushaf audio playback, using the shared mushaf reciter selection
/// ([MushafSettingsController]).
///
/// Offline-first (like the APK's download manager): each ayah part plays
/// through a just_audio lock-caching source bound to its deterministic
/// cache file, so the first play streams while caching and every replay
/// is fully offline. Fully cached queues resolve straight to files.
class MushafAudioController extends GetxController {
  final state = const MushafAudioState().obs;

  AudioPlayer? _player;
  StreamSubscription<PlayerState>? _playerStateSub;
  StreamSubscription<int?>? _indexSub;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration?>? _durationSub;
  StreamSubscription<double>? _speedSub;

  final _positionCtl = StreamController<Duration>.broadcast();
  final _durationCtl = StreamController<Duration?>.broadcast();

  Duration _position = Duration.zero;
  Duration? _duration;

  Stream<Duration> get positionStream => _positionCtl.stream;
  Stream<Duration?> get durationStream => _durationCtl.stream;
  Duration get position => _position;
  Duration? get duration => _duration;

  static const speedPresets = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

  static String formatDuration(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  MushafSettingsController get _settings {
    if (Get.isRegistered<MushafSettingsController>()) {
      return Get.find<MushafSettingsController>();
    }
    throw StateError('MushafSettingsController not registered');
  }

  /// Active reciter for the current edition (Warsh / Asbahani GitHub
  /// hosts, everyayah Hafs hosts).
  MushafReciter get reciter => EditionReciters.ofId(
      _settings.edition.value, _settings.reciterId.value);

  Map<String, double>? _timings() {
    try {
      if (Get.isRegistered<MushafDataController>()) {
        final data = Get.find<MushafDataController>();
        final hit = data.timingsForReciter(reciter.timesKey);
        if (hit == null) {
          // Timings load lazily (never at reader startup): kick the
          // fetch so the next queue build is timed; this play uses an
          // untimed queue instead of waiting.
          unawaited(data.ensureTimings());
        }
        return hit;
      }
    } catch (_) {}
    return null;
  }

  AudioPlayer _ensure() {
    final p = _player ??= AudioPlayer();
    return p;
  }

  void _update(MushafAudioState Function(MushafAudioState) fn) {
    state.value = fn(state.value);
  }

  void _hookStreams(AudioPlayer p) {
    _playerStateSub ??= p.playerStateStream.listen((s) {
      final playing = s.playing;
      _update((st) => st.copyWith(
            isPlaying: playing,
            // Sound is out — never show a loading spinner from here on.
            isLoading: playing ? false : st.isLoading,
          ));
      if (s.processingState == ProcessingState.completed) {
        _onCompleted();
      }
    });
    _indexSub ??= p.currentIndexStream.listen((i) {
      final q = state.value.queue;
      if (i == null || q.isEmpty) return;
      if (i < 0 || i >= q.length) return;
      final aya = q[i];
      _update((st) => st.copyWith(
            queueIndex: i,
            playingSurah: aya.surah,
            playingAyah: aya.ayah,
          ));
    });
    _positionSub ??= p.positionStream.listen((pos) {
      _position = pos;
      if (!_positionCtl.isClosed) _positionCtl.add(pos);
      if (pos.inMilliseconds > 0 && state.value.isLoading) {
        _update((st) => st.copyWith(isLoading: false));
      }
    });
    _durationSub ??= p.durationStream.listen((d) {
      _duration = d;
      if (!_durationCtl.isClosed) _durationCtl.add(d);
    });
    _speedSub ??= p.speedStream.listen((s) {
      if (s > 0 && (s - state.value.speed).abs() > 0.001) {
        _update((st) => st.copyWith(speed: s));
      }
    });
  }

  int _gen = 0;
  bool _disposed = false;

  /// Plays one ayah (both halves for the APK-split long ayahs),
  /// replacing any active queue.
  Future<void> play(int surah, int ayah) async {
    final parts = buildWarshQueue(
      ayahKeys: ['$surah:$ayah'],
      durations: _timings(),
    );
    final items = parts.isEmpty
        ? [QueueAya(surah, ayah)]
        : [for (final p in parts) QueueAya.fromWarsh(p)];
    await playQueue(items, label: '');
  }

  /// Plays [ayahs] as one continuous recitation: one cached audio source
  /// per ayah part in a single gapless playlist (the APK's
  /// `ConcatenatingAudioSource` + `currentIndex` model). Tries the primary
  /// origin first, then the mirror origin, then plain (non-caching)
  /// streaming as a last resort — the offline cache file is the most
  /// fragile part on real devices (unwritable docs dir, partial file from
  /// a previous interrupted download, experimental `LockCaching` bugs),
  /// so a caching failure must never silence a streamable recitation.
  Future<void> playQueue(List<QueueAya> ayahs, {String label = ''}) async {
    if (ayahs.isEmpty) return;
    final r = reciter;
    final gen = ++_gen;
    final timings = _timings();
    _update((st) => st.copyWith(
          isLoading: true,
          clearError: true,
          clearTotal: true,
          queue: ayahs,
          queueIndex: 0,
          queueLabel: label,
          playingSurah: ayahs.first.surah,
          playingAyah: ayahs.first.ayah,
          totalDuration: warshQueueTotal(
            queue: [
              for (final a in ayahs)
                WarshQueueAya(a.surah, a.ayah, part: a.part),
            ],
            durations: timings,
          ),
        ));
    _position = Duration.zero;
    _duration = null;
    // Primary origin (caching), mirror origin (caching), then plain
    // streaming without touching the cache. Single-URL reciters (Hafs
    // everyayah: no mirror) dedupe to two distinct attempts.
    final attempts = <({bool mirror, bool cache})>[
      (mirror: false, cache: true),
      (mirror: true, cache: true),
      (mirror: false, cache: false),
      (mirror: true, cache: false),
    ];
    Object? lastError;
    for (final spec in attempts) {
      try {
        final p = _ensure();
        _hookStreams(p);
        // Clear a previous error state before re-loading (player-level
        // stop only — the controller-level stop() would bump [_gen] and
        // invalidate this load).
        try {
          await p.stop();
        } catch (_) {}
        final sources = await Future.wait([
          for (final a in ayahs)
            _sourceFor(r, a, mirror: spec.mirror, cache: spec.cache),
        ]);
        await p.setAudioSources(
          sources,
          initialIndex: 0,
          initialPosition: Duration.zero,
          preload: true,
        );
        if (gen != _gen) return; // superseded
        await p.setSpeed(state.value.speed);
        await p.play();
        if (gen != _gen) return;
        _update((st) => st.copyWith(isLoading: false, isPlaying: true));
        return;
      } catch (e) {
        lastError = e;
        debugPrint(
            '[mushaf-audio] ${r.id} mirror=${spec.mirror} cache=${spec.cache} '
            'failed: $e');
      }
    }
    if (gen != _gen) return;
    debugPrint('[mushaf-audio] all origins failed for ${r.id}: $lastError');
    _update((st) => st.copyWith(isLoading: false, error: 'audio_unavailable'));
  }

  /// Resolves one queue item: the offline file when cached, otherwise a
  /// caching stream bound to that file (first play downloads, replay is
  /// offline). With [cache] false, returns a plain network source without
  /// touching the filesystem. Throws when neither origin serves the file.
  Future<AudioSource> _sourceFor(
    MushafReciter r,
    QueueAya a, {
    required bool mirror,
    bool cache = true,
  }) async {
    final urls = r.buildUrls(a.surah, a.ayah, part: a.part);
    if (urls.isEmpty) throw StateError('no audio host for ${r.id}');
    final url = mirror && urls.length > 1 ? urls.last : urls.first;
    if (!cache) return AudioSource.uri(Uri.parse(url));
    final file = urls.first.split('/').last;
    try {
      final cacheFile = await WarshAudioCache.fileFor(r.id, file);
      if (await cacheFile.exists() && await cacheFile.length() > 0) {
        return AudioSource.uri(Uri.file(cacheFile.path));
      }
      // ignore: experimental_member_use
      return LockCachingAudioSource(
        Uri.parse(url),
        cacheFile: cacheFile,
      );
    } catch (_) {
      return AudioSource.uri(Uri.parse(url));
    }
  }

  Future<void> _onCompleted() async {
    await stop();
  }

  Future<void> toggle(int surah, int ayah) async {
    final st = state.value;
    if (st.isPlaying &&
        st.playingSurah == surah &&
        st.playingAyah == ayah) {
      await pause();
    } else if (!st.isPlaying &&
        st.playingSurah == surah &&
        st.playingAyah == ayah) {
      await resume();
    } else {
      await play(surah, ayah);
    }
  }

  Future<void> pause() async {
    try {
      await _player?.pause();
    } catch (_) {}
    _update((st) => st.copyWith(isPlaying: false));
  }

  Future<void> resume() async {
    try {
      await _ensure().play();
    } catch (_) {}
    if (state.value.active) _update((st) => st.copyWith(isPlaying: true));
  }

  Future<void> seek(Duration pos) async {
    if (!state.value.active) return;
    try {
      await _player?.seek(pos);
    } catch (_) {}
  }

  Future<void> setSpeed(double value) async {
    final v = value.clamp(0.5, 2.0);
    _update((st) => st.copyWith(speed: v));
    if (state.value.active) {
      try {
        await _ensure().setSpeed(v);
      } catch (_) {}
    }
  }

  /// Skips to the next ayah part in the queue (no-op when idle or on the
  /// last part — completion stops instead of looping).
  Future<void> skipNext() async {
    final st = state.value;
    if (!st.active || st.queue.isEmpty) return;
    try {
      await _player?.seekToNext();
    } catch (_) {}
  }

  /// Skips to the previous ayah part in the queue.
  Future<void> skipPrevious() async {
    final st = state.value;
    if (!st.active || st.queue.isEmpty) return;
    try {
      await _player?.seekToPrevious();
    } catch (_) {}
  }

  Future<void> stop() async {
    _gen++; // invalidate any in-flight load so it cannot resurrect state
    try {
      await _player?.stop();
    } catch (_) {}
    _position = Duration.zero;
    _duration = null;
    state.value = const MushafAudioState();
  }

  @override
  void onClose() {
    if (_disposed) return;
    _disposed = true;
    _playerStateSub?.cancel();
    _indexSub?.cancel();
    _positionSub?.cancel();
    _durationSub?.cancel();
    _speedSub?.cancel();
    _positionCtl.close();
    _durationCtl.close();
    _player?.dispose();
    _player = null;
    super.onClose();
  }

  static MushafAudioController get to => Get.find<MushafAudioController>();
}
