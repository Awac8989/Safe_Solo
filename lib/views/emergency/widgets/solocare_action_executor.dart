import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/providers/app_provider.dart';
import '../../../core/widgets/top_toast.dart';
import '../../../models/social_post_model.dart';
import '../../../services/ai_solocare_service.dart';
import '../../circle/social/social_composer_sheet.dart';
import '../../friends/friends_hub_page.dart';
import '../../settings/widgets/checkin_ringtone_sheet.dart';
import '../safety_timer_sheet.dart';

class SoloCareActionResult {
  final bool executed;
  final String feedback;

  const SoloCareActionResult({
    required this.executed,
    required this.feedback,
  });
}

/// Nhóm 30: Bộ thực thi hành động 1 chạm trực tiếp từ SoloCare AI 3.0 lên toàn hệ thống SafeSolo.
/// Luôn yêu cầu hộp thoại xác nhận tường minh cho 2 hành động nguy cấp: `CALL_115` & `TRIGGER_SOS`.
class SoloCareActionExecutor {
  SoloCareActionExecutor._();

  static IconData iconForType(String type) {
    switch (type.toUpperCase()) {
      case 'CHECK_IN_NOW':
        return Icons.verified_user_rounded;
      case 'OPEN_RINGTONE_SETTINGS':
        return Icons.music_note_rounded;
      case 'OPEN_SCHEDULE_SETTINGS':
        return Icons.schedule_rounded;
      case 'SET_GRACE_HOURS':
        return Icons.timer_outlined;
      case 'TOGGLE_DARK_MODE':
        return Icons.dark_mode_rounded;
      case 'TOGGLE_NIGHT_SHIELD':
        return Icons.nightlight_round;
      case 'START_SAFETY_TIMER':
        return Icons.hourglass_top_rounded;
      case 'START_LIVE_JOURNEY':
        return Icons.directions_walk_rounded;
      case 'TRIGGER_FAKE_CALL':
        return Icons.phone_in_talk_rounded;
      case 'OPEN_SAFEPOINTS_MAP':
        return Icons.medical_services_rounded;
      case 'OPEN_CPR_COACH':
        return Icons.favorite_rounded;
      case 'OPEN_DRUG_SHIELD':
        return Icons.medication_liquid_rounded;
      case 'OPEN_FIRST_AID':
        return Icons.healing_rounded;
      case 'OPEN_MEDICAL_PROFILE':
        return Icons.badge_outlined;
      case 'OPEN_SETTINGS':
        return Icons.tune_rounded;
      case 'CALL_115':
        return Icons.emergency_rounded;
      case 'TRIGGER_SOS':
        return Icons.sos_rounded;
      // Nhóm 47: 11 hành động mở rộng toàn bộ SafeSolo
      case 'OPEN_SAFEFEED':
        return Icons.dynamic_feed_rounded;
      case 'OPEN_SAFEFEED_COMPOSER':
        return Icons.post_add_rounded;
      case 'OPEN_MESSENGER':
        return Icons.forum_rounded;
      case 'OPEN_FRIENDS_HUB':
        return Icons.qr_code_scanner_rounded;
      case 'OPEN_WATCH_HUB':
        return Icons.watch_rounded;
      case 'OPEN_VAULT':
        return Icons.enhanced_encryption_rounded;
      case 'OPEN_HAZARD_RADAR':
        return Icons.crisis_alert_rounded;
      case 'OPEN_HERO_WORKSPACE':
        return Icons.shield_rounded;
      case 'OPEN_NOTIFICATIONS':
        return Icons.notifications_active_rounded;
      case 'START_BREATHING_478':
        return Icons.air_rounded;
      case 'OPEN_FALL_SHAKE_GUIDE':
        return Icons.sensors_rounded;
      default:
        return Icons.auto_awesome_rounded;
    }
  }

  static SocialPostCategory _parseSocialCategory(dynamic raw) {
    switch (raw?.toString().trim().toUpperCase()) {
      case 'MUSIC':
        return SocialPostCategory.music;
      case 'VIDEO':
        return SocialPostCategory.video;
      case 'RECIPE':
        return SocialPostCategory.recipe;
      case 'NEWS':
        return SocialPostCategory.news;
      case 'PHOTO':
        return SocialPostCategory.photo;
      default:
        return SocialPostCategory.status;
    }
  }

