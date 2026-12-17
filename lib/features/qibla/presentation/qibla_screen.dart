import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:small_husn_muslim/core/widgets/husn_feedback_widgets.dart';
import 'package:geolocator/geolocator.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:vibration/vibration.dart';
import 'package:small_husn_muslim/core/utils/share_helper.dart';
import 'package:small_husn_muslim/core/utils/url_utils.dart';
import 'package:small_husn_muslim/core/widgets/app_drawer.dart';
import 'package:small_husn_muslim/core/widgets/husn_app_bar.dart';
import 'package:small_husn_muslim/features/prayer_times/controllers/prayer_times_logic.dart';
import 'package:small_husn_muslim/features/qibla/presentation/qibla_dial.dart';
import 'package:small_husn_muslim/features/qibla/services/qibla_service.dart';
import 'package:small_husn_muslim/l10n/app_localizations.dart';

/// Offline Qibla compass. Bearing is computed locally from the prayer location
/// (no API). Heading comes from the accelerometer + magnetometer streams.
///
/// Honest failure states — never a fake compass:
/// - location denied/unavailable → guidance + retry (falls back to the cached
///   prayer coordinates when they exist)
/// - sensors missing/silent for 5s → "compass unavailable" message
/// - magnetic interference → signal meter + calibration hint (figure-8 motion)
class QiblaScreen extends StatefulWidget {
  const QiblaScreen({super.key});

  @override
  State<QiblaScreen> createState() => _QiblaScreenState();
}

class _QiblaScreenState extends State<QiblaScreen> {
  double? _bearing;
  double? _distanceKm;
  double? _heading;
  double? _lat;
  double? _lon;
  bool _fromGps = false;
  double? _fieldUt;
  bool _wasAligned = false;
  String? _error;
  bool _locating = true;
  bool _sensorsDead = false;

  StreamSubscription<AccelerometerEvent>? _accelSub;
  StreamSubscription<MagnetometerEvent>? _magSub;

  // Low-pass gravity estimate + latest magnetic vector.
  double _gx = 0, _gy = 0, _gz = 9.81;
  double _mx = 0, _my = 0, _mz = 0;
  bool _hasMag = false;
  Timer? _sensorTimeout;

