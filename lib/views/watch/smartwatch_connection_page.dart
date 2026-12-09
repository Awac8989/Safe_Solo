import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart' show openAppSettings;
import 'package:provider/provider.dart';

import '../../core/app_theme.dart';
import '../../core/providers/app_provider.dart';
import '../../models/watch_protocol.dart';
import '../../services/fall_fusion_engine.dart';
import '../../services/pedometer_service.dart';
import '../../services/solo_health_guardian_service.dart';
import '../../services/stroke_defense_service.dart';
import '../../services/stroke_timelock_service.dart';
import '../../services/watch_hardware_sensor_service.dart';
import '../../services/watch_sync_manager.dart';
import '../../services/wear_os_service.dart';
import '../friends/universal_qr_scanner_screen.dart';
import 'widgets/add_smartwatch_sheet.dart';
import 'widgets/watch5_real_health_cards.dart';

/// ============================================================================
/// SAFESOLO - SMARTWATCH CONNECTION & REAL HEALTH DASHBOARD (PHONE UI)
/// - Tự động đồng bộ theo Theme Sáng/Tối (AppTheme / AppDarkColors)
/// - 3 Tab sạch, dữ liệu 100% từ cảm biến thật (Watch 5 & Phone)
/// - Không giả lập số đo, không nút "Phát ngã thử", không modal nhập IP thủ công
/// ============================================================================
class SmartwatchConnectionPage extends StatefulWidget {
  const SmartwatchConnectionPage({super.key});

  @override
  State<SmartwatchConnectionPage> createState() => _SmartwatchConnectionPageState();
}

