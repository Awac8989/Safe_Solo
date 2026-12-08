import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';

import '../../../core/app_theme.dart';
import '../../../core/providers/app_provider.dart';
import '../../../services/pedometer_service.dart';
import '../../../services/vitality_arena_service.dart';
import '../../../services/watch_sync_manager.dart';
import '../../../services/wear_os_service.dart';

/// Nhóm 51: Buồng lái Tập luyện Trực tiếp (Chạy bộ / Đi bộ / Đạp xe)
/// tích hợp đếm bước chân, GPS (nếu có quyền), Pace, Calo, Nhịp tim Watch 5
/// và thanh Bảo vệ Chạy Một Mình SafeSolo (Giám sát té ngã + SOS 1 chạm).
Future<void> showLiveRunTrackerSheet(
  BuildContext context, {
  required void Function(WorkoutSessionModel session) onShareWorkoutToFeed,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => LiveRunTrackerSheet(onShareWorkoutToFeed: onShareWorkoutToFeed),
  );
}

class LiveRunTrackerSheet extends StatefulWidget {
  const LiveRunTrackerSheet({
    super.key,
    required this.onShareWorkoutToFeed,
  });

  final void Function(WorkoutSessionModel session) onShareWorkoutToFeed;

  @override
  State<LiveRunTrackerSheet> createState() => _LiveRunTrackerSheetState();
}

class _LiveRunTrackerSheetState extends State<LiveRunTrackerSheet> {
  String _activityType = 'RUN'; // RUN | WALK | CYCLE
  bool _isRunning = false;
  bool _isPaused = false;
  int _elapsedSec = 0;
  int _baselineSteps = 0;
  int _sessionSteps = 0;
  double _gpsDistanceKm = 0.0;
  Position? _lastPos;
  Timer? _tickTimer;
  StreamSubscription<Position>? _gpsSub;
  WorkoutSessionModel? _finishedSession;
  DateTime? _startedAt;
  final TextEditingController _areaCtrl = TextEditingController();

  @override
  void dispose() {
    _tickTimer?.cancel();
    _gpsSub?.cancel();
    _areaCtrl.dispose();
    super.dispose();
  }

  double get _effectiveDistanceKm {
    final strideKm = _sessionSteps * (_activityType == 'RUN' ? 0.00085 : 0.00072);
    return math.max(_gpsDistanceKm, strideKm);
  }

  int get _estimatedCalories {
    final factor = _activityType == 'RUN'
        ? 62.0
        : (_activityType == 'CYCLE' ? 42.0 : 48.0);
    final distCal = (_effectiveDistanceKm * factor).round();
    final timeCal = ((_elapsedSec / 60.0) * (_activityType == 'RUN' ? 9.0 : 5.0)).round();
    return math.max(distCal, timeCal);
  }

  String get _formattedElapsed {
    final m = (_elapsedSec ~/ 60).toString().padLeft(2, '0');
    final s = (_elapsedSec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  String get _formattedPace {
    final km = _effectiveDistanceKm;
    if (km < 0.02 || _elapsedSec < 5) return '--:--';
    final paceMin = (_elapsedSec / 60.0) / km;
    final whole = paceMin.floor();
    final sec = ((paceMin - whole) * 60).round().clamp(0, 59);
    return "$whole'${sec.toString().padLeft(2, '0')}\"";
  }

  void _startSession() {
    setState(() {
      _isRunning = true;
      _isPaused = false;
      _elapsedSec = 0;
      _baselineSteps = PedometerService.instance.steps;
      _sessionSteps = 0;
      _gpsDistanceKm = 0.0;
      _lastPos = null;
      _startedAt = DateTime.now();
      _finishedSession = null;
    });

    _tickTimer?.cancel();
    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _isPaused) return;
      final currentSteps = PedometerService.instance.steps;
      setState(() {
        _elapsedSec += 1;
        if (currentSteps >= _baselineSteps) {
          _sessionSteps = currentSteps - _baselineSteps;
        }
      });
    });

