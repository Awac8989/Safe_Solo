import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'watch_sync_manager.dart';

/// Dữ liệu nhận được khi người dùng bấm Chia sẻ (Share -> SafeSolo)
/// từ ứng dụng khác (TikTok, YouTube, Facebook, Instagram, Chrome, Thư viện...).
class IncomingSharePayload {
  const IncomingSharePayload({
    required this.kind,
    this.text = '',
    this.url = '',
    this.subject = '',
    this.mimeType = '',
    this.filePaths = const [],
  });

  /// `LINK` | `TEXT` | `VIDEO` | `IMAGE`
  final String kind;
  final String text;
  final String url;
  final String subject;
  final String mimeType;
  final List<String> filePaths;

  bool get hasUrl => url.trim().isNotEmpty;
  bool get hasMedia => filePaths.isNotEmpty;
  bool get isVideoFile => kind == 'VIDEO' && filePaths.isNotEmpty;
  bool get isImageFile => kind == 'IMAGE' && filePaths.isNotEmpty;

  factory IncomingSharePayload.fromMap(Map<dynamic, dynamic> raw) {
    final pathsRaw = raw['filePaths'];
    final paths = pathsRaw is List
        ? pathsRaw.map((e) => e.toString()).where((p) => p.isNotEmpty).toList()
        : const <String>[];
    final text = (raw['text'] ?? '').toString().trim();
    var url = (raw['url'] ?? '').toString().trim();
    if (url.isEmpty && text.isNotEmpty) {
      final m = RegExp(r'https?://[^\s<>")\]]+').firstMatch(text);
      if (m != null) url = m.group(0) ?? '';
    }
    final kind = (raw['kind'] ?? (paths.isNotEmpty ? 'VIDEO' : (url.isNotEmpty ? 'LINK' : 'TEXT')))
        .toString()
        .toUpperCase();
    return IncomingSharePayload(
      kind: kind,
      text: text,
      url: url,
      subject: (raw['subject'] ?? '').toString().trim(),
      mimeType: (raw['mimeType'] ?? '').toString().trim(),
      filePaths: paths,
    );
  }
}

/// Nhóm 50: Cầu nối nhận Share Intent từ Android Native (`com.example.safesolo/share_native`).
class NativeShareReceiverService {
  NativeShareReceiverService._();
  static final NativeShareReceiverService instance = NativeShareReceiverService._();

  static const MethodChannel _channel = MethodChannel('com.example.safesolo/share_native');

  void Function(IncomingSharePayload payload)? _listener;
  bool _handlerBound = false;

  void attach(void Function(IncomingSharePayload payload) onShareReceived) {
    if (kIsWeb || WatchSyncManager.kIsTesting) return;
    _listener = onShareReceived;
    if (!_handlerBound) {
      _handlerBound = true;
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'onIncomingShare' && call.arguments is Map) {
          final payload = IncomingSharePayload.fromMap(call.arguments as Map);
          _listener?.call(payload);
        }
      });
    }
    _consumePending();
  }

  void detach() {
    _listener = null;
  }

  Future<void> _consumePending() async {
    try {
      final raw = await _channel.invokeMethod<dynamic>('consumePendingShare');
      if (raw is Map) {
        final payload = IncomingSharePayload.fromMap(raw);
        _listener?.call(payload);
      }
    } catch (e) {
      debugPrint('[NativeShareReceiverService] consumePendingShare skipped: $e');
    }
  }
}