  // Batch 4 (perf-only): accel + magnetometer fire at ~50-100Hz each, and
  // every event rebuilt the full compass Scaffold. Sensor fusion still runs
  // per event (same heading values), but frames are capped at ~15Hz —
  // visually identical smoothness for a compass needle.
  int _lastUiUpdateMs = 0;
  static const int _minFrameIntervalMs = 66;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    double? lat;
    double? lon;
    var fromGps = false;
    try {
      final perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        await Geolocator.requestPermission();
      }
      final after = await Geolocator.checkPermission();
      if (after == LocationPermission.whileInUse ||
          after == LocationPermission.always) {
        final pos = await Geolocator.getCurrentPosition(
          locationSettings:
              const LocationSettings(accuracy: LocationAccuracy.low),
        ).timeout(const Duration(seconds: 10));
        lat = pos.latitude;
        lon = pos.longitude;
        fromGps = true;
      }
    } on TimeoutException {
      // Fall through to cached coordinates.
    } catch (_) {
      // Fall through to cached coordinates.
    }
    lat ??= PrayerTimesLogic().lat;
    lon ??= PrayerTimesLogic().lon;

    if (!mounted) return;
    if (lat == 0 && lon == 0) {
      setState(() {
        _locating = false;
        _error = AppLocalizations.of(context)!.qiblaNoLocation;
      });
      return;
    }
    setState(() {
      _bearing = QiblaService.bearing(lat!, lon!);
      _distanceKm = QiblaService.distanceKm(lat, lon);
      _lat = lat;
      _lon = lon;
      _fromGps = fromGps;
      _locating = false;
    });
    _listenSensors();
  }

  void _listenSensors() {
    _sensorTimeout = Timer(const Duration(seconds: 5), () {
      if (mounted && _heading == null) {
        setState(() => _sensorsDead = true);
      }
    });
    _accelSub = accelerometerEventStream().listen((e) {
      const alpha = 0.8;
      _gx = alpha * _gx + (1 - alpha) * e.x;
      _gy = alpha * _gy + (1 - alpha) * e.y;
      _gz = alpha * _gz + (1 - alpha) * e.z;
      _updateHeading();
    }, onError: (_) => _sensorFailed());
    _magSub = magnetometerEventStream().listen((e) {
      _mx = e.x;
      _my = e.y;
      _mz = e.z;
      _hasMag = true;
      _updateHeading();
    }, onError: (_) => _sensorFailed());
  }

  void _updateHeading() {
    if (!_hasMag || !mounted) return;
    final h = QiblaService.heading(_gx, _gy, _gz, _mx, _my, _mz);
    if (h == null) return;
    _heading =
        _heading == null ? h : QiblaService.smoothHeading(_heading!, h, 0.15);
    _fieldUt = QiblaService.fieldStrength(_mx, _my, _mz);
    _sensorsDead = false;
    // Edge-triggered alignment buzz (vibrates once when the Qibla swings
    // into the tolerance window, not on every sensor event).
    if (_bearing != null) {
      final aligned =
          QiblaService.isAligned(QiblaService.turnTo(_bearing!, _heading!));
      if (aligned && !_wasAligned) _buzzAligned();
      _wasAligned = aligned;
    }
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (nowMs - _lastUiUpdateMs < _minFrameIntervalMs) return;
    _lastUiUpdateMs = nowMs;
    setState(() {});
    _sensorTimeout?.cancel();
  }

  Future<void> _buzzAligned() async {
    try {
      if (await Vibration.hasVibrator() == true) {
        Vibration.vibrate(duration: 50);
      }
    } catch (_) {}
  }

  void _sensorFailed() {
    if (mounted) setState(() => _sensorsDead = true);
  }

  @override
  void dispose() {
    _accelSub?.cancel();
    _magSub?.cancel();
    _sensorTimeout?.cancel();
    super.dispose();
  }

  double? get _turn => (_bearing != null && _heading != null)
      ? QiblaService.turnTo(_bearing!, _heading!)
      : null;

  bool get _aligned => _turn != null && QiblaService.isAligned(_turn!);

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return SafeArea(
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        // Main section inside MainShell: drawer is the primary navigation
        // between sections — no Back button here.
        drawer: const AppDrawer(),
        appBar: HusnAppBar(title: loc.qiblaTitle),
        body: _locating
            ? const HusnLoading()
            : _error != null
                ? _message(_error!, Icons.location_off_rounded, isDark)
                : _sensorsDead && _heading == null
                    ? _message(loc.qiblaNoSensor,
                        Icons.compass_calibration_rounded, isDark,
                        extra: _bearingInfo(isDark, loc))
                    : SingleChildScrollView(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          children: [
                            QiblaDial(
                              headingDeg: _heading,
                              bearingDeg: _bearing,
                              turnDeg: _turn,
                              aligned: _aligned,
                              northLabel: loc.qiblaNorth,
                              isDark: isDark,
                            ),
                            const SizedBox(height: 16),
                            _statusBanner(isDark, loc),
                            const SizedBox(height: 12),
                            _bearingInfo(isDark, loc),
                            const SizedBox(height: 12),
                            if (_fieldUt != null) ...[
                              _signalCard(isDark, loc),
                              const SizedBox(height: 12),
                            ],
                            _locationCard(isDark, loc),
                            const SizedBox(height: 16),
                            Text(
                              loc.qiblaCalibrate,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  fontFamily: 'Amiri',
                                  color:
                                      isDark ? Colors.white54 : Colors.black54),
                            ),
                          ],
                        ),
                      ),
      ),
    );
  }

  /// Green "facing" banner when aligned, otherwise the turn instruction.
  Widget _statusBanner(bool isDark, AppLocalizations loc) {
    final turn = _turn;
    final aligned = _aligned;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: aligned
            ? const Color(0xFF22C55E).withValues(alpha: 0.15)
            : (isDark ? const Color(0xFF1A1A24) : Colors.white),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: aligned
              ? const Color(0xFF22C55E)
              : const Color(0xFFC2A36B).withValues(alpha: 0.5),
          width: 1.5,
        ),
      ),
      child: Text(
        turn == null
            ? '…'
            : (aligned
                ? loc.qiblaFacing
                : loc.qiblaTurn(turn.abs().toStringAsFixed(0),
                    turn > 0 ? loc.qiblaRight : loc.qiblaLeft)),
        textAlign: TextAlign.center,
        style: TextStyle(
          fontFamily: 'Amiri',
          fontSize: 18,
          fontWeight: FontWeight.bold,
          color: aligned
              ? const Color(0xFF16A34A)
              : const Color(0xFFD64463),
        ),
      ),
    );
  }

  Widget _bearingInfo(bool isDark, AppLocalizations loc) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1A1A24) : Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Text(loc.qiblaBearing(_bearing?.toStringAsFixed(1) ?? '…'),
              style: const TextStyle(
                  fontFamily: 'Amiri',
                  fontSize: 20,
                  fontWeight: FontWeight.bold)),
          if (_distanceKm != null)
            Text(loc.qiblaDistance(_distanceKm!.toStringAsFixed(0)),
                style: const TextStyle(fontFamily: 'Amiri', fontSize: 16)),
        ],
      ),
    );
  }

  /// Compass signal meter from the magnetometer field strength.
  Widget _signalCard(bool isDark, AppLocalizations loc) {
    final signal = QiblaService.signalQuality(_fieldUt!);
    final (dot, text) = switch (signal) {
      QiblaSignal.good => (const Color(0xFF22C55E), loc.qiblaSignalGood),
      QiblaSignal.fair => (const Color(0xFFF59E0B), loc.qiblaSignalFair),
      QiblaSignal.poor => (const Color(0xFFEF4444), loc.qiblaSignalPoor),
    };
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1A1A24) : Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(shape: BoxShape.circle, color: dot),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontFamily: 'Amiri', fontSize: 15),
            ),
          ),
        ],
      ),
    );
  }

  /// Fix source + coordinates with copy / share / open-in-map actions.
  Widget _locationCard(bool isDark, AppLocalizations loc) {
    final coords = _lat == null || _lon == null
        ? '…'
        : '${_lat!.toStringAsFixed(4)}, ${_lon!.toStringAsFixed(4)}';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1A1A24) : Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                _fromGps
                    ? Icons.gps_fixed_rounded
                    : Icons.location_on_outlined,
                size: 20,
                color: const Color(0xFFC2A36B),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _fromGps ? loc.qiblaSourceGps : loc.qiblaSourceSaved,
                  style: const TextStyle(
                      fontFamily: 'Amiri',
                      fontSize: 15,
                      fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            coords,
            textDirection: TextDirection.ltr,
            style: TextStyle(
              fontFamily: 'Amiri',
              fontSize: 15,
              color: isDark ? Colors.white70 : Colors.black54,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              IconButton(
                icon: const Icon(Icons.copy_outlined),
                tooltip: loc.ctCopy,
                onPressed: _lat == null
                    ? null
                    : () => ShareHelper.copyToClipboard(
                          context,
                          coords,
                          message: loc.ctCopied,
                        ),
              ),
              IconButton(
                icon: const Icon(Icons.share_outlined),
                tooltip: loc.ctShare,
                onPressed: _lat == null || _bearing == null
                    ? null
                    : () => ShareHelper.shareText(
                          '${loc.qiblaBearing(_bearing!.toStringAsFixed(1))} • '
                          '${loc.qiblaDistance(_distanceKm!.toStringAsFixed(0))} • '
                          '$coords',
                        ),
              ),
              IconButton(
                icon: const Icon(Icons.map_outlined),
                tooltip: loc.qiblaOpenMap,
                onPressed: _lat == null
                    ? null
                    : () => openURL(
                          'https://www.google.com/maps/dir/?api=1'
                          '&origin=${_lat!.toStringAsFixed(6)},${_lon!.toStringAsFixed(6)}'
                          '&destination=21.422487,39.826206',
                        ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _message(String text, IconData icon, bool isDark, {Widget? extra}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 64, color: Colors.grey),
            const SizedBox(height: 16),
            Text(text,
                textAlign: TextAlign.center,
                style: const TextStyle(fontFamily: 'Amiri', fontSize: 17)),
            if (extra != null) ...[const SizedBox(height: 16), extra],
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: () {
                setState(() {
                  _locating = true;
                  _error = null;
                });
                _init();
              },
              child: Text(AppLocalizations.of(context)!.qiblaRetry,
                  style: HusnText.body),
            ),
          ],
        ),
      ),
    );
  }
}