class _SmartwatchConnectionPageState extends State<SmartwatchConnectionPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final WatchSyncManager _sync = WatchSyncManager.instance;
  final WearOsService _wear = WearOsService.instance;
  final PedometerService _ped = PedometerService.instance;
  final FallFusionEngine _fusion = FallFusionEngine.instance;
  final StrokeDefenseService _stroke = StrokeDefenseService.instance;
  final SoloHealthGuardianService _guardian = SoloHealthGuardianService.instance;

  AppProvider? _maybeAppProvider(BuildContext context) {
    try {
      return Provider.of<AppProvider>(context);
    } catch (_) {
      return null;
    }
  }

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    if (!WatchSyncManager.kIsTesting) {
      _sync.setIsRunningOnWatch(false);
      _sync.initialize();
      unawaited(WatchHardwareSensorService.instance.initialize().then((_) async {
        await _sync.refreshWearConnectedNodes();
        await _sync.syncMyWatchFromCloud();
      }));
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _triggerAutoLink() async {
    final app = _maybeAppProvider(context);
    final uid = app?.user?.id;
    final ok = await _sync.tryAutoHandshakeWithConnectedWatch(
      userId: uid,
      dailyStepGoal: _ped.dailyGoal,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: ok ? const Color(0xFF059669) : const Color(0xFFF59E0B),
        content: Text(
          ok
              ? 'Đã gửi bắt tay tự động qua Bluetooth Wear Data Layer!'
              : (_sync.lastPairingError ??
                  'Chưa thấy Galaxy Watch 5 gần đây. Bạn có thể quét QR trên đồng hồ.'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final bg = isDark ? AppDarkColors.background : const Color(0xFFF8FAFC);
    final cardBg = isDark ? AppDarkColors.card : Colors.white;
    final border = isDark ? AppDarkColors.border : const Color(0xFFE2E8F0);
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary = isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569);

    return AnimatedBuilder(
      animation: Listenable.merge([
        _sync,
        _wear,
        _ped,
        _fusion,
        _stroke,
        _guardian,
        StrokeTimelockService.instance,
      ]),
      builder: (context, _) {
        return Scaffold(
          backgroundColor: bg,
          appBar: AppBar(
            backgroundColor: cardBg,
            elevation: 0,
            surfaceTintColor: Colors.transparent,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Galaxy Watch 5 & Sức khỏe',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: textPrimary,
                  ),
                ),
                Text(
                  _sync.connectionStatusLabel,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: _sync.isConnected
                        ? const Color(0xFF10B981)
                        : (_sync.isPaired ? const Color(0xFFF59E0B) : textSecondary),
                  ),
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'Quét mã QR ghép đồng hồ',
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const UniversalQrScannerScreen()),
                  );
                },
                icon: Icon(Icons.qr_code_scanner_rounded, color: textPrimary),
              ),
              IconButton(
                tooltip: 'Ghép nối hoặc quản lý đồng hồ',
                onPressed: () => AddSmartwatchSheet.show(context),
                icon: Icon(Icons.bluetooth_searching_rounded, color: textPrimary),
              ),
            ],
            bottom: TabBar(
              controller: _tabController,
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              labelColor: const Color(0xFF0284C7),
              unselectedLabelColor: textSecondary,
              indicatorColor: const Color(0xFF0284C7),
              labelStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
              tabs: const [
                Tab(text: 'Bước & Sinh tồn'),
                Tab(text: 'Té ngã & Đột quỵ'),
                Tab(text: 'Kết nối & Cảm biến'),
              ],
            ),
          ),
          body: Column(
            children: [
              _buildConnectionBanner(cardBg, border, textPrimary, textSecondary),
              Expanded(
                child: TabBarView(
                  controller: _tabController,
                  children: [
                    _buildStepsAndHealthTab(cardBg, border, textPrimary, textSecondary, isDark),
                    _buildFallAndStrokeTab(cardBg, border, textPrimary, textSecondary, isDark),
                    _buildSensorsAndLinkTab(cardBg, border, textPrimary, textSecondary, isDark),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildConnectionBanner(
    Color cardBg,
    Color border,
    Color textPrimary,
    Color textSecondary,
  ) {
    final bool isBt = _sync.isWearDataLayerConnected;
    final bool isOnline = _sync.isConnected;
    final Color statusColor = isOnline
        ? (isBt ? const Color(0xFF059669) : const Color(0xFF0284C7))
        : (_sync.isPaired ? const Color(0xFFD97706) : const Color(0xFF64748B));

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.14),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.watch_rounded, color: statusColor, size: 24),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _sync.isPaired ? _sync.deviceModel : 'Chưa ghép nối Galaxy Watch 5',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: textPrimary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  _sync.isPaired
                      ? '${_sync.connectionStatusLabel}${_sync.latencyMs > 0 ? ' · ${_sync.latencyMs}ms' : ''}${_wear.battery >= 0 ? ' · Pin ${_wear.battery}%' : ''}'
                      : (_sync.wearNodeCount > 0
                          ? 'Phát hiện ${_sync.wearNodeNames.join(', ')} qua Bluetooth'
                          : 'Bấm Tự ghép Bluetooth hoặc Quét mã QR trên đồng hồ'),
                  style: TextStyle(fontSize: 12, color: textSecondary),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (!_sync.isPaired)
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF059669),
                foregroundColor: Colors.white,
                minimumSize: const Size(84, 42),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: _sync.isAutoLinking ? null : _triggerAutoLink,
              child: Text(
                _sync.isAutoLinking ? 'Đang ghép...' : 'Tự ghép',
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
            )
          else
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF0284C7),
                minimumSize: const Size(74, 40),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: () {
                _sync.sendFindWatchPing();
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Đã gửi lệnh rung tìm Galaxy Watch 5!')),
                );
              },
              child: const Text('Tìm Watch', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
            ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 1: BƯỚC CHÂN HỢP NHẤT & SINH TỒN THẬT
  // ---------------------------------------------------------------------------
  Widget _buildStepsAndHealthTab(
    Color cardBg,
    Color border,
    Color textPrimary,
    Color textSecondary,
    bool isDark,
  ) {
    final buckets = _ped.hourlyBuckets;
    final maxBucket = buckets.isEmpty ? 1 : math.max(1, buckets.reduce(math.max));

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Card 1: Unified Step Tracker
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Bước chân hôm nay (${_ped.dayKey})',
                          style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: textPrimary),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Nguồn ưu tiên: ${_ped.activeStepSource}',
                          style: TextStyle(fontSize: 12, color: textSecondary),
                        ),
                      ],
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => _openStepGoalDialog(textPrimary),
                    icon: const Icon(Icons.flag_outlined, size: 16),
                    label: Text('Mục tiêu ${_ped.dailyGoal}'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  SizedBox(
                    width: 84,
                    height: 84,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        SizedBox(
                          width: 80,
                          height: 80,
                          child: CircularProgressIndicator(
                            value: _ped.goalProgress,
                            strokeWidth: 8,
                            backgroundColor: isDark
                                ? const Color(0xFF1E293B)
                                : const Color(0xFFE2E8F0),
                            valueColor: AlwaysStoppedAnimation<Color>(
                              _ped.goalProgress >= 1.0
                                  ? const Color(0xFF10B981)
                                  : const Color(0xFF0284C7),
                            ),
                          ),
                        ),
                        Text(
                          '${(_ped.goalProgress * 100).round()}%',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${_ped.steps} bước',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w900,
                            color: textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${_ped.distanceKm.toStringAsFixed(2)} km · ${_ped.caloriesBurned} kcal',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: textSecondary),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Watch: ${_ped.watchSteps}  |  Điện thoại: ${_ped.phoneSteps}',
                          style: TextStyle(fontSize: 12, color: textSecondary),
                        ),
                        if (_ped.isSedentaryAlertActive)
                          const Padding(
                            padding: EdgeInsets.only(top: 4),
                            child: Text(
                              'Nhắc vận động: Bạn đã ngồi yên > 60 phút',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFFD97706),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                'PHÂN BỐ THEO 24 GIỜ TRONG NGÀY',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                  color: textSecondary,
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 54,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: List.generate(24, (h) {
                    final v = buckets[h];
                    final ratio = v / maxBucket;
                    return Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 1),
                        child: Container(
                          height: math.max(3, ratio * 50),
                          decoration: BoxDecoration(
                            color: v > 0
                                ? const Color(0xFF0284C7)
                                : (isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0)),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ),
              if (_ped.history7Days.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Divider(),
                Text(
                  'Lịch sử ${_ped.history7Days.length} ngày gần nhất',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: textSecondary),
                ),
                const SizedBox(height: 6),
                ..._ped.history7Days.take(4).map((r) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(r.date, style: TextStyle(fontSize: 12, color: textSecondary)),
                          Text(
                            '${r.totalSteps} / ${r.goal} bước (${r.distanceKm.toStringAsFixed(1)} km)',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: textPrimary),
                          ),
                        ],
                      ),
                    )),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Card 2: BioActive Live Vitals
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.monitor_heart_rounded, color: Color(0xFFE11D48), size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Sinh tồn BioActive (Watch 5)',
                      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: textPrimary),
                    ),
                  ),
                  if (_wear.isOffWrist)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF3C7),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Text(
                        'Chưa đeo tay',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF92400E),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _statBox(
                      'Nhịp tim',
                      _wear.heartRate > 0 ? '${_wear.heartRate} BPM' : '-- BPM',
                      const Color(0xFFE11D48),
                      isDark,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _statBox(
                      'SpO2',
                      _wear.spO2 > 0 ? '${_wear.spO2}%' : '-- %',
                      const Color(0xFF0284C7),
                      isDark,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _statBox(
                      'Pin Watch',
                      _wear.battery >= 0 ? '${_wear.battery}%' : '-- %',
                      const Color(0xFF059669),
                      isDark,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 44,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFE11D48),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () {
                    if (_sync.isPaired) {
                      _sync.sendInstantMeasureRequest();
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Đã gửi lệnh đo BioActive 10s xuống Galaxy Watch 5!')),
                      );
                    } else {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Hãy ghép nối Galaxy Watch 5 trước khi ra lệnh đo từ xa.')),
                      );
                    }
                  },
                  icon: const Icon(Icons.favorite_rounded, size: 18),
                  label: const Text('Đo nhịp tim ngay trên Watch 5', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        const Watch5HrvAndSleepShieldCard(),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 2: TÉ NGÃ 4 PHA & ĐỘT QUỴ BE-FAST (ZERO DEMO BUTTONS)
  // ---------------------------------------------------------------------------
  Widget _buildFallAndStrokeTab(
    Color cardBg,
    Color border,
    Color textPrimary,
    Color textSecondary,
    bool isDark,
  ) {
    final tl = StrokeTimelockService.instance;
    final tlSnap = tl.snapshot;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Watch5FallSensitivityAnd4PhaseCard(),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.health_and_safety_rounded, color: Color(0xFFD97706), size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Tầm soát Đột quỵ BE-FAST & Giờ Vàng',
                      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: textPrimary),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                _stroke.statusHeadline,
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: textPrimary),
              ),
              const SizedBox(height: 4),
              Text(
                _stroke.armDriftResultSummary,
                style: TextStyle(fontSize: 12, color: textSecondary),
              ),
              Text(
                _stroke.speechResultSummary,
                style: TextStyle(fontSize: 12, color: textSecondary),
              ),
              if (tl.state == StrokeTimerState.running) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEE2E2),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'ĐANG TRONG GIỜ VÀNG tPA: còn ${tlSnap.remainingMinutes} phút · ${tlSnap.nearestHospital}',
                    style: const TextStyle(
                      color: Color(0xFF991B1B),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
              if (_stroke.needsMicPermission) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Chưa có quyền Micro để đánh giá giọng nói. Sẽ KHÔNG tự gọi SOS.',
                          style: TextStyle(color: Color(0xFF92400E), fontSize: 12),
                        ),
                      ),
                      TextButton(
                        onPressed: () => openAppSettings(),
                        child: const Text('Cấp quyền'),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0284C7),
                        foregroundColor: Colors.white,
                        minimumSize: const Size(44, 44),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () => _stroke.startPronatorDriftTest(),
                      icon: const Icon(Icons.accessibility_new_rounded, size: 18),
                      label: const Text('Giơ tay 5s', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFD97706),
                        minimumSize: const Size(44, 44),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () => _stroke.startSpeechCheckTest(),
                      icon: const Icon(Icons.mic_rounded, size: 18),
                      label: const Text('Kiểm tra nói', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 3: KẾT NỐI ĐỒNG HỒ, CẢM BIẾN PHẦN CỨNG & LOG GÓI TIN THẬT
  // ---------------------------------------------------------------------------
  Widget _buildSensorsAndLinkTab(
    Color cardBg,
    Color border,
    Color textPrimary,
    Color textSecondary,
    bool isDark,
  ) {
    final hasMed = _sync.medicalFullName.isNotEmpty || _sync.medicalEmergencyPhone.isNotEmpty;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Card 1: Connection & Medical ICE
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Hồ sơ Y tế Khẩn cấp (ICE) trên Watch',
                    style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: textPrimary),
                  ),
                  TextButton(
                    onPressed: () => _openMedicalEditSheet(isDark),
                    child: const Text('Chỉnh sửa'),
                  ),
                ],
              ),
              if (hasMed) ...[
                Text(
                  '${_sync.medicalFullName} · Nhóm máu: ${_sync.medicalBloodType.isNotEmpty ? _sync.medicalBloodType : "Chưa nhập"}',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: textPrimary),
                ),
                const SizedBox(height: 3),
                if (_sync.medicalAllergies.isNotEmpty)
                  Text('Dị ứng: ${_sync.medicalAllergies}', style: TextStyle(fontSize: 12, color: textSecondary)),
                if (_sync.medicalEmergencyPhone.isNotEmpty)
                  Text(
                    'Liên hệ ICE: ${_sync.medicalEmergencyName} (${_sync.medicalEmergencyPhone})',
                    style: TextStyle(fontSize: 12, color: textSecondary),
                  ),
              ] else
                Text(
                  'Chưa có hồ sơ ICE. Bấm "Chỉnh sửa" để lưu và đồng bộ xuống mặt đồng hồ Galaxy Watch 5.',
                  style: TextStyle(fontSize: 12.5, color: textSecondary),
                ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => const UniversalQrScannerScreen()),
                        );
                      },
                      icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
                      label: const Text('Quét QR Watch'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (_sync.isPaired)
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFFDC2626)),
                        onPressed: () => _sync.unpairDevice(),
                        icon: const Icon(Icons.link_off_rounded, size: 18),
                        label: const Text('Ngắt ghép nối'),
                      ),
                    )
                  else
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: _triggerAutoLink,
                        icon: const Icon(Icons.bluetooth_connected_rounded, size: 18),
                        label: const Text('Tự ghép ngay'),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        const Watch5SensorDiagnosticsCard(),
        const SizedBox(height: 14),

        // Card 3: Real SSWP Packet Log
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Nhật ký Gói tin Đồng bộ Thật (${_sync.recentPackets.length})',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: textPrimary),
              ),
              const SizedBox(height: 8),
              if (_sync.recentPackets.isEmpty)
                Text(
                  'Chưa có gói tin thật nào được trao đổi giữa Watch 5 và Điện thoại.',
                  style: TextStyle(fontSize: 12.5, color: textSecondary),
                )
              else
                ..._sync.recentPackets.take(8).map((p) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Icon(
                          p.sender == WatchSender.watch
                              ? Icons.watch_rounded
                              : Icons.smartphone_rounded,
                          size: 16,
                          color: const Color(0xFF0284C7),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            p.action,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: textPrimary,
                            ),
                          ),
                        ),
                        Text(
                          p.type.name.toUpperCase(),
                          style: TextStyle(fontSize: 11, color: textSecondary),
                        ),
                      ],
                    ),
                  );
                }),
            ],
          ),
        ),
        const SizedBox(height: 12),
        // Nhóm 34: Cài đặt Cử chỉ & Nghiệp vụ Thực chiến trên Galaxy Watch 5
        Container(
          key: const Key('watch_nhom34_workflows_card'),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.auto_awesome_rounded, color: Color(0xFF0284C7), size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Nghiệp vụ Thực chiến Watch 5 (Nhóm 34)',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: textPrimary),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Đồng bộ tự động: Smart Check-in 4 tầng · Live Rescue HUD & QR I.C.E 115 · Hiệp sĩ La bàn & HeroShield 5p · CPR 110 BPM (50Hz) · Cảnh báo Thiên tai.',
                style: TextStyle(fontSize: 11.5, color: textSecondary),
              ),
              const SizedBox(height: 6),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(
                  'Lắc cổ tay kép để điểm danh rảnh tay',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: textPrimary),
                ),
                subtitle: Text(
                  'Dùng Gyroscope thật phát hiện cử chỉ DOUBLE_TWIST',
                  style: TextStyle(fontSize: 11, color: textSecondary),
                ),
                value: _sync.doubleTwistCheckinEnabled,
                onChanged: (v) => setState(() => _sync.setDoubleTwistCheckinEnabled(v)),
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(
                  'SOS Ngầm kín đáo (gõ 5 lần đồng hồ giờ)',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: textPrimary),
                ),
                subtitle: Text(
                  'Gửi báo động bí mật trong im lặng, chỉ rung nhẹ và không phát còi',
                  style: TextStyle(fontSize: 11, color: textSecondary),
                ),
                value: _sync.covertFiveTapEnabled,
                onChanged: (v) => setState(() => _sync.setCovertFiveTapEnabled(v)),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _statBox(String label, String value, Color accent, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: isDark ? 0.14 : 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: 0.28)),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: accent),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openStepGoalDialog(Color textPrimary) async {
    int selected = _ped.dailyGoal;
    final saved = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('Mục tiêu bước chân hằng ngày'),
          content: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [4000, 6000, 8000, 10000].map((g) {
              return ChoiceChip(
                label: Text('$g bước'),
                selected: selected == g,
                onSelected: (_) => setS(() => selected = g),
              );
            }).toList(),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Hủy')),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, selected),
              child: const Text('Lưu & Đồng bộ Watch'),
            ),
          ],
        ),
      ),
    );
    if (saved != null) {
      final app = _maybeAppProvider(context);
      await _ped.setDailyGoal(saved, userId: app?.user?.id);
    }
  }

  Future<void> _openMedicalEditSheet(bool isDark) async {
    final nameCtrl = TextEditingController(text: _sync.medicalFullName);
    final bloodCtrl = TextEditingController(text: _sync.medicalBloodType);
    final allergyCtrl = TextEditingController(text: _sync.medicalAllergies);
    final phoneCtrl = TextEditingController(text: _sync.medicalEmergencyPhone);
    final enameCtrl = TextEditingController(text: _sync.medicalEmergencyName);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cập nhật Hồ sơ ICE'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Họ và tên')),
              TextField(controller: bloodCtrl, decoration: const InputDecoration(labelText: 'Nhóm máu (VD: O+, A+)')),
              TextField(controller: allergyCtrl, decoration: const InputDecoration(labelText: 'Dị ứng / Bệnh nền')),
              TextField(controller: enameCtrl, decoration: const InputDecoration(labelText: 'Tên người liên hệ ICE')),
              TextField(
                controller: phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'SĐT khẩn cấp ICE'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Đồng bộ Watch 5')),
        ],
      ),
    );

    if (confirmed == true) {
      await _sync.sendMedicalProfileSync(
        fullName: nameCtrl.text.trim(),
        birthYear: _sync.medicalBirthYear,
        citizenId: _sync.medicalCitizenId,
        bloodType: bloodCtrl.text.trim(),
        allergies: allergyCtrl.text.trim(),
        conditions: _sync.medicalConditions,
        medications: _sync.medicalMedications,
        emergencyPhone: phoneCtrl.text.trim(),
        emergencyName: enameCtrl.text.trim(),
        insuranceProvider: _sync.medicalInsuranceProvider,
        insuranceNumber: _sync.medicalInsuranceNumber,
      );
    }
  }
}
