import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/providers/app_provider.dart';
import '../../../core/widgets/top_toast.dart';
import '../../friends/universal_qr_scanner_screen.dart';

Future<void> showTelegramHubSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const TelegramHubSheet(),
  );
}

class TelegramHubSheet extends StatefulWidget {
  const TelegramHubSheet({
    super.key,
    this.initialStatus,
    this.autoLoad = true,
  });

  /// Dành cho kiểm thử widget không phụ thuộc mạng
  final Map<String, dynamic>? initialStatus;
  final bool autoLoad;

  @override
  State<TelegramHubSheet> createState() => _TelegramHubSheetState();
}

class _TelegramHubSheetState extends State<TelegramHubSheet> {
  bool _loading = true;
  bool _connected = false;
  String _botUsername = 'SFESOLOBot';
  String? _chatId;
  String? _telegramUsername;
  String _quietHours = '23:00 – 06:00';
  String? _error;

  final Map<String, bool> _prefs = {
    'enabled': true,
    'checkinReminders': true,
    'medicationReminders': true,
    'journeyAlerts': true,
    'securityAlerts': true,
    'batteryAndWatchAlerts': true,
    'hazardAlerts': true,
    'familyPings': true,
    'officialDocuments': true,
    'weeklyDigest': true,
    'respectQuietHours': true,
  };

  // Phiên liên kết 1-chạm (QR + Deep-Link)
  String? _sessionId;
  String? _deepLink;
  int _remainingSec = 0;
  bool _creatingSession = false;
  bool _sendingTest = false;
  bool _unlinking = false;
  Timer? _pollTimer;

  static const List<({String key, String title, String subtitle, IconData icon})> _prefItems = [
    (
      key: 'checkinReminders',
      title: 'Nhắc điểm danh an toàn',
      subtitle: 'Nhắc nhẹ khi gần tới giờ báo bình an kèm nút xác nhận ngay',
      icon: Icons.favorite_rounded,
    ),
    (
      key: 'medicationReminders',
      title: 'Nhắc uống thuốc hằng ngày',
      subtitle: 'Gửi nhắc đúng giờ uống thuốc và cho phép đánh dấu đã uống',
      icon: Icons.medication_rounded,
    ),
    (
      key: 'journeyAlerts',
      title: 'Thông báo hành trình đi về',
      subtitle: 'Báo khi bắt đầu đi, trễ giờ về hoặc có bất thường trên đường',
      icon: Icons.directions_walk_rounded,
    ),
    (
      key: 'securityAlerts',
      title: 'Cảnh báo đăng nhập & bảo mật',
      subtitle: 'Báo ngay khi có thiết bị lạ đăng nhập kèm nút khóa phiên',
      icon: Icons.security_rounded,
    ),
    (
      key: 'batteryAndWatchAlerts',
      title: 'Cảnh báo pin yếu & đồng hồ',
      subtitle: 'Báo khi pin dưới 15% hoặc nhịp tim, oxy máu bất thường',
      icon: Icons.battery_alert_rounded,
    ),
    (
      key: 'hazardAlerts',
      title: 'Cảnh báo thiên tai gần bạn',
      subtitle: 'Nhận tin cảnh báo ngập lụt, bão hoặc điểm nguy hiểm quanh khu vực',
      icon: Icons.thunderstorm_rounded,
    ),
    (
      key: 'familyPings',
      title: 'Tin nhắn hỏi thăm gia đình',
      subtitle: 'Nhận và trả lời nhanh tin nhắn bình an từ người thân',
      icon: Icons.family_restroom_rounded,
    ),
    (
      key: 'respectQuietHours',
      title: 'Tôn trọng giờ ngủ yên tĩnh',
      subtitle: 'Tạm hoãn thông báo thường vào ban đêm (báo động khẩn vẫn gửi ngay)',
      icon: Icons.bedtime_rounded,
    ),
  ];