  static Future<SoloCareActionResult> execute(
    BuildContext context,
    SoloCareUiAction action, {
    VoidCallback? onCloseSheet,
    VoidCallback? onStartBreathing,
  }) async {
    final provider = context.read<AppProvider>();
    final type = action.type.toUpperCase();
    HapticFeedback.lightImpact();

    switch (type) {
      case 'CHECK_IN_NOW':
        if (provider.user == null) {
          return const SoloCareActionResult(
            executed: false,
            feedback: 'Bạn cần đăng nhập tài khoản để thực hiện điểm danh.',
          );
        }
        try {
          await provider.checkIn(passiveSource: 'solocare_ai');
          if (context.mounted) {
            TopToast.show(
              context,
              message: 'SoloCare AI đã điểm danh an toàn giúp bạn!',
              icon: Icons.verified_user_rounded,
            );
          }
          return const SoloCareActionResult(
            executed: true,
            feedback: 'Đã điểm danh an toàn & làm mới đồng hồ đếm ngược.',
          );
        } catch (e) {
          return SoloCareActionResult(
            executed: false,
            feedback: 'Không thể điểm danh lúc này: $e',
          );
        }

      case 'SET_GRACE_HOURS':
        final rawHours = action.params['hours'];
        final hours = (rawHours is num ? rawHours.toInt() : int.tryParse('$rawHours') ?? 12)
            .clamp(1, 168);
        try {
          await provider.setGraceHours(hours);
          if (context.mounted) {
            TopToast.show(
              context,
              message: 'Đã đổi chu kỳ điểm danh sang $hours giờ.',
              icon: Icons.timer_outlined,
            );
          }
          return SoloCareActionResult(
            executed: true,
            feedback: 'Đã cập nhật chu kỳ điểm danh thành $hours giờ.',
          );
        } catch (e) {
          return SoloCareActionResult(
            executed: false,
            feedback: 'Không thể cập nhật chu kỳ lúc này: $e',
          );
        }

      case 'TOGGLE_DARK_MODE':
        final rawEnabled = action.params['enabled'];
        final target = rawEnabled is bool ? rawEnabled : !provider.isDarkMode;
        await provider.setDarkMode(target);
        if (context.mounted) {
          TopToast.show(
            context,
            message: target ? 'Đã bật Chế độ Nền tối (Dark Mode).' : 'Đã chuyển sang Nền sáng (Light Mode).',
            icon: target ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
          );
        }
        return SoloCareActionResult(
          executed: true,
          feedback: target ? 'Đã bật Nền tối.' : 'Đã chuyển sang Nền sáng.',
        );

      case 'TOGGLE_NIGHT_SHIELD':
        final rawEnabled = action.params['enabled'];
        final target = rawEnabled is bool ? rawEnabled : !provider.isNightShieldActive;
        await provider.setNightShieldEnabled(target);
        if (context.mounted) {
          TopToast.show(
            context,
            message: target ? 'Đã bật Khiên Đêm (Night Shield).' : 'Đã tắt Khiên Đêm.',
            icon: Icons.nightlight_round,
          );
        }
        return SoloCareActionResult(
          executed: true,
          feedback: target ? 'Đã bật Khiên Đêm bảo vệ ban đêm.' : 'Đã tắt Khiên Đêm.',
        );

      case 'OPEN_RINGTONE_SETTINGS':
        await showCheckinRingtoneSheet(context);
        return const SoloCareActionResult(
          executed: true,
          feedback: 'Đã mở cài đặt nhạc chuông điểm danh.',
        );

      case 'OPEN_SCHEDULE_SETTINGS':
      case 'OPEN_SETTINGS':
        provider.requestTabSwitch(4);
        onCloseSheet?.call();
        return const SoloCareActionResult(
          executed: true,
          feedback: 'Đã chuyển sang Trung tâm Cài đặt.',
        );

      case 'START_SAFETY_TIMER':
        await SafetyTimerSheet.show(context);
        return const SoloCareActionResult(
          executed: true,
          feedback: 'Đã mở Hẹn giờ An toàn.',
        );

      case 'START_LIVE_JOURNEY':
        onCloseSheet?.call();
        if (context.mounted) {
          await Navigator.pushNamed(context, '/live-journey');
        }
        return const SoloCareActionResult(
          executed: true,
          feedback: 'Đã mở Hộ tống Di chuyển.',
        );

      case 'TRIGGER_FAKE_CALL':
        onCloseSheet?.call();
        if (context.mounted) {
          await Navigator.pushNamed(context, '/fake-call');
        }
        return const SoloCareActionResult(
          executed: true,
          feedback: 'Đã kích hoạt Cuộc gọi giả thoát thân.',
        );

      case 'OPEN_SAFEPOINTS_MAP':
        onCloseSheet?.call();
        if (context.mounted) {
          await Navigator.pushNamed(context, '/safepoints-map');
        }
        return const SoloCareActionResult(
          executed: true,
          feedback: 'Đã mở Bản đồ Trạm AED & SafePoints.',
        );

      case 'OPEN_CPR_COACH':
        onCloseSheet?.call();
        if (context.mounted) {
          await Navigator.pushNamed(context, '/cpr-coach');
        }
        return const SoloCareActionResult(
          executed: true,
          feedback: 'Đã mở CPR Coach.',
        );

      case 'OPEN_DRUG_SHIELD':
        onCloseSheet?.call();
        if (context.mounted) {
          await Navigator.pushNamed(context, '/drug-shield');
        }
        return const SoloCareActionResult(
          executed: true,
          feedback: 'Đã mở Khiên Thuốc (Drug Shield).',
        );

      case 'OPEN_FIRST_AID':
        onCloseSheet?.call();
        if (context.mounted) {
          await Navigator.pushNamed(context, '/first-aid');
        }
        return const SoloCareActionResult(
          executed: true,
          feedback: 'Đã mở Cẩm nang Sơ cứu Offline.',
        );

      case 'OPEN_MEDICAL_PROFILE':
        onCloseSheet?.call();
        if (context.mounted) {
          await Navigator.pushNamed(context, '/medical');
        }
        return const SoloCareActionResult(
          executed: true,
          feedback: 'Đã mở Hồ sơ Y tế & Dị ứng.',
        );

      case 'CALL_115':
        return _confirmAndCall115(context);

      case 'TRIGGER_SOS':
        return _confirmAndTriggerSos(context, provider);

      case 'OPEN_SAFEFEED':
        provider.requestTabSwitch(1);
        onCloseSheet?.call();
        return const SoloCareActionResult(
          executed: true,
          feedback: 'Đã chuyển sang Bảng tin SafeFeed trong tab Khoảnh khắc!',
        );

      case 'OPEN_SAFEFEED_COMPOSER':
        final category = _parseSocialCategory(action.params['category']);
        await SocialComposerSheet.show(context, initialCategory: category);
        return SoloCareActionResult(
          executed: true,
          feedback: 'Đã mở trình đăng bài SafeFeed (${category.name.toUpperCase()}).',
        );

      case 'OPEN_MESSENGER':
        provider.requestTabSwitch(2);
        onCloseSheet?.call();
        return const SoloCareActionResult(
          executed: true,
          feedback: 'Đã chuyển sang Tin nhắn & SafeCall.',
        );

      case 'OPEN_FRIENDS_HUB':
        onCloseSheet?.call();
        if (context.mounted) {
          await Navigator.push<void>(
            context,
            MaterialPageRoute<void>(builder: (_) => const FriendsHubPage()),
          );
        }
        return const SoloCareActionResult(
          executed: true,
          feedback: 'Đã mở Trung tâm Bạn bè & Quét mã QR / SafeID.',
        );

      case 'OPEN_WATCH_HUB':
        onCloseSheet?.call();
        if (context.mounted) {
          await Navigator.pushNamed(context, '/smartwatch');
        }
        return const SoloCareActionResult(
          executed: true,
          feedback: 'Đã mở Trung tâm Samsung Galaxy Watch 5.',
        );

      case 'OPEN_VAULT':
        onCloseSheet?.call();
        if (context.mounted) {
          await Navigator.pushNamed(context, '/vault');
        }
        return const SoloCareActionResult(
          executed: true,
          feedback: 'Đã mở Két Sinh Tử Break-Glass AES-256.',
        );

      case 'OPEN_HAZARD_RADAR':
        onCloseSheet?.call();
        if (context.mounted) {
          await Navigator.pushNamed(context, '/hazard-feed');
        }
        return const SoloCareActionResult(
          executed: true,
          feedback: 'Đã mở Bản tin Nguy cơ & Cảnh báo thiên tai.',
        );

      case 'OPEN_HERO_WORKSPACE':
        onCloseSheet?.call();
        if (context.mounted) {
          await Navigator.pushNamed(context, '/hero-workspace');
        }
        return const SoloCareActionResult(
          executed: true,
          feedback: 'Đã mở Trung tâm Hiệp sĩ 6 Ngạch KYC.',
        );

      case 'OPEN_NOTIFICATIONS':
        onCloseSheet?.call();
        if (context.mounted) {
          await Navigator.pushNamed(context, '/notifications');
        }
        return const SoloCareActionResult(
          executed: true,
          feedback: 'Đã mở Trung tâm Thông báo.',
        );

      case 'START_BREATHING_478':
        onStartBreathing?.call();
        return const SoloCareActionResult(
          executed: true,
          feedback: 'Đã bật bài tập hít thở 4-7-8 giúp hạ nhịp tim.',
        );

      case 'OPEN_FALL_SHAKE_GUIDE':
        provider.requestTabSwitch(4);
        onCloseSheet?.call();
        if (context.mounted) {
          TopToast.show(
            context,
            message: 'Chỉnh Cảm biến té ngã 5 tầng & Độ nhạy lắc (1–5) trong Cài đặt nhé!',
            icon: Icons.sensors_rounded,
          );
        }
        return const SoloCareActionResult(
          executed: true,
          feedback: 'Đã chuyển sang Cài đặt Cảm biến té ngã & Lắc máy.',
        );

      default:
        return const SoloCareActionResult(
          executed: false,
          feedback: 'Hành động chưa được hỗ trợ trên phiên bản này.',
        );
    }
  }

