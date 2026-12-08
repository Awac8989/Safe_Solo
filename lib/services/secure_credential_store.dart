import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'watch_sync_manager.dart';

/// Nhóm 59 P1-2: Kho lưu trữ thông tin nhạy cảm (JWT token, Safe/Duress/Stealth PIN)
/// dùng Android Keystore / EncryptedSharedPreferences thay vì SharedPreferences thuần.
/// Tự động dùng in-memory store trong môi trường unit test để tránh treo native channel.
class SecureCredentialStore {
  SecureCredentialStore._();
  static final SecureCredentialStore instance = SecureCredentialStore._();

  static const String keyAuthToken = 'safesolo_secure_auth_token_v1';
  static const String keyRefreshToken = 'safesolo_secure_refresh_token_v1';
  static const String keySafePin = 'safesolo_secure_safe_pin_v1';
  static const String keyDuressPin = 'safesolo_secure_duress_pin_v1';
  static const String keyStealthPin = 'safesolo_secure_stealth_pin_v1';
  static const String keyWatchAuthToken = 'safesolo_secure_watch_token_v1';

  final FlutterSecureStorage _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );
  final Map<String, String> _memoryFallback = <String, String>{};

  bool get _useMemoryOnly => WatchSyncManager.kIsTesting || kIsWeb;

  Future<String?> read(String key) async {
    if (_useMemoryOnly) {
      return _memoryFallback[key];
    }
    try {
      return await _storage.read(key: key);
    } catch (e) {
      debugPrint('[SecureCredentialStore] read fallback ($key): $e');
      return _memoryFallback[key];
    }
  }

  Future<void> write(String key, String? value) async {
    final clean = value?.trim();
    if (clean == null || clean.isEmpty) {
      await delete(key);
      return;
    }
    _memoryFallback[key] = clean;
    if (_useMemoryOnly) return;
    try {
      await _storage.write(key: key, value: clean);
    } catch (e) {
      debugPrint('[SecureCredentialStore] write fallback ($key): $e');
    }
  }

  Future<void> delete(String key) async {
    _memoryFallback.remove(key);
    if (_useMemoryOnly) return;
    try {
      await _storage.delete(key: key);
    } catch (e) {
      debugPrint('[SecureCredentialStore] delete fallback ($key): $e');
    }
  }

  Future<String?> readAuthToken() => read(keyAuthToken);
  Future<void> writeAuthToken(String? token) => write(keyAuthToken, token);

  Future<String?> readRefreshToken() => read(keyRefreshToken);
  Future<void> writeRefreshToken(String? token) => write(keyRefreshToken, token);
  Future<void> clearRefreshToken() => delete(keyRefreshToken);

  Future<String?> readPin(String key) => read(key);
  Future<void> writePin(String key, String? value) => write(key, value);

  Future<void> clearAll() async {
    _memoryFallback.clear();
    if (_useMemoryOnly) return;
    try {
      await _storage.deleteAll();
    } catch (e) {
      debugPrint('[SecureCredentialStore] clearAll fallback: $e');
    }
  }
}