    if (!WatchSyncManager.kIsTesting) {
      unawaited(_attachGpsSafely());
    }
  }

  Future<void> _attachGpsSafely() async {
    try {
      final perm = await Geolocator.checkPermission();
      if (perm != LocationPermission.always && perm != LocationPermission.whileInUse) {
        return;
      }
      _gpsSub?.cancel();
      _gpsSub = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 8,
        ),
      ).listen((pos) {
        if (!mounted || _isPaused) return;
        if (_lastPos != null) {
          final meters = Geolocator.distanceBetween(
            _lastPos!.latitude,
            _lastPos!.longitude,
            pos.latitude,
            pos.longitude,
          );
          if (meters >= 3 && meters < 250) {
            setState(() => _gpsDistanceKm += meters / 1000.0);
          }
        }
        _lastPos = pos;
      });
    } catch (_) {
      // Fallback smoothly to pedometer stride estimation
    }
  }

  void _togglePause() {
    setState(() => _isPaused = !_isPaused);
  }

  Future<void> _finishAndSave(AppProvider provider) async {
    _tickTimer?.cancel();
    await _gpsSub?.cancel();
    _gpsSub = null;

    final endedAt = DateTime.now();
    final startedAt = _startedAt ?? endedAt.subtract(Duration(seconds: math.max(1, _elapsedSec)));
    final duration = math.max(1, _elapsedSec);
    final km = double.parse(_effectiveDistanceKm.toStringAsFixed(2));
    final pace = km > 0.01 ? double.parse(((duration / 60.0) / km).toStringAsFixed(2)) : 0.0;
    final hr = WatchSyncManager.instance.isConnected ? WearOsService.instance.heartRate : 0;

    final session = WorkoutSessionModel(
      id: 'wk_${endedAt.millisecondsSinceEpoch}',
      activityType: _activityType,
      startedAt: startedAt,
      endedAt: endedAt,
      durationSec: duration,
      steps: _sessionSteps,
      distanceKm: km,
      calories: _estimatedCalories,
      avgPaceMinPerKm: pace,
      avgHeartRate: hr,
      areaLabel: _areaCtrl.text.trim(),
      safetyShieldUsed: true,
    );

    await VitalityArenaService.instance.saveWorkoutSession(
      session,
      token: provider.authToken,
      userId: provider.user?.id,
    );

    if (mounted) {
      setState(() {
        _isRunning = false;
        _isPaused = false;
        _finishedSession = session;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? const Color(0xFF0F172A) : Colors.white;
    final cardBg = isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC);
    final borderCol = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final textPri = AppTheme.textPrimary(context);
    final textSec = AppTheme.textSecondary(context);
    final watchConnected = WatchSyncManager.instance.isConnected;
    final watchHr = watchConnected ? WearOsService.instance.heartRate : 0;

    return Container(
      key: const Key('live_run_tracker_sheet'),
      decoration: BoxDecoration(
        color: sheetBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            18,
            12,
            18,
            18 + MediaQuery.of(context).viewInsets.bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: borderCol,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Icon(Icons.directions_run_rounded, color: Color(0xFFF97316), size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Buồng lái Tập luyện SafeRun',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: textPri, fontSize: 17, fontWeight: FontWeight.w900),
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: textSec),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Sport mode selector
              if (!_isRunning && _finishedSession == null)
                Row(
                  children: [
                    _SportChip(
                      label: '🏃 Chạy bộ',
                      active: _activityType == 'RUN',
                      onTap: () => setState(() => _activityType = 'RUN'),
                    ),
                    const SizedBox(width: 8),
                    _SportChip(
                      label: '🚶 Đi bộ',
                      active: _activityType == 'WALK',
                      onTap: () => setState(() => _activityType = 'WALK'),
                    ),
                    const SizedBox(width: 8),
                    _SportChip(
                      label: '🚴 Đạp xe',
                      active: _activityType == 'CYCLE',
                      onTap: () => setState(() => _activityType = 'CYCLE'),
                    ),
                  ],
                ),
              const SizedBox(height: 12),

              // SafeSolo Run Safety Strip
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.35)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.shield_rounded, color: Color(0xFF10B981), size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Chạy một mình An toàn · Giám sát té ngã đang sẵn sàng',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: isDark ? const Color(0xFF6EE7B7) : const Color(0xFF047857),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    InkWell(
                      onTap: () {
                        Navigator.of(context).pop();
                        unawaited(
                          provider.triggerEmergencyIncident(
                            incidentType: 'SAFERUN_SOS',
                            details: 'SOS khẩn cấp trong buổi tập SafeRun',
                          ),
                        );
                      },
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEF4444),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Text(
                          'SOS',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Main Live Chronometer & Metrics
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: borderCol),
                ),
                child: Column(
                  children: [
                    Text(
                      _finishedSession != null
                          ? _finishedSession!.formattedDuration
                          : _formattedElapsed,
                      style: TextStyle(
                        color: textPri,
                        fontSize: 38,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.5,
                      ),
                    ),
                    Text(
                      _finishedSession != null
                          ? '🎉 Đã hoàn thành & lưu buổi tập!'
                          : (_isRunning
                              ? (_isPaused ? 'Đang tạm dừng' : 'Đang ghi nhận thời gian thực...')
                              : 'Sẵn sàng bắt đầu buổi tập'),
                      style: TextStyle(color: textSec, fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        _RunMetricTile(
                          label: 'Quãng đường',
                          value:
                              '${(_finishedSession?.distanceKm ?? _effectiveDistanceKm).toStringAsFixed(2)} km',
                          color: const Color(0xFF0EA5E9),
                        ),
                        _RunMetricTile(
                          label: 'Bước chân',
                          value: '${_finishedSession?.steps ?? _sessionSteps}',
                          color: const Color(0xFF10B981),
                        ),
                        _RunMetricTile(
                          label: 'Tốc độ',
                          value: _finishedSession?.formattedPace ?? _formattedPace,
                          color: const Color(0xFFF97316),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        _RunMetricTile(
                          label: 'Calo',
                          value: '${_finishedSession?.calories ?? _estimatedCalories} kcal',
                          color: const Color(0xFFEF4444),
                        ),
                        _RunMetricTile(
                          label: 'Nhịp tim',
                          value: watchHr > 0 ? '$watchHr BPM' : 'Chưa ghép Watch',
                          color: const Color(0xFFEC4899),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              if (_finishedSession == null) ...[
                TextField(
                  controller: _areaCtrl,
                  style: TextStyle(color: textPri, fontSize: 13),
                  decoration: InputDecoration(
                    hintText: 'Khu vực chạy (VD: Công viên Lê Văn Tám...)',
                    hintStyle: TextStyle(color: textSec, fontSize: 12.5),
                    prefixIcon: Icon(Icons.location_on_outlined, size: 18, color: textSec),
                    filled: true,
                    fillColor: cardBg,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: borderCol),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: borderCol),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
              ],

              // Bottom Control Buttons
              if (_finishedSession != null) ...[
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    key: const Key('run_tracker_share_feed_btn'),
                    onPressed: () {
                      final sess = _finishedSession!;
                      Navigator.of(context).pop();
                      widget.onShareWorkoutToFeed(sess);
                    },
                    icon: const Icon(Icons.campaign_rounded, size: 19),
                    label: const Text(
                      'Chia sẻ Thành tích lên Bảng tin',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                  ),
                ),
              ] else if (!_isRunning) ...[
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    key: const Key('run_tracker_start_btn'),
                    onPressed: _startSession,
                    icon: const Icon(Icons.play_arrow_rounded, size: 22),
                    label: const Text(
                      'Bắt đầu tập luyện',
                      style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFF97316),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                  ),
                ),
              ] else ...[
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _togglePause,
                        icon: Icon(_isPaused ? Icons.play_arrow_rounded : Icons.pause_rounded),
                        label: Text(
                          _isPaused ? 'Tiếp tục' : 'Tạm dừng',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton.icon(
                        key: const Key('run_tracker_finish_btn'),
                        onPressed: () => _finishAndSave(provider),
                        icon: const Icon(Icons.flag_rounded, size: 18),
                        label: const Text(
                          'Kết thúc & Lưu',
                          style: TextStyle(fontWeight: FontWeight.w900),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF10B981),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SportChip extends StatelessWidget {
  const _SportChip({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),
          decoration: BoxDecoration(
            color: active
                ? const Color(0xFFF97316)
                : (isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9)),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: active ? Colors.white : AppTheme.textPrimary(context),
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }
}

class _RunMetricTile extends StatelessWidget {
  const _RunMetricTile({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: color, fontSize: 14, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppTheme.textSecondary(context),
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