  static Future<SoloCareActionResult> _confirmAndCall115(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('solocare_confirm_115_dialog'),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.emergency_rounded, color: Color(0xFFDC2626)),
            SizedBox(width: 8),
            Expanded(child: Text('Xác nhận gọi cấp cứu 115')),
          ],
        ),
        content: const Text(
          'SoloCare AI không bao giờ tự gọi khẩn cấp khi chưa có xác nhận của bạn. Nhấn "Gọi 115 ngay" để mở trình quay số cấp cứu.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.call_rounded, size: 16),
            label: const Text('Gọi 115 ngay'),
          ),
        ],
      ),
    );

    if (confirmed != true) {
      return const SoloCareActionResult(executed: false, feedback: 'Đã hủy gọi 115.');
    }

    try {
      await launchUrl(Uri(scheme: 'tel', path: '115'), mode: LaunchMode.externalApplication);
    } catch (_) {}
    return const SoloCareActionResult(executed: true, feedback: 'Đã mở cuộc gọi cấp cứu 115.');
  }

  static Future<SoloCareActionResult> _confirmAndTriggerSos(
    BuildContext context,
    AppProvider provider,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('solocare_confirm_sos_dialog'),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.sos_rounded, color: Color(0xFFDC2626)),
            SizedBox(width: 8),
            Expanded(child: Text('Xác nhận phát tín hiệu SOS')),
          ],
        ),
        content: const Text(
          'Hệ thống sẽ gửi cảnh báo khẩn cấp kèm tọa độ GPS hiện tại tới người bảo hộ và Hiệp sĩ gần nhất. Bạn có chắc muốn phát SOS ngay?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.warning_amber_rounded, size: 16),
            label: const Text('Phát SOS ngay'),
          ),
        ],
      ),
    );

    if (confirmed != true) {
      return const SoloCareActionResult(executed: false, feedback: 'Đã hủy phát SOS.');
    }

    try {
      await provider.triggerUnifiedSos(
        incidentType: 'MEDICAL_EMERGENCY',
        details: 'Phát SOS khẩn cấp sau khi xác nhận qua SoloCare AI',
      );
      return const SoloCareActionResult(
        executed: true,
        feedback: 'Đã phát tín hiệu SOS khẩn cấp thành công!',
      );
    } catch (e) {
      return SoloCareActionResult(
        executed: false,
        feedback: 'Không thể gửi SOS trực tuyến: $e',
      );
    }
  }
}
