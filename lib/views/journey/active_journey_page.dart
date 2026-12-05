import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../core/app_theme.dart';
import '../../core/constants.dart';
import '../../core/providers/app_provider.dart';
import '../../core/widgets/top_toast.dart';
import '../../models/live_journey_model.dart';
import '../../services/api_service.dart';
import '../../services/ghost_mode_service.dart';
import '../../services/journey_anomaly_service.dart';
import '../../services/watch_sync_manager.dart';
import '../sos_map/sos_map_page.dart';

class ActiveJourneyPage extends StatefulWidget {
  const ActiveJourneyPage({super.key});

  @override
  State<ActiveJourneyPage> createState() => _ActiveJourneyPageState();
}

class _ActiveJourneyPageState extends State<ActiveJourneyPage> with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat(reverse: true);

  Timer? _countdownTimer;
  Timer? _gpsPingTimer;
  DateTime _now = DateTime.now();
  DateTime? _lastGpsPingAt;

  @override
  void initState() {
    super.initState();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(() => _now = DateTime.now());
        final provider = context.read<AppProvider>();
        final journey = provider.activeJourney;
        if (journey != null &&
            journey.isInTransit &&
            !provider.hasEscalatedJourneyOverdue &&
            journey.expectedArrivalAt.difference(_now).inSeconds <= 0) {
          provider.escalateOverdueJourney();
        }
      }
    });
    if (!WatchSyncManager.kIsTesting) {
      unawaited(_sendLiveGpsPing());
      _gpsPingTimer = Timer.periodic(const Duration(seconds: 30), (_) {
        unawaited(_sendLiveGpsPing());
      });
    }
  }

  Future<void> _sendLiveGpsPing() async {
    if (!mounted) return;
    final provider = context.read<AppProvider>();
    final journey = provider.activeJourney;
    if (journey == null || !journey.isInTransit) return;
    double? lat;
    double? lng;
    try {
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 6),
        ),
      );
      lat = pos.latitude;
      lng = pos.longitude;
    } catch (_) {
      try {
        final last = await Geolocator.getLastKnownPosition();
        lat = last?.latitude;
        lng = last?.longitude;
      } catch (_) {}
    }
    lat ??= provider.user?.lastKnownLocation?.lat;
    lng ??= provider.user?.lastKnownLocation?.lng;
    if (lat != null && lng != null && (lat != 0 || lng != 0)) {
      await provider.pingLiveJourney(lat, lng);
      if (mounted) setState(() => _lastGpsPingAt = DateTime.now());
    }
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _countdownTimer?.cancel();
    _gpsPingTimer?.cancel();
    super.dispose();
  }

  Future<void> _handleFinish() async {
    final provider = context.read<AppProvider>();
    final hasPinConfigured = provider.security.realPin.trim().isNotEmpty ||
        provider.security.duressPin.trim().isNotEmpty;

    if (hasPinConfigured) {
      final pinCtrl = TextEditingController();
      final enteredPin = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Xác nhận PIN đến nơi an toàn'),
          content: SingleChildScrollView(
            child: TextField(
              key: const Key('journey_finish_pin_field'),
              controller: pinCtrl,
              obscureText: true,
              keyboardType: TextInputType.number,
              maxLength: 6,
              decoration: const InputDecoration(
                hintText: 'Nhập mã PIN thật (hoặc mã PIN khẩn bí mật nếu bị ép)',
                border: OutlineInputBorder(),
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Quay lại')),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, pinCtrl.text.trim()),
              child: const Text('Xác nhận'),
            ),
          ],
        ),
      );
      pinCtrl.dispose();
      if (enteredPin == null || !mounted) return;
      final duress = provider.security.duressPin.trim();
      final real = provider.security.realPin.trim();
      if (duress.isNotEmpty && enteredPin == duress) {
        // Nhóm 31: Duress PIN ngầm khi bị kẻ xấu ép tắt hành trình!
        unawaited(
          provider.triggerUnifiedSos(
            incidentType: 'DURESS_JOURNEY_ABORT',
            severityLevel: 'P0_SILENT',
            details: 'Người dùng nhập Duress PIN khi bị ép kết thúc Live Journey!',
            openSosMap: false,
          ),
        );
        unawaited(GhostModeService.instance.startGhostMode(triggerSource: 'DURESS_JOURNEY'));
        await provider.finishLiveJourney();
        if (!mounted) return;
        TopToast.show(context, message: '🎉 Bạn đã đến nơi an toàn! Hành trình kết thúc.');
        Navigator.pop(context);
        return;
      }
      if (real.isNotEmpty && enteredPin != real) {
        TopToast.show(context, message: 'Mã PIN không đúng, chưa kết thúc bảo vệ hành trình!', icon: Icons.lock_outline_rounded);
        return;
      }
    }

    await provider.finishLiveJourney();
    if (!mounted) return;
    TopToast.show(context, message: '🎉 Bạn đã đến nơi an toàn! Hành trình kết thúc.');
    Navigator.pop(context);
  }

  Future<void> _handleExtend() async {
    final provider = context.read<AppProvider>();
    await provider.extendLiveJourney(minutes: 10);
    if (!mounted) return;
    TopToast.show(context, message: 'Đã gia hạn hành trình thêm 10 phút.');
  }

  Future<void> _handleCancel() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hủy bảo vệ hành trình?'),
        content: const Text('Bạn có chắc muốn dừng giám sát hành trình chuyến đi này?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Không')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.destructive),
            child: const Text('Dừng bảo vệ', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirm == true && mounted) {
      await context.read<AppProvider>().cancelLiveJourney();
      if (mounted) Navigator.pop(context);
    }
  }

  String buildPublicJourneyShareUrl(String shareToken) {
    return AppConstants.publicJourneyUrl(shareToken);
  }

  String _buildShareMessage(LiveJourneyModel journey) {
    final link = buildPublicJourneyShareUrl(journey.shareToken);
    final plate = journey.licensePlate.isNotEmpty ? ' | Biển số: ${journey.licensePlate}' : '';
    final provider = journey.transportProvider.isNotEmpty ? ' (${journey.transportProvider})' : '';
    return '🚕 Mình đang di chuyển đến "${journey.destinationLabel}"$provider$plate.\n'
        'Theo dõi trực tiếp (miễn đăng nhập, tự khóa GPS khi về tới nơi): $link';
  }

  Future<void> _openShareJourneySheet(LiveJourneyModel journey) async {
    final publicUrl = buildPublicJourneyShareUrl(journey.shareToken);
    final message = _buildShareMessage(journey);
    final userId = context.read<AppProvider>().user?.id;
    bool sendingTelegram = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final sheetBg = isDark ? AppDarkColors.surfaceElevated : AppColors.surface;
          final borderCol = isDark ? AppDarkColors.border : AppColors.border;
          final textPri = AppTheme.textPrimary(ctx);
          final textSec = AppTheme.textSecondary(ctx);
          return SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
              decoration: BoxDecoration(
                color: sheetBg,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: borderCol,
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Chia sẻ Chuyến Đi An Toàn (/journey)',
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: textPri),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Người thân mở trên trình duyệt không cần đăng nhập. Tọa độ GPS tự khóa ngay khi bạn đến nơi an toàn.',
                      style: TextStyle(fontSize: 12, color: textSec),
                    ),
                    const SizedBox(height: 14),
                    Center(
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: borderCol),
                        ),
                        child: QrImageView(
                          key: const Key('active_journey_qr_code'),
                          data: publicUrl,
                          version: QrVersions.auto,
                          size: 148,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SelectableText(
                      publicUrl,
                      key: const Key('active_journey_public_url'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 11.5, fontFamily: 'monospace', color: AppColors.primary),
                    ),
                    const SizedBox(height: 14),
                    ElevatedButton.icon(
                      key: const Key('active_journey_copy_zalo_btn'),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: message));
                        Navigator.pop(ctx);
                        TopToast.show(context, message: 'Đã sao chép link /journey & biển số để dán vào Zalo/Messenger!');
                      },
                      icon: const Icon(Icons.copy_rounded, size: 18),
                      label: const Text('Chép tin nhắn kèm biển số (Gửi Zalo / SMS)'),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      key: const Key('active_journey_share_telegram_btn'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: textPri,
                        side: BorderSide(color: borderCol),
                      ),
                      onPressed: sendingTelegram || userId == null
                          ? null
                          : () async {
                              setModalState(() => sendingTelegram = true);
                              try {
                                await ApiService.instance.shareJourneyViaTelegram(
                                  journeyId: journey.id,
                                  userId: userId,
                                );
                                if (ctx.mounted) Navigator.pop(ctx);
                                if (mounted) {
                                  TopToast.show(context, message: 'Đã gửi link hộ tống chuyến đi qua Telegram Bot!');
                                }
                              } catch (_) {
                                Clipboard.setData(ClipboardData(text: message));
                                if (ctx.mounted) Navigator.pop(ctx);
                                if (mounted) {
                                  TopToast.show(context, message: 'Đã sao chép sẵn link hành trình để bạn gửi ngay!');
                                }
                              } finally {
                                if (ctx.mounted) setModalState(() => sendingTelegram = false);
                              }
                            },
                      icon: const Icon(Icons.send_rounded, size: 18),
                      label: Text(sendingTelegram ? 'Đang gửi Telegram...' : 'Gửi ngay cho Người Bảo Hộ qua Telegram'),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final journey = provider.activeJourney;

    if (journey == null || journey.isCancelled || journey.isArrived) {
      return Scaffold(
        appBar: AppBar(title: const Text('Hành trình An toàn')),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.check_circle_outline_rounded, size: 72, color: AppColors.success),
              const SizedBox(height: 16),
              const Text('Không có hành trình nào đang hoạt động', style: TextStyle(fontSize: 16)),
              const SizedBox(height: 24),
              ElevatedButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Quay lại'),
              ),
            ],
          ),
        ),
      );
    }

    final diffSeconds = journey.expectedArrivalAt.difference(_now).inSeconds;
    final isOverdue = diffSeconds <= 0;
    final absSeconds = diffSeconds.abs();
    final m = (absSeconds ~/ 60).toString().padLeft(2, '0');
    final s = (absSeconds % 60).toString().padLeft(2, '0');
    final timerText = isOverdue ? '-$m:$s' : '$m:$s';

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scaffoldBg = isOverdue
        ? (isDark ? const Color(0xFF2B1215) : const Color(0xFFFEF2F2))
        : (isDark ? AppDarkColors.background : AppColors.background);

    return Scaffold(
      backgroundColor: scaffoldBg,
      appBar: AppBar(
        title: Text('Live Journey Guard', style: TextStyle(color: AppTheme.textPrimary(context))),
        foregroundColor: AppTheme.textPrimary(context),
        iconTheme: IconThemeData(color: AppTheme.textPrimary(context)),
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          IconButton(
            tooltip: 'Hủy hành trình',
            icon: const Icon(Icons.close_rounded),
            onPressed: _handleCancel,
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight - 32),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
              // Banner tình trạng
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: isOverdue ? AppColors.destructive.withValues(alpha: 0.1) : AppColors.primarySoft,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: isOverdue ? AppColors.destructive.withValues(alpha: 0.3) : AppColors.border,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      isOverdue ? Icons.warning_amber_rounded : Icons.shield_rounded,
                      color: isOverdue ? AppColors.destructive : AppColors.primary,
                      size: 24,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isOverdue ? 'CẢNH BÁO: QUÁ HẠN HÀNH TRÌNH' : 'ĐANG BẢO VỆ CHUYẾN ĐI',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: isOverdue ? AppColors.destructive : AppColors.primary,
                              letterSpacing: 0.5,
                            ),
                          ),
                          Text(
                            journey.destinationLabel,
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (journey.licensePlate.isNotEmpty || journey.transportProvider.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                if (journey.licensePlate.isNotEmpty)
                                  Container(
                                    key: const Key('active_journey_plate_badge'),
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(color: AppColors.textPrimary, width: 1.2),
                                    ),
                                    child: Text(
                                      journey.licensePlate,
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w900,
                                        letterSpacing: 0.6,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                  ),
                                if (journey.transportProvider.isNotEmpty)
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: AppColors.primary.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      journey.transportProvider,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.primary,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              AnimatedBuilder(
                animation: JourneyAnomalyService.instance,
                builder: (context, _) {
                  final detector = JourneyAnomalyService.instance;
                  if (!detector.isAwaitingConfirm) return const SizedBox.shrink();
                  return Container(
                    margin: const EdgeInsets.only(bottom: 14),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFBEB),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: Colors.amber.shade700, width: 1.5),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.watch_rounded, color: Colors.amber.shade800, size: 20),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'WATCH 5 ĐANG HỎI: BẠN ỔN CHỨ? (${detector.confirmRemainingSeconds}s)',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.amber.shade900,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          detector.anomalyReason ?? 'Phát hiện lệch tuyến hoặc đứng im > 3 phút.',
                          style: const TextStyle(fontSize: 12, color: AppColors.textPrimary),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: ElevatedButton(
                                onPressed: () => context.read<AppProvider>().confirmJourneyAnomalySafe(),
                                style: ElevatedButton.styleFrom(backgroundColor: AppColors.success),
                                child: const Text('✓ Tôi ổn', style: TextStyle(color: Colors.white)),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: OutlinedButton(
                                onPressed: detector.escalateNow,
                                child: const Text('Báo SOS ngay'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),

              // Vòng tròn đếm ngược radar
              AnimatedBuilder(
                animation: _pulseController,
                builder: (context, child) {
                  final scale = 1.0 + (_pulseController.value * 0.05);
                  return Transform.scale(
                    scale: scale,
                    child: Container(
                      width: 210,
                      height: 210,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white,
                        boxShadow: [
                          BoxShadow(
                            color: (isOverdue ? AppColors.destructive : AppColors.primary).withValues(alpha: 0.2),
                            blurRadius: 30,
                            spreadRadius: 8,
                          ),
                        ],
                        border: Border.all(
                          color: isOverdue ? AppColors.destructive : AppColors.primary,
                          width: 5,
                        ),
                      ),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              isOverdue ? 'QUÁ HẠN' : 'CÒN LẠI',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: isOverdue ? AppColors.destructive : AppColors.textSecondary,
                                letterSpacing: 1.2,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              timerText,
                              style: TextStyle(
                                fontSize: 44,
                                fontWeight: FontWeight.w900,
                                color: isOverdue ? AppColors.destructive : AppColors.textPrimary,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                            const SizedBox(height: 4),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.gps_fixed_rounded,
                                    size: 14,
                                    color: isOverdue ? AppColors.destructive : AppColors.success,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    _lastGpsPingAt != null
                                        ? 'GPS Live · vừa ping'
                                        : 'GPS Live Ping 30s',
                                    key: const Key('active_journey_live_gps_badge'),
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: isOverdue ? AppColors.destructive : AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),

              const SizedBox(height: 20),

              // Nút mở Share Sheet (Link /journey/:token + QR + Telegram)
              OutlinedButton.icon(
                key: const Key('active_journey_share_btn'),
                onPressed: () => _openShareJourneySheet(journey),
                icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                label: const Text('Chia sẻ link /journey & mã QR cho người thân'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.primary,
                  side: const BorderSide(color: AppColors.primary),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                ),
              ),
              const SizedBox(height: 12),

              // Hàng nút: +10 Phút & SOS Khẩn cấp
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _handleExtend,
                      icon: const Icon(Icons.more_time_rounded, size: 18),
                      label: const Text('+10 Phút'),
                      style: OutlinedButton.styleFrom(
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () {
                        final provider = context.read<AppProvider>();
                        unawaited(
                          provider.triggerUnifiedSos(
                            incidentType: 'LIVE_JOURNEY_SOS_P1',
                            severityLevel: 'P1_CRITICAL',
                            details: 'Kích hoạt SOS khẩn cấp ngay trong hành trình Safe Ride',
                            openSosMap: false,
                          ),
                        );
                        Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => const SosMapPage(victimName: 'Hành trình SafeSolo'),
                          ),
                        );
                      },
                      icon: const Icon(Icons.sos_rounded, color: Colors.white, size: 20),
                      label: const Text('SOS KHẨN CẤP', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.destructive,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Nút lớn: ĐÃ ĐẾN NƠI AN TOÀN
              SizedBox(
                width: double.infinity,
                height: 56,
                child: ElevatedButton.icon(
                  onPressed: _handleFinish,
                  icon: const Icon(Icons.check_circle_rounded, color: Colors.white, size: 26),
                  label: const Text(
                    'TÔI ĐÃ ĐẾN NƠI AN TOÀN',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Colors.white),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.success,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    elevation: 3,
                  ),
                ),
              ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
