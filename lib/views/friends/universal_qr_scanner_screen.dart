import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_theme.dart';
import '../../core/constants.dart';
import '../../core/providers/app_provider.dart';
import '../../core/widgets/top_toast.dart';
import '../../services/friend_service.dart';
import '../../services/safe_call_service.dart';
import '../../services/watch_sync_manager.dart';
import 'friends_hub_page.dart';

enum SafeSoloQrKind {
  connectFriend,
  watchPair,
  serverConfig,
  safeTagIce,
  telegramQrAuth,
  externalLink,
  unknown,
}

class ParsedSafeSoloQr {
  const ParsedSafeSoloQr({
    required this.kind,
    required this.raw,
    this.value = '',
  });

  final SafeSoloQrKind kind;
  final String raw;
  final String value;
}

class SafeSoloQrRouter {
  static ParsedSafeSoloQr classify(String rawInput) {
    final raw = rawInput.trim();
    if (raw.isEmpty) {
      return const ParsedSafeSoloQr(kind: SafeSoloQrKind.unknown, raw: '');
    }
    final lower = raw.toLowerCase();

    if (lower.startsWith('safesolo://tg-link') ||
        lower.startsWith('safesolo://tg-login') ||
        RegExp(r'tgqr_[a-f0-9]{16}_[a-f0-9]{8}', caseSensitive: false).hasMatch(raw)) {
      return ParsedSafeSoloQr(kind: SafeSoloQrKind.telegramQrAuth, raw: raw, value: raw);
    }
    if (lower.startsWith('safesolo://watch-pair') || lower.contains('safesolo://watch-pair?')) {
      return ParsedSafeSoloQr(kind: SafeSoloQrKind.watchPair, raw: raw, value: raw);
    }
    if (lower.startsWith('safesolo://server') || lower.contains('safesolo://server?')) {
      return ParsedSafeSoloQr(kind: SafeSoloQrKind.serverConfig, raw: raw, value: raw);
    }
    if (lower.startsWith('safesolo://connect') ||
        lower.contains('/connect?id=') ||
        RegExp(r'^SS-?[A-Z0-9]{6}$', caseSensitive: false).hasMatch(raw.replaceAll(' ', '')) ||
        RegExp(r'^(\+?84|0)\d{8,10}$').hasMatch(raw.replaceAll(RegExp(r'[\s\-\.]'), ''))) {
      return ParsedSafeSoloQr(kind: SafeSoloQrKind.connectFriend, raw: raw, value: raw);
    }
    final tagMatch = RegExp(r'(STAG-[A-Z0-9]+)', caseSensitive: false).firstMatch(raw);
    if (tagMatch != null || lower.contains('/safetags/') || lower.contains('/safetag/')) {
      return ParsedSafeSoloQr(
        kind: SafeSoloQrKind.safeTagIce,
        raw: raw,
        value: tagMatch?.group(1)?.toUpperCase() ?? raw,
      );
    }
    if (lower.startsWith('http://') || lower.startsWith('https://')) {
      return ParsedSafeSoloQr(kind: SafeSoloQrKind.externalLink, raw: raw, value: raw);
    }
    return ParsedSafeSoloQr(kind: SafeSoloQrKind.unknown, raw: raw, value: raw);
  }
}

/// 100% Offline Camera2 + ZXing Universal QR Scanner for SafeSolo.
/// Supports live rear camera scanning, flashlight torch, gallery QR image decoding,
/// and manual SafeID/Phone entry.
class UniversalQrScannerScreen extends StatefulWidget {
  const UniversalQrScannerScreen({super.key});

  @override
  State<UniversalQrScannerScreen> createState() => _UniversalQrScannerScreenState();
}

