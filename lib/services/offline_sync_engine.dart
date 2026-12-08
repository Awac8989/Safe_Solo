import 'dart:async';
import 'dart:convert';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api_service.dart';

class QueuedRequest {
  final String id;
  final String endpoint;
  final String method;
  final Map<String, dynamic> body;
  final int timestampMs;
  final int priority; // 0 = CRITICAL (SOS/FALL/DURESS/WATCH), 1 = NORMAL

  QueuedRequest({
    required this.id,
    required this.endpoint,
    required this.method,
    required this.body,
    required this.timestampMs,
    this.priority = 1,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'endpoint': endpoint,
    'method': method,
    'body': body,
    'timestampMs': timestampMs,
    'priority': priority,
  };

  factory QueuedRequest.fromJson(Map<String, dynamic> json) => QueuedRequest(
    id: json['id'] as String,
    endpoint: json['endpoint'] as String,
    method: json['method'] as String,
    body: Map<String, dynamic>.from(json['body'] as Map),
    timestampMs: json['timestampMs'] as int,
    priority: (json['priority'] as num?)?.toInt() ?? 1,
  );
}

class OfflineSyncEngine {
  OfflineSyncEngine._();
  static final OfflineSyncEngine instance = OfflineSyncEngine._();

  static const String _queueKey = 'offline_sync_queue';

  final ValueNotifier<bool> isOfflineMode = ValueNotifier(false);
  final ValueNotifier<bool> authExpired = ValueNotifier(false);
  final ValueNotifier<double> syncProgress = ValueNotifier(0.0);
  final ValueNotifier<int> pendingCount = ValueNotifier(0);

  List<QueuedRequest> _queue = [];
  int _idSeq = 0;
  bool _isFlushing = false;
  bool _initialized = false;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;

