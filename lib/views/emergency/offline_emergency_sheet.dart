import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../core/providers/app_provider.dart';
import '../../core/widgets/top_toast.dart';
import '../../services/offline_resilience_service.dart';
import '../../services/offline_sos_service.dart';
import '../../services/watch_sync_manager.dart';
import 'ble_mesh_radar_sheet.dart';

class OfflineEmergencySheet extends StatefulWidget {
  const OfflineEmergencySheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const OfflineEmergencySheet(),
    );
  }

  @override
  State<OfflineEmergencySheet> createState() => _OfflineEmergencySheetState();
}

class _OfflineEmergencySheetState extends State<OfflineEmergencySheet> with SingleTickerProviderStateMixin {
  final OfflineResilienceService _resilience = OfflineResilienceService.instance;
  late final AnimationController _sirenPulseController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  )..repeat(reverse: true);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncRealLastKnownLocation();
    });
  }

  Future<void> _syncRealLastKnownLocation() async {
    final app = context.read<AppProvider>();
    final userLoc = app.user?.lastKnownLocation;
    if (userLoc != null && (userLoc.lat != 0 || userLoc.lng != 0)) {
      _resilience.recordGpsPosition(
        lat: userLoc.lat,
        lng: userLoc.lng,
      );
      if (mounted) setState(() {});
      return;
    }
    if (WatchSyncManager.kIsTesting) return;
    try {
      final pos = await Geolocator.getLastKnownPosition();
      if (pos != null && (pos.latitude != 0 || pos.longitude != 0)) {
        _resilience.recordGpsPosition(lat: pos.latitude, lng: pos.longitude);
        if (mounted) setState(() {});
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _sirenPulseController.dispose();
    super.dispose();
  }

  void _toggleSiren() {
    setState(() {
      if (_resilience.isSirenActive) {
        _resilience.stopAcousticRescueSiren();
        TopToast.show(context, message: 'Đã tắt còi cứu hộ âm học.', icon: Icons.volume_off_rounded);
      } else {
        _resilience.startAcousticRescueSiren();
        TopToast.show(
          context,
          message: 'Đang phát còi cứu hộ 115dB Morse SOS tìm kiếm!',
          icon: Icons.campaign_rounded,
        );
      }
    });
  }

  Future<void> _launchPhoneCall(BuildContext context, String number, String label) async {
    final clean = number.replaceAll(RegExp(r'[^0-9+]'), '');
    if (clean.isEmpty) return;
    final uri = Uri(scheme: 'tel', path: clean);
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && context.mounted) {
        TopToast.show(context, message: 'Gọi trực tiếp $label: $clean', icon: Icons.call_rounded);
      }
    } catch (_) {
      if (context.mounted) {
        TopToast.show(context, message: 'Số khẩn cấp $label: $clean', icon: Icons.call_rounded);
      }
    }
  }

  Future<void> _sendOfflineEmergencySms(BuildContext context) async {
    await _syncRealLastKnownLocation();
    if (!context.mounted) return;
    final app = context.read<AppProvider>();
    final victimName = app.user?.name ?? 'Người dùng SafeSolo';
    final med = app.medical;

    // Nhóm 31: Gửi tới TẤT CẢ Người bảo hộ thật; TUYỆT ĐỐI không gửi SMS tới 115/113/114 (VN không hỗ trợ SMS đầu số 3 chữ số)
    final recipients = <String>{};
    for (final c in app.user?.emergencyContacts ?? const <EmergencyContact>[]) {
      final cleaned = c.phone.replaceAll(RegExp(r'[^0-9+]'), '');
      if (cleaned.length >= 8 && cleaned != '115' && cleaned != '113' && cleaned != '114') {
        recipients.add(cleaned);
      }
    }
    final medPhone = med.emergencyPhone.replaceAll(RegExp(r'[^0-9+]'), '');
    if (medPhone.length >= 8 && medPhone != '115' && medPhone != '113' && medPhone != '114') {
      recipients.add(medPhone);
    }

    if (recipients.isEmpty) {
      TopToast.show(
        context,
        message: 'Chưa có SĐT Người bảo hộ! Hãy bấm nút đỏ GỌI 115 trực tiếp (115 không nhận tin nhắn SMS).',
        icon: Icons.warning_amber_rounded,
      );
      return;
    }

    final smsBody = _resilience.formatComprehensiveOfflineSms(
      victimName: victimName,
      bloodType: med.bloodType,
      criticalAllergy: med.allergies,
    );

    final targetList = recipients.join(';');
    final launched = await OfflineSosService.instance.sendEmergencySms(
      phoneNumber: targetList,
      message: smsBody,
    );

    if (!context.mounted) return;
    if (!launched) {
      TopToast.show(context, message: 'SMS gửi ${recipients.length} người thân: $smsBody', icon: Icons.sms_rounded);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final app = context.watch<AppProvider>();
    final pdr = _resilience.calculatePdrEstimate();
    final isSirenOn = _resilience.isSirenActive;
    final primaryGuardian =
        app.user?.emergencyContacts.isNotEmpty == true ? app.user!.emergencyContacts.first : null;

    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF0F172A), // Tactical Slate Dark
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
          // Pull bar
          Center(
            child: Container(
              width: 44,
              height: 5,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          const SizedBox(height: 18),

          // Header with offline badges
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: const BoxDecoration(
                  color: Color(0xFFEF4444),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.wifi_off_rounded, color: Colors.white, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      strings.text('Cứu hộ khi mất mạng & không có định vị', 'Offline Emergency Hub'),
                      style: AppTextStyles.title.copyWith(color: Colors.white, fontSize: 17),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      strings.text(
                        'Kích hoạt khi mất 3G/4G, mất GPS hoặc kẹt tầng hầm B1-B3',
                        'Active when 0-Internet, 0-GPS or trapped in basements',
                      ),
                      style: AppTextStyles.caption.copyWith(color: Colors.white60),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // 16C: Real 1-Tap Native Emergency Calling (115 / 113 / 114 / Primary Guardian)
          Text(
            strings.text(
              'GỌI KHẨN CẤP QUỐC GIA (1 CHẠM — KHÔNG CẦN MẠNG)',
              'DIRECT EMERGENCY CALLS (NO INTERNET NEEDED)',
            ),
            style: const TextStyle(
              color: Color(0xFFFCA5A5),
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: ElevatedButton(
                  key: const Key('offline_call_115_btn'),
                  onPressed: () => _launchPhoneCall(context, '115', 'Cấp cứu 115'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFDC2626),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: const Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('115', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16)),
                      Text('Cấp cứu', style: TextStyle(color: Colors.white70, fontSize: 10.5)),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton(
                  key: const Key('offline_call_113_btn'),
                  onPressed: () => _launchPhoneCall(context, '113', 'Công an 113'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1D4ED8),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: const Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('113', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16)),
                      Text('Công an', style: TextStyle(color: Colors.white70, fontSize: 10.5)),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton(
                  key: const Key('offline_call_114_btn'),
                  onPressed: () => _launchPhoneCall(context, '114', 'Cứu hỏa 114'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFD97706),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: const Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('114', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16)),
                      Text('Cứu hỏa', style: TextStyle(color: Colors.white70, fontSize: 10.5)),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (primaryGuardian != null) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                key: const Key('offline_call_guardian_btn'),
                onPressed: () => _launchPhoneCall(
                  context,
                  primaryGuardian.phone,
                  primaryGuardian.name,
                ),
                icon: const Icon(Icons.phone_in_talk_rounded, color: Color(0xFF4ADE80), size: 18),
                label: Text(
                  'Gọi Người Bảo Hộ #1: ${primaryGuardian.name} (${primaryGuardian.phone})',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12.5),
                ),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
                  side: const BorderSide(color: Color(0xFF4ADE80)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ),
          ],
          const SizedBox(height: 14),

          // Status indicators
          Row(
            children: [
              _buildStatusPill(
                icon: Icons.signal_cellular_alt_rounded,
                label: 'Mạng: Mất Internet (Dùng SMS)',
                color: const Color(0xFFF59E0B),
              ),
              const SizedBox(width: 8),
              _buildStatusPill(
                icon: Icons.explore_off_rounded,
                label: 'GPS: Kích hoạt PDR Quán tính',
                color: const Color(0xFF3B82F6),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // PDR (Pedestrian Dead Reckoning) Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFF1E293B),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.my_location_rounded, color: Color(0xFF38BDF8), size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        strings.text('ƯỚC TÍNH VỊ TRÍ TRONG NHÀ / HẦM (PDR)', 'INDOOR DEAD RECKONING (PDR)'),
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF38BDF8),
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  pdr.summaryText,
                  style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.4),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F172A),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.terrain_rounded, color: Color(0xFFFBBF24), size: 16),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Độ cao áp kế: ${pdr.floorLabel}',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFFFBBF24),
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Acoustic Siren Rescue Button
          AnimatedBuilder(
            animation: _sirenPulseController,
            builder: (context, child) {
              final scale = isSirenOn ? 1.0 + (_sirenPulseController.value * 0.04) : 1.0;
              return Transform.scale(
                scale: scale,
                child: GestureDetector(
                  onTap: _toggleSiren,
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
                    decoration: BoxDecoration(
                      color: isSirenOn ? const Color(0xFFDC2626) : const Color(0xFF334155),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: isSirenOn ? Colors.white : Colors.white24,
                        width: isSirenOn ? 2 : 1,
                      ),
                      boxShadow: isSirenOn
                          ? [
                              BoxShadow(
                                color: Colors.red.withValues(alpha: 0.5),
                                blurRadius: 18,
                                spreadRadius: 4,
                              ),
                            ]
                          : [],
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          isSirenOn ? Icons.campaign_rounded : Icons.volume_up_rounded,
                          color: Colors.white,
                          size: 26,
                        ),
                        const SizedBox(width: 12),
                        Flexible(
                          child: Text(
                            isSirenOn
                              ? strings.text('ĐANG PHÁT CÒI CỨU HỘ 115dB (CHẠM ĐỂ TẮT)', 'SIREN ACTIVE (TAP TO STOP)')
                              : strings.text('BẬT CÒI CỨU HỘ ÂM HỌC ĐỊNH VỊ 115dB', 'ACTIVATE 115dB RESCUE SIREN'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 13,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 14),

          // 1-Tap Offline Emergency SMS Button
          SizedBox(
            width: double.infinity,
            height: 52,
            child: ElevatedButton.icon(
              onPressed: () => _sendOfflineEmergencySms(context),
              icon: const Icon(Icons.sms_rounded, color: Colors.white),
              label: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  strings.text(
                    'GỬI SMS CỨU HỘ NGOẠI TUYẾN (KÈM PDR & Y TẾ)',
                    'SEND OFFLINE RESCUE SMS (PDR + MEDICAL)',
                  ),
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: Colors.white),
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF2563EB), // Emergency Blue
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
            ),
          ),
          const SizedBox(height: 10),

          // Mở Radar Cứu hộ Dã chiến BLE Mesh (Đột phá 3)
          SizedBox(
            width: double.infinity,
            height: 52,
            child: OutlinedButton.icon(
              onPressed: () {
                Navigator.pop(context);
                BleMeshRadarSheet.show(context);
              },
              icon: const Icon(Icons.hub_rounded, color: Color(0xFF38EF7D)),
              label: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  strings.text(
                    'MẠNG LƯỚI TIẾP SỨC DÃ CHIẾN (BLE MESH)',
                    'TACTICAL MESH RELAY NETWORK (BLE MESH)',
                  ),
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5, color: Color(0xFF38EF7D)),
                ),
              ),
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: Color(0xFF38EF7D), width: 1.5),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
            ),
          ),
        ],
      ),
      ),
    );
  }

  Widget _buildStatusPill({
    required IconData icon,
    required String label,
    required Color color,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.4)),
        ),
        child: Row(
          children: [
            Icon(icon, color: color, size: 16),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: color,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