  @override
  void initState() {
    super.initState();
    if (widget.initialStatus != null) {
      _applyStatus(widget.initialStatus!);
      _loading = false;
    } else if (widget.autoLoad) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadStatus());
    } else {
      _loading = false;
    }
  }

  @override
  void didUpdateWidget(covariant TelegramHubSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialStatus != null && widget.initialStatus != oldWidget.initialStatus) {
      setState(() {
        _applyStatus(widget.initialStatus!);
        _loading = false;
      });
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  void _applyStatus(Map<String, dynamic> data) {
    _connected = data['connected'] == true;
    _botUsername = (data['botUsername'] ?? 'SFESOLOBot').toString();
    _chatId = data['telegramChatId']?.toString();
    _telegramUsername = data['telegramUsername']?.toString();
    final qStart = (data['quietHoursStart'] ?? '23:00').toString();
    final qEnd = (data['quietHoursEnd'] ?? '06:00').toString();
    _quietHours = '$qStart – $qEnd';
    final rawPrefs = data['notificationPrefs'];
    if (rawPrefs is Map) {
      for (final key in _prefs.keys.toList()) {
        if (rawPrefs[key] is bool) {
          _prefs[key] = rawPrefs[key] as bool;
        }
      }
    }
  }

  Future<void> _loadStatus() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final provider = context.read<AppProvider>();
      final data = await provider.fetchTelegramStatus();
      if (!mounted) return;
      setState(() {
        _applyStatus(data);
        _loading = false;
      });
      if (!_connected && _deepLink == null) {
        unawaited(_createLinkSession());
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _createLinkSession() async {
    if (_creatingSession) return;
    _pollTimer?.cancel();
    setState(() {
      _creatingSession = true;
      _error = null;
    });
    try {
      final provider = context.read<AppProvider>();
      final data = await provider.createTelegramQrSession(mode: 'LINK');
      if (!mounted) return;
      setState(() {
        _sessionId = data['sessionId']?.toString();
        _deepLink = data['deepLink']?.toString();
        _remainingSec = (data['ttlSeconds'] as num?)?.toInt() ?? 300;
        _creatingSession = false;
      });
      _startPolling();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _creatingSession = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  void _startPolling() {
    _pollTimer?.cancel();
    if (_sessionId == null) return;
    _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) async {
      if (!mounted || _sessionId == null) {
        _pollTimer?.cancel();
        return;
      }
      try {
        final res = await context.read<AppProvider>().pollTelegramQrSession(_sessionId!);
        if (!mounted) return;
        final status = (res['status'] ?? '').toString().toUpperCase();
        final rem = (res['remainingSeconds'] as num?)?.toInt() ?? 0;
        setState(() => _remainingSec = rem);
        if (status == 'APPROVED') {
          _pollTimer?.cancel();
          TopToast.show(
            context,
            message: '✅ Đã kết nối Telegram thành công!',
            icon: Icons.send_rounded,
          );
          await _loadStatus();
        } else if (status == 'REJECTED' || status == 'EXPIRED') {
          _pollTimer?.cancel();
          setState(() {
            _deepLink = null;
            _sessionId = null;
          });
        }
      } catch (_) {}
    });
  }

  Future<void> _openDeepLink() async {
    final link = _deepLink;
    if (link == null || link.isEmpty) return;
    final uri = Uri.tryParse(link);
    if (uri != null && await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else if (mounted) {
      TopToast.show(
        context,
        message: 'Hãy cài Telegram hoặc quét mã QR phía trên để mở @$_botUsername.',
        icon: Icons.info_outline_rounded,
      );
    }
  }

  Future<void> _openQrScannerForBot() async {
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const UniversalQrScannerScreen()),
    );
    if (ok == true && mounted) {
      await _loadStatus();
    }
  }

  Future<void> _togglePref(String key, bool val) async {
    final prev = _prefs[key] ?? true;
    setState(() => _prefs[key] = val);
    try {
      await context.read<AppProvider>().updateTelegramNotificationPrefs({key: val});
    } catch (e) {
      if (!mounted) return;
      setState(() => _prefs[key] = prev);
      TopToast.show(
        context,
        message: 'Không thể lưu cài đặt: ${e.toString().replaceFirst('Exception: ', '')}',
        icon: Icons.error_outline_rounded,
      );
    }
  }

  Future<void> _sendTest() async {
    if (_sendingTest) return;
    setState(() => _sendingTest = true);
    try {
      await context.read<AppProvider>().sendTelegramTestNotification();
      if (!mounted) return;
      TopToast.show(
        context,
        message: '✅ Đã gửi tin nhắn thử tới Telegram của bạn!',
        icon: Icons.notifications_active_rounded,
      );
    } catch (e) {
      if (!mounted) return;
      TopToast.show(
        context,
        message: e.toString().replaceFirst('Exception: ', ''),
        icon: Icons.error_outline_rounded,
      );
    } finally {
      if (mounted) setState(() => _sendingTest = false);
    }
  }

  Future<void> _unlink() async {
    if (_unlinking) return;
    setState(() => _unlinking = true);
    try {
      await context.read<AppProvider>().unlinkTelegramAccount();
      if (!mounted) return;
      TopToast.show(context, message: 'Đã ngắt kết nối Telegram.', icon: Icons.link_off_rounded);
      setState(() {
        _connected = false;
        _chatId = null;
        _telegramUsername = null;
        _deepLink = null;
        _sessionId = null;
      });
      unawaited(_createLinkSession());
    } catch (e) {
      if (!mounted) return;
      TopToast.show(context, message: e.toString().replaceFirst('Exception: ', ''), icon: Icons.error_outline_rounded);
    } finally {
      if (mounted) setState(() => _unlinking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF0F172A) : Colors.white;
    final cardBg = isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC);
    final borderColor = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary = isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569);

    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.9),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 10),
          Container(
            width: 42,
            height: 4,
            decoration: BoxDecoration(
              color: borderColor,
              borderRadius: BorderRadius.circular(99),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 12, 10),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: const Color(0xFF0284C7).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(Icons.send_rounded, color: Color(0xFF0284C7), size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Kết nối & Thông báo Telegram',
                        style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: textPrimary),
                      ),
                      Text(
                        '@$_botUsername · Quét mã QR & nhận nhắc nhở 2 chiều',
                        style: TextStyle(fontSize: 12, color: textSecondary),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.close_rounded, color: textSecondary),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: borderColor),
          Flexible(
            child: _loading
                ? const Padding(
                    padding: EdgeInsets.all(40),
                    child: Center(child: CircularProgressIndicator()),
                  )
                : SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_error != null) ...[
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEF4444).withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(_error!, style: const TextStyle(color: Color(0xFFDC2626), fontSize: 12.5)),
                          ),
                          const SizedBox(height: 12),
                        ],
                        if (!_connected)
                          _buildDisconnectedSection(isDark, cardBg, borderColor, textPrimary, textSecondary)
                        else
                          _buildConnectedSection(isDark, cardBg, borderColor, textPrimary, textSecondary),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildDisconnectedSection(
    bool isDark,
    Color cardBg,
    Color borderColor,
    Color textPrimary,
    Color textSecondary,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: borderColor),
          ),
          child: Column(
            children: [
              Text(
                'Cách 1: Chạm mở Telegram hoặc quét mã QR',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: textPrimary),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 6),
              Text(
                'Kết nối trong 2 giây — không cần nhớ hay nhập tay mã số tài khoản.',
                style: TextStyle(fontSize: 12.5, color: textSecondary),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 14),
              if (_creatingSession)
                const SizedBox(height: 170, child: Center(child: CircularProgressIndicator()))
              else if (_deepLink != null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFF0284C7).withValues(alpha: 0.3)),
                  ),
                  child: QrImageView(
                    data: _deepLink!,
                    size: 168,
                    backgroundColor: Colors.white,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  _remainingSec > 0
                      ? 'Đang chờ xác nhận trên Telegram · Còn ${(_remainingSec ~/ 60)}:${(_remainingSec % 60).toString().padLeft(2, '0')}'
                      : 'Mã kết nối đã hết hạn — bấm tạo mã mới',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF0284C7)),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0284C7),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: _openDeepLink,
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    label: const Text('Mở Telegram kết nối ngay', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
              ] else
                OutlinedButton.icon(
                  onPressed: _createLinkSession,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Tạo mã QR kết nối mới'),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        OutlinedButton.icon(
          key: const Key('telegram_hub_scan_bot_qr_btn'),
          style: OutlinedButton.styleFrom(
            foregroundColor: const Color(0xFF059669),
            side: const BorderSide(color: Color(0xFF059669)),
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          onPressed: _openQrScannerForBot,
          icon: const Icon(Icons.qr_code_scanner_rounded, size: 20),
          label: const Text(
            'Cách 2: Quét mã QR từ Bot Telegram (/qr)',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
      ],
    );
  }

  Widget _buildConnectedSection(
    bool isDark,
    Color cardBg,
    Color borderColor,
    Color textPrimary,
    Color textSecondary,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFF059669).withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFF059669).withValues(alpha: 0.35)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.check_circle_rounded, color: Color(0xFF059669), size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _telegramUsername != null && _telegramUsername!.isNotEmpty
                          ? 'Đã kết nối @$_telegramUsername'
                          : 'Đã kết nối Telegram thành công',
                      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: textPrimary),
                    ),
                  ),
                ],
              ),
              if (_chatId != null) ...[
                const SizedBox(height: 4),
                Text(
                  'Mã cuộc trò chuyện: $_chatId · Giờ yên tĩnh: $_quietHours',
                  style: TextStyle(fontSize: 12, color: textSecondary),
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
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: _sendingTest ? null : _sendTest,
                      icon: const Icon(Icons.notifications_active_rounded, size: 17),
                      label: Text(
                        _sendingTest ? 'Đang gửi...' : 'Gửi thử thông báo',
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFDC2626),
                      side: const BorderSide(color: Color(0xFFDC2626)),
                      padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: _unlinking ? null : _unlink,
                    icon: const Icon(Icons.link_off_rounded, size: 17),
                    label: const Text('Ngắt', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'TÙY CHỈNH THÔNG BÁO QUA TELEGRAM',
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.6,
            color: textSecondary,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderColor),
          ),
          child: Column(
            children: [
              SwitchListTile(
                secondary: const Icon(Icons.notifications_rounded, color: Color(0xFF0284C7)),
                title: Text(
                  'Bật toàn bộ thông báo Telegram',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: textPrimary),
                ),
                subtitle: Text(
                  'Tắt mục này sẽ tạm ngưng nhắc thường (báo động khẩn vẫn gửi ngay)',
                  style: TextStyle(fontSize: 12, color: textSecondary),
                ),
                value: _prefs['enabled'] ?? true,
                activeThumbColor: const Color(0xFF059669),
                onChanged: (v) => _togglePref('enabled', v),
              ),
              Divider(height: 1, color: borderColor),
              ..._prefItems.map(
                (item) => SwitchListTile(
                  secondary: Icon(item.icon, size: 20, color: const Color(0xFF0284C7)),
                  title: Text(
                    item.title,
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: textPrimary),
                  ),
                  subtitle: Text(
                    item.subtitle,
                    style: TextStyle(fontSize: 11.5, color: textSecondary),
                  ),
                  value: _prefs[item.key] ?? true,
                  activeThumbColor: const Color(0xFF059669),
                  onChanged: (_prefs['enabled'] ?? true) ? (v) => _togglePref(item.key, v) : null,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