  @visibleForTesting
  Future<void> Function(QueuedRequest req)? requestSenderOverrideForTest;

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_queueKey);
      if (raw != null) {
        final list = jsonDecode(raw) as List;
        _queue = list.map((e) => QueuedRequest.fromJson(e as Map<String, dynamic>)).toList();
        _queue.sort((a, b) => a.timestampMs.compareTo(b.timestampMs));
        pendingCount.value = _queue.length;
        if (_queue.isNotEmpty) {
          isOfflineMode.value = true;
          unawaited(flushQueue());
        }
      }
    } catch (e) {
      debugPrint('[OfflineSyncEngine] Failed loading queue: $e');
    }

    try {
      _connectivitySub?.cancel();
      _connectivitySub = Connectivity().onConnectivityChanged.listen((results) {
        final hasConnection = results.any((r) => r != ConnectivityResult.none);
        if (hasConnection && _queue.isNotEmpty) {
          debugPrint('[OfflineSyncEngine] Connectivity restored -> flushing ${_queue.length} queued items...');
          unawaited(flushQueue());
        }
      });
    } catch (e) {
      debugPrint('[OfflineSyncEngine] Connectivity listener skipped: $e');
    }
  }

  Future<void> _saveQueue() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final data = _queue.map((e) => e.toJson()).toList();
      await prefs.setString(_queueKey, jsonEncode(data));
    } catch (_) {}
    pendingCount.value = _queue.length;
  }

  static int inferPriority(String endpoint, Map<String, dynamic> body) {
    final ep = endpoint.toLowerCase();
    final p = (body['priority'] ?? body['severityLevel'] ?? '').toString().toUpperCase();
    if (ep.contains('/sos') ||
        ep.contains('/radar/broadcast') ||
        ep.contains('/emergency') ||
        ep.contains('/fall') ||
        ep.contains('/duress') ||
        ep.contains('/watch/packet') ||
        p == 'CRITICAL' ||
        p == 'P0_SILENT' ||
        p == 'P1_CRITICAL') {
      return 0;
    }
    return 1;
  }

  Future<void> enqueueRequest({
    required String endpoint,
    String method = 'POST',
    required Map<String, dynamic> body,
    int? priority,
  }) async {
    final normalized = endpoint.startsWith('/api/') ? endpoint.substring(4) : endpoint;
    final resolvedPriority = priority ?? inferPriority(normalized, body);
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    _idSeq += 1;
    final req = QueuedRequest(
      id: '${nowMs}_$_idSeq',
      endpoint: normalized,
      method: method.toUpperCase(),
      body: {
        ...body,
        '_clientTimestamp': DateTime.now().toIso8601String(),
      },
      timestampMs: nowMs,
      priority: resolvedPriority,
    );
    _queue.add(req);
    await _saveQueue();
    isOfflineMode.value = true;
  }

  Future<int> flushQueue() async {
    if (_queue.isEmpty || _isFlushing) {
      if (_queue.isEmpty) isOfflineMode.value = false;
      return 0;
    }

    _isFlushing = true;
    isOfflineMode.value = false;
    final total = _queue.length;
    int processed = 0;

    final currentQueue = List<QueuedRequest>.from(_queue)
      ..sort((a, b) {
        final byPriority = a.priority.compareTo(b.priority);
        return byPriority != 0 ? byPriority : a.timestampMs.compareTo(b.timestampMs);
      });

    for (final req in currentQueue) {
      try {
        final idempotencyHeaders = {'Idempotency-Key': req.id};
        if (requestSenderOverrideForTest != null) {
          await requestSenderOverrideForTest!(req);
        } else if (req.method == 'POST') {
          await ApiService.instance.postRaw(
            req.endpoint,
            req.body,
            extraHeaders: idempotencyHeaders,
          );
        } else if (req.method == 'PUT') {
          await ApiService.instance.putRaw(
            req.endpoint,
            req.body,
            extraHeaders: idempotencyHeaders,
          );
        } else if (req.method == 'PATCH') {
          await ApiService.instance.patchRaw(
            req.endpoint,
            req.body,
            extraHeaders: idempotencyHeaders,
          );
        } else if (req.method == 'DELETE') {
          await ApiService.instance.deleteRaw(
            req.endpoint,
            body: req.body,
            extraHeaders: idempotencyHeaders,
          );
        }

        if (authExpired.value) {
          authExpired.value = false;
        }
        _queue.removeWhere((e) => e.id == req.id);
        await _saveQueue();

        processed++;
        syncProgress.value = processed / total;
      } catch (e) {
        bool isPermanentClientError = false;
        bool isUnauthorized401 = false;
        if (e is ApiHttpException) {
          // Nhóm 62 (P0-A7): 401 Unauthorized phải giữ lại trong hàng đợi & tách riêng banner hết phiên (không báo nhầm Ngoại tuyến)
          if (e.statusCode == 401) {
            isUnauthorized401 = true;
            isPermanentClientError = false;
          } else {
            isPermanentClientError =
                e.statusCode == 400 ||
                e.statusCode == 403 ||
                e.statusCode == 404 ||
                e.statusCode == 422;
          }
        } else {
          final msg = e.toString().toLowerCase();
          isUnauthorized401 = msg.contains('401') || msg.contains('unauthorized');
          isPermanentClientError = !isUnauthorized401 &&
              (msg.contains('user not found') ||
                  msg.contains('not found') ||
                  msg.contains('400') ||
                  msg.contains('403') ||
                  msg.contains('404'));
        }
        debugPrint('[OfflineSyncEngine] Failed sync req ${req.id}: $e');
        if (isPermanentClientError) {
          _queue.removeWhere((item) => item.id == req.id);
          await _saveQueue();
          processed++;
          syncProgress.value = processed / total;
          continue;
        }
        if (isUnauthorized401) {
          authExpired.value = true;
          isOfflineMode.value = false;
        } else {
          isOfflineMode.value = true;
        }
        break;
      }
    }

    _isFlushing = false;
    Future.delayed(const Duration(seconds: 2), () {
      if (syncProgress.value >= 1.0) syncProgress.value = 0.0;
    });
    return processed;
  }

  @visibleForTesting
  Future<void> resetForTesting() async {
    await _connectivitySub?.cancel();
    _connectivitySub = null;
    _queue.clear();
    _idSeq = 0;
    _isFlushing = false;
    _initialized = false;
    requestSenderOverrideForTest = null;
    isOfflineMode.value = false;
    authExpired.value = false;
    syncProgress.value = 0.0;
    pendingCount.value = 0;
    await _saveQueue();
  }
}