class _UniversalQrScannerScreenState extends State<UniversalQrScannerScreen>
    with WidgetsBindingObserver {
  static const MethodChannel _nativeMethod = MethodChannel('com.example.safesolo/watch_native');
  static const EventChannel _nativeEvents = EventChannel('com.example.safesolo/watch_sensors');

  final ImagePicker _picker = ImagePicker();
  StreamSubscription<dynamic>? _eventSub;
  Uint8List? _previewFrame;
  bool _torchOn = false;
  bool _isBusy = false;
  bool _scannerActive = false;
  String _statusText = 'Đưa mã QR của người thân vào khung quét...';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!WatchSyncManager.kIsTesting) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final app = context.read<AppProvider>();
        if (app.user != null) {
          FriendService.instance.bindSession(token: app.authToken, userId: app.user!.id);
        }
        _startScanner();
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Automatically restart camera after Android permission dialog closes!
    if (state == AppLifecycleState.resumed && !_scannerActive && !_isBusy && !WatchSyncManager.kIsTesting) {
      _startScanner();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopScanner();
    super.dispose();
  }

  Future<void> _startScanner() async {
    await _eventSub?.cancel();
    _eventSub = _nativeEvents.receiveBroadcastStream().listen(
      (event) {
        if (!mounted || event is! Map) return;
        final type = event['sensorType']?.toString() ?? '';
        if (type == 'QR_PREVIEW_FRAME') {
          final b64 = event['frameBase64']?.toString() ?? '';
          if (b64.isNotEmpty) {
            try {
              setState(() {
                _previewFrame = base64Decode(b64);
                _scannerActive = true;
              });
            } catch (_) {}
          }
        } else if (type == 'QR_CODE_DETECTED') {
          final raw = event['rawValue']?.toString() ?? '';
          if (raw.isNotEmpty && !_isBusy) {
            _handleScannedCode(raw, viaCameraQr: true);
          }
        }
      },
      onError: (_) {},
    );

    try {
      final res = await _nativeMethod.invokeMethod<dynamic>('startQrScanner', {
        'torch': _torchOn,
      });
      if (res is Map && res['started'] != true && mounted) {
        final code = res['code']?.toString() ?? '';
        setState(() {
          _statusText = code == 'PERMISSION_REQUESTED'
              ? 'Hãy chấp nhận quyền Camera rồi bấm "Thử mở lại Camera"'
              : 'Camera tạm bận — bạn có thể chọn ảnh QR từ Thư viện hoặc nhập SafeID.';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _statusText = 'Không thể mở Camera — hãy chọn ảnh QR từ Thư viện hoặc nhập SafeID.';
        });
      }
    }
  }

  Future<void> _stopScanner() async {
    await _eventSub?.cancel();
    _eventSub = null;
    if (!WatchSyncManager.kIsTesting) {
      await _nativeMethod.invokeMethod('stopQrScanner').catchError((_) {});
    }
  }

  Future<void> _toggleTorch() async {
    _torchOn = !_torchOn;
    setState(() {});
    if (!WatchSyncManager.kIsTesting) {
      await _nativeMethod.invokeMethod('setQrTorch', {'enabled': _torchOn}).catchError((_) {});
    }
  }

  Future<void> _pickGalleryQrImage() async {
    final file = await _picker.pickImage(source: ImageSource.gallery, maxWidth: 1600);
    if (file == null || !mounted) return;
    setState(() {
      _isBusy = true;
      _statusText = 'Đang giải mã mã QR từ ảnh...';
    });
    try {
      final raw = await _nativeMethod.invokeMethod<String>('decodeQrFromImage', {
        'filePath': file.path,
      });
      if (!mounted) return;
      if (raw == null || raw.trim().isEmpty) {
        setState(() {
          _isBusy = false;
          _statusText = 'Không tìm thấy mã QR hợp lệ trong ảnh đã chọn.';
        });
        TopToast.show(context, message: 'Không tìm thấy mã QR trong ảnh này!', icon: Icons.qr_code_2_rounded);
        return;
      }
      await _handleScannedCode(raw, viaCameraQr: true);
    } catch (e) {
      if (mounted) {
        setState(() => _isBusy = false);
        TopToast.show(context, message: 'Lỗi đọc ảnh QR: $e', icon: Icons.error_outline_rounded);
      }
    }
  }

  Future<void> _openManualSafeIdDialog() async {
    final ctrl = TextEditingController();
    final entered = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nhập SafeID hoặc SĐT'),
        content: SingleChildScrollView(
          child: TextField(
            controller: ctrl,
            autofocus: true,
            decoration: const InputDecoration(
              hintText: 'VD: SS-843958 hoặc 0913843958',
              prefixIcon: Icon(Icons.badge_outlined),
            ),
            onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Hủy')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Tìm kiếm'),
          ),
        ],
      ),
    );
    if (entered != null && entered.isNotEmpty && mounted) {
      await _handleScannedCode(entered, viaCameraQr: false);
    }
  }

  Future<void> _handleScannedCode(String raw, {required bool viaCameraQr}) async {
    setState(() => _isBusy = true);
    HapticFeedback.heavyImpact();
    await _stopScanner();

    final parsed = SafeSoloQrRouter.classify(raw);
    if (!mounted) return;
    final app = context.read<AppProvider>();

    try {
      switch (parsed.kind) {
        case SafeSoloQrKind.connectFriend:
          final lookup = await FriendService.instance.lookupUser(
            parsed.value,
            token: app.authToken,
            userId: app.user?.id,
          );
          if (!mounted) return;
          await _showFoundUserSheet(lookup, viaCameraQr: viaCameraQr);
          break;

        case SafeSoloQrKind.watchPair:
          final pairUri = Uri.tryParse(parsed.raw);
          final pairCode = (pairUri?.queryParameters['code'] ?? '').trim();
          final uId = app.user?.id ?? '';
          if (pairCode.isEmpty || uId.isEmpty) {
            if (mounted) {
              TopToast.show(
                context,
                message: uId.isEmpty
                    ? 'Vui lòng đăng nhập để ghép nối Galaxy Watch 5.'
                    : 'Mã QR đồng hồ thiếu mã ghép nối hợp lệ.',
                icon: Icons.watch_rounded,
              );
            }
            break;
          }
          final ok = await WatchSyncManager.instance.verifyPairingCode(pairCode, userId: uId);
          if (!mounted) return;
          if (ok) {
            TopToast.show(
              context,
              message: '⌚ Đã ghép nối Galaxy Watch 5 thành công qua QR!',
              icon: Icons.watch_rounded,
            );
            Navigator.of(context).pop(true);
            return;
          } else {
            TopToast.show(
              context,
              message: WatchSyncManager.instance.lastPairingError ?? 'Mã QR ghép nối đồng hồ không hợp lệ hoặc đã hết hạn.',
              icon: Icons.error_outline_rounded,
            );
          }
          break;

        case SafeSoloQrKind.serverConfig:
          final extracted = await AppConstants.parseAndApplyServerPayload(parsed.raw);
          if (extracted != null && extracted.isNotEmpty) {
            if (!mounted) return;
            TopToast.show(
              context,
              message: '✅ Đã cấu hình máy chủ SafeSolo: $extracted',
              icon: Icons.dns_rounded,
            );
            Navigator.of(context).pop(true);
            return;
          }
          break;

        case SafeSoloQrKind.telegramQrAuth:
          final res = await app.claimTelegramBotQr(parsed.raw);
          if (!mounted) return;
          final action = (res['action'] ?? '').toString().toUpperCase();
          final tgHandle = (res['telegramUsername'] ?? '').toString().trim();
          final handleLabel = tgHandle.isNotEmpty ? ' (@$tgHandle)' : '';
          TopToast.show(
            context,
            message: action == 'LOGGED_IN'
                ? '✅ Đăng nhập SafeSolo qua Mã QR Telegram$handleLabel thành công!'
                : '✅ Đã liên kết tài khoản Telegram$handleLabel thành công!',
            icon: Icons.send_rounded,
          );
          Navigator.of(context).pop(true);
          return;

        case SafeSoloQrKind.safeTagIce:
          final tagCode = parsed.value;
          final baseRoot = AppConstants.backendBaseUrl.replaceFirst(RegExp(r'/api$'), '');
          final uri = Uri.parse(
            parsed.raw.startsWith('http') ? parsed.raw : '$baseRoot/api/safetags/public/$tagCode',
          );
          if (await canLaunchUrl(uri)) {
            await launchUrl(uri, mode: LaunchMode.externalApplication);
          }
          if (mounted) {
            TopToast.show(context, message: '🏥 Đã mở Hồ sơ Y tế Khẩn cấp SafeTag $tagCode', icon: Icons.medical_information_rounded);
          }
          break;

        case SafeSoloQrKind.externalLink:
          final uri = Uri.tryParse(parsed.raw);
          if (uri != null && await canLaunchUrl(uri)) {
            await launchUrl(uri, mode: LaunchMode.externalApplication);
          }
          break;

        case SafeSoloQrKind.unknown:
          // Try backend lookup as fallback in case user scanned a custom ID
          try {
            final lookup = await FriendService.instance.lookupUser(parsed.raw);
            if (mounted) {
              await _showFoundUserSheet(lookup, viaCameraQr: viaCameraQr);
              break;
            }
          } catch (_) {
            if (mounted) {
              TopToast.show(
                context,
                message: 'Mã QR không thuộc định dạng SafeSolo: ${parsed.raw}',
                icon: Icons.qr_code_rounded,
              );
            }
          }
          break;
      }
    } catch (e) {
      if (mounted) {
        TopToast.show(
          context,
          message: e.toString().replaceFirst('Exception: ', ''),
          icon: Icons.error_outline_rounded,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isBusy = false);
        if (!WatchSyncManager.kIsTesting) {
          unawaited(_startScanner());
        }
      }
    }
  }

  Future<void> _showFoundUserSheet(
    Map<String, dynamic> lookup, {
    required bool viaCameraQr,
  }) async {
    final user = Map<String, dynamic>.from(lookup['user'] as Map? ?? const {});
    final targetId = (user['id'] ?? '').toString();
    final targetName = (user['fullName'] ?? 'Người dùng SafeSolo').toString();
    final targetSafeId = (user['safeId'] ?? '').toString();
    final targetPhone = (user['phoneNumber'] ?? '').toString();
    final isOnline = user['isOnline'] == true;
    final relationStatus = (lookup['relationStatus'] ?? 'NONE').toString();
    final isAdminDirect = (lookup['isAdminDirect'] == true ||
            lookup['canDirectCommunicate'] == true ||
            (context.read<AppProvider>().user?.isAdmin ?? false)) &&
        relationStatus != 'SELF' &&
        relationStatus != 'BLOCKED';
    final qrVerified = lookup['qrVerified'] == true;
    final qrToken = lookup['qrToken']?.toString();

    String selectedRelation = (lookup['relationshipType'] ?? 'GUARDIAN_SOS').toString();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0F172A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 44,
                    height: 4,
                    decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(999)),
                  ),
                  const SizedBox(height: 16),
                  CircleAvatar(
                    radius: 34,
                    backgroundColor: const Color(0xFF10B981),
                    child: Text(
                      targetName.isNotEmpty ? targetName[0].toUpperCase() : 'S',
                      style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w900),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    targetName,
                    style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '$targetSafeId${targetPhone.isNotEmpty ? ' · $targetPhone' : ''}${isOnline ? ' · ● Online' : ''}',
                    style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
                  ),
                  if (qrVerified) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: const Text(
                        '✓ Mã QR gặp mặt hợp lệ — Kết bạn tức thì',
                        style: TextStyle(color: Color(0xFF6EE7B7), fontSize: 11.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  if (relationStatus == 'SELF')
                    const Text(
                      'Đây là mã QR SafeID của chính bạn!',
                      style: TextStyle(color: Colors.white70),
                    )
                  else if (relationStatus == 'ACCEPTED' || isAdminDirect) ...[
                    Text(
                      relationStatus == 'ACCEPTED'
                          ? 'Hai bạn đã kết nối trên SafeSolo ✅'
                          : '🛡️ Đặc quyền Admin · Nhắn tin & gọi không cần kết bạn',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Color(0xFF6EE7B7), fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: () {
                              Navigator.pop(ctx);
                              final me = context.read<AppProvider>().user;
                              if (me != null) {
                                SafeCallService.instance.startOutgoingCall(
                                  callerId: me.id,
                                  callerName: me.name,
                                  callerPhone: me.phoneNumber,
                                  calleeId: targetId,
                                  calleeName: targetName,
                                  calleePhone: targetPhone,
                                  type: SafeCallType.voice,
                                  bypassFriendship: isAdminDirect || me.isAdmin,
                                );
                              }
                            },
                            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF10B981)),
                            icon: const Icon(Icons.call_rounded, color: Colors.white, size: 18),
                            label: const Text('Gọi thoại', style: TextStyle(color: Colors.white)),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: () {
                              Navigator.pop(ctx);
                              Navigator.of(context).pop(true);
                              context.read<AppProvider>().requestOpenMessagesTab(
                                    targetUserId: targetId,
                                    targetName: targetName,
                                  );
                            },
                            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2563EB)),
                            icon: const Icon(Icons.chat_bubble_rounded, color: Colors.white, size: 18),
                            label: const Text('Nhắn tin', style: TextStyle(color: Colors.white)),
                          ),
                        ),
                      ],
                    ),
                  ] else ...[
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Chọn vai trò an toàn:',
                        style: TextStyle(color: Colors.white70, fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _relChip(
                          'GUARDIAN_SOS',
                          '🛡️ Người bảo hộ SOS',
                          selectedRelation,
                          (v) => setSheetState(() => selectedRelation = v),
                        ),
                        _relChip(
                          'CLOSE_FRIEND',
                          '🤝 Bạn thân',
                          selectedRelation,
                          (v) => setSheetState(() => selectedRelation = v),
                        ),
                        _relChip(
                          'NEIGHBOR',
                          '🏘️ Hàng xóm',
                          selectedRelation,
                          (v) => setSheetState(() => selectedRelation = v),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF10B981),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                        onPressed: () async {
                          final app = context.read<AppProvider>();
                          try {
                            final res = await FriendService.instance.sendFriendRequest(
                              targetUserId: targetId,
                              relationshipType: selectedRelation,
                              connectedVia: viaCameraQr ? 'QR_SCAN' : 'SAFE_ID',
                              qrToken: qrToken,
                              token: app.authToken,
                              userId: app.user?.id,
                            );
                            if (!ctx.mounted) return;
                            Navigator.pop(ctx);
                            if (!mounted) return;
                            final autoOk = res['autoAccepted'] == true;
                            TopToast.show(
                              context,
                              message: autoOk
                                  ? '✅ Đã kết bạn trực tiếp với $targetName!'
                                  : '📨 Đã gửi lời mời kết bạn tới $targetName!',
                              icon: Icons.verified_user_rounded,
                            );
                            if (autoOk) {
                              Navigator.of(context).pop(true);
                            }
                          } catch (e) {
                            if (mounted) {
                              TopToast.show(context, message: 'Lỗi kết bạn: $e', icon: Icons.error_outline_rounded);
                            }
                          }
                        },
                        icon: const Icon(Icons.person_add_alt_1_rounded),
                        label: Text(
                          qrVerified ? 'Kết bạn ngay lập tức' : 'Gửi lời mời kết bạn',
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _relChip(String value, String label, String selected, ValueChanged<String> onTap) {
    final active = selected == value;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(color: active ? Colors.white : Colors.white70, fontSize: 12, fontWeight: FontWeight.w700),
      ),
      selected: active,
      selectedColor: const Color(0xFF10B981),
      backgroundColor: const Color(0xFF1E293B),
      onSelected: (_) => onTap(value),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const Key('universal_qr_scanner_screen'),
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (_previewFrame != null)
            Image.memory(
              _previewFrame!,
              fit: BoxFit.cover,
              gaplessPlayback: true,
            )
          else
            Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFF0F172A), Color(0xFF020617)],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
              child: const Center(
                child: Icon(Icons.qr_code_scanner_rounded, color: Colors.white24, size: 96),
              ),
            ),

          // Scan Frame Overlay
          Center(
            child: Container(
              width: 248,
              height: 248,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(28),
                border: Border.all(color: const Color(0xFF34D399), width: 3),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF10B981).withValues(alpha: 0.28),
                    blurRadius: 24,
                  ),
                ],
              ),
            ),
          ),

          SafeArea(
            child: Column(
              children: [
                // Top Bar
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.close_rounded, color: Colors.white, size: 28),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      const Expanded(
                        child: Text(
                          'Quét mã QR SafeSolo',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800),
                        ),
                      ),
                      IconButton(
                        key: const Key('qr_torch_btn'),
                        tooltip: 'Đèn pin',
                        icon: Icon(
                          _torchOn ? Icons.flash_on_rounded : Icons.flash_off_rounded,
                          color: _torchOn ? const Color(0xFFFBBF24) : Colors.white,
                        ),
                        onPressed: _toggleTorch,
                      ),
                    ],
                  ),
                ),

                Container(
                  margin: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.62),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    _statusText,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),

                const Spacer(),

                if (!_scannerActive && !WatchSyncManager.kIsTesting)
                  TextButton.icon(
                    onPressed: _startScanner,
                    icon: const Icon(Icons.refresh_rounded, color: Color(0xFF34D399)),
                    label: const Text('Thử mở lại Camera', style: TextStyle(color: Color(0xFF34D399))),
                  ),

                // Bottom Action Bar: Gallery QR · My QR Card · Enter SafeID
                Container(
                  margin: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F172A).withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: _bottomTool(
                          key: const Key('qr_gallery_btn'),
                          icon: Icons.photo_library_rounded,
                          label: 'Ảnh QR',
                          onTap: _isBusy ? null : _pickGalleryQrImage,
                        ),
                      ),
                      Expanded(
                        child: _bottomTool(
                          key: const Key('qr_my_code_btn'),
                          icon: Icons.qr_code_2_rounded,
                          label: 'Mã của tôi',
                          onTap: () {
                            Navigator.of(context).pushReplacement(
                              MaterialPageRoute<void>(
                                builder: (_) => const FriendsHubPage(initialTabIndex: 2),
                              ),
                            );
                          },
                        ),
                      ),
                      Expanded(
                        child: _bottomTool(
                          key: const Key('qr_manual_id_btn'),
                          icon: Icons.keyboard_rounded,
                          label: 'Nhập SafeID',
                          onTap: _isBusy ? null : _openManualSafeIdDialog,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          if (_isBusy)
            Container(
              color: Colors.black54,
              child: const Center(child: CircularProgressIndicator(color: AppColors.primary)),
            ),
        ],
      ),
    );
  }

  Widget _bottomTool({
    required Key key,
    required IconData icon,
    required String label,
    VoidCallback? onTap,
  }) {
    return InkWell(
      key: key,
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white, size: 22),
            const SizedBox(height: 5),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white70, fontSize: 11.5, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}
