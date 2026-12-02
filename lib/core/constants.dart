import 'dart:convert';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppConstants {
  static final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  static const String _defaultCloudBaseUrl =
      'https://safesolo-102342.eastasia.cloudapp.azure.com/api';
  static const String _localhostBaseUrl = 'http://127.0.0.1:4000/api';
  static const Set<String> _legacyLocalDevUrls = {
    'http://192.168.1.10:4000/api',
    'http://127.0.0.1:4000/api',
    'http://localhost:4000/api',
    'http://10.0.2.2:4000/api',
  };
  static const String _defaultMapTilerStyle = 'streets-v2';
  static const String _envApiBaseUrl = String.fromEnvironment('API_BASE_URL');

  static String _customBaseUrl = '';
  static const String customBaseUrlStorageKey = 'safesolo_custom_base_url';
  static const String legacyCustomApiUrlStorageKey = 'safesolo_custom_api_url';

  static String normalizeBaseUrl(String url) {
    var clean = url.trim().replaceAll(RegExp(r'/+$'), '');
    if (clean.isEmpty) return '';
    if (!clean.startsWith('http://') && !clean.startsWith('https://')) {
      clean = 'https://$clean';
    }
    if (!clean.endsWith('/api') && !clean.endsWith('/api/v1')) {
      clean = '$clean/api';
    }
    return clean;
  }

  static Future<void> setCustomBaseUrl(String url) async {
    _customBaseUrl = url.trim().isEmpty ? '' : normalizeBaseUrl(url);
    await _persistCustomBaseUrl(_customBaseUrl);
  }

  static Future<void> setHostIp(String ip, {int port = 4000}) async {
    final cleanIp = ip.trim().replaceAll('http://', '').replaceAll('https://', '').split('/')[0];
    final host = cleanIp.contains(':') ? cleanIp : '$cleanIp:$port';
    await setCustomBaseUrl('http://$host/api');
  }

  /// Phân tích nhiều định dạng cấu hình máy chủ dán vào Settings / QR Deep Link:
  /// - `safesolo://server?url=http://192.168.1.5:4000/api`
  /// - JSON `{"apiUrl": "http://..."}` hoặc `{"url": "http://..."}`
  /// - IP thuần `192.168.1.5` hoặc `192.168.1.5:4000` -> `http://192.168.1.5:4000/api`
  /// - URL đầy đủ `http://...` hoặc `https://...`
  static String? parseServerPayload(String rawInput) {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) return null;

    if (trimmed.startsWith('safesolo://')) {
      final uri = Uri.tryParse(trimmed);
      final target = uri?.queryParameters['url'] ?? uri?.queryParameters['apiUrl'];
      if (target != null && target.trim().isNotEmpty) {
        return normalizeBaseUrl(target);
      }
      return null;
    }

    if (trimmed.startsWith('{') && trimmed.endsWith('}')) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map) {
          final candidate = decoded['apiUrl'] ?? decoded['url'] ?? decoded['baseUrl'];
          if (candidate != null && candidate.toString().trim().isNotEmpty) {
            return normalizeBaseUrl(candidate.toString());
          }
        }
      } catch (_) {
        return null;
      }
    }

    final ipv4Regex = RegExp(r'^\d{1,3}(?:\.\d{1,3}){3}(?::\d{1,5})?$');
    if (ipv4Regex.hasMatch(trimmed)) {
      final host = trimmed.contains(':') ? trimmed : '$trimmed:4000';
      return normalizeBaseUrl('http://$host/api');
    }

    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return normalizeBaseUrl(trimmed);
    }

    return normalizeBaseUrl(trimmed);
  }

  static Future<String?> parseAndApplyServerPayload(String rawInput) async {
    final parsed = parseServerPayload(rawInput);
    if (parsed == null || parsed.isEmpty) return null;
    await setCustomBaseUrl(parsed);
    return parsed;
  }

  static Future<void> _persistCustomBaseUrl(String url) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (url.isEmpty) {
        await prefs.remove(customBaseUrlStorageKey);
        await prefs.remove(legacyCustomApiUrlStorageKey);
      } else {
        await prefs.setString(customBaseUrlStorageKey, url);
        await prefs.setString(legacyCustomApiUrlStorageKey, url);
      }
    } catch (_) {}
  }

  static Future<void> loadPersistedBaseUrl() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved =
          prefs.getString(customBaseUrlStorageKey) ??
          prefs.getString(legacyCustomApiUrlStorageKey);
      if (saved != null && saved.trim().isNotEmpty) {
        final normalizedSaved = normalizeBaseUrl(saved);
        final isAndroidDevice = !kIsWeb &&
            (() {
              try {
                return Platform.isAndroid;
              } catch (_) {
                return false;
              }
            })();
        // Nếu APK build với cloud API_BASE_URL (hoặc chạy trên Android thật mặc định Azure)
        // mà máy vẫn còn lưu IP LAN/localhost cũ từ lúc dev cắm dây, tự xóa override cũ để nối thẳng Azure 24/7.
        if ((_envApiBaseUrl.isNotEmpty || isAndroidDevice) &&
            _legacyLocalDevUrls.contains(normalizedSaved)) {
          _customBaseUrl = '';
          await _persistCustomBaseUrl('');
        } else {
          _customBaseUrl = normalizedSaved;
        }
      } else {
        _customBaseUrl = '';
      }
    } catch (_) {}
  }

  static String get customBaseUrl => _customBaseUrl;

  static String get backendBaseUrl {
    if (_customBaseUrl.isNotEmpty) {
      return _customBaseUrl;
    }
    if (_envApiBaseUrl.isNotEmpty) {
      return normalizeBaseUrl(_envApiBaseUrl);
    }

    if (!kIsWeb) {
      try {
        if (Platform.isAndroid) {
          return _defaultCloudBaseUrl;
        }
      } catch (_) {}
    }

    return _localhostBaseUrl;
  }

  static String get backendOrigin {
    final base = backendBaseUrl;
    return base.replaceFirst(RegExp(r'/api(/v1)?/?$'), '');
  }

  /// Origin của Cổng Web Công Khai (/track/:token, /journey/:token, /invite/:code)
  /// Tự giữ nguyên origin HTTPS (Azure Caddy 443) và chỉ ánh xạ port 4000 -> 5173 khi chạy LAN dev.
  static String get publicWebBaseUrl {
    const envWebUrl = String.fromEnvironment('PUBLIC_WEB_URL');
    if (envWebUrl.trim().isNotEmpty) {
      return envWebUrl.trim().replaceAll(RegExp(r'/+$'), '');
    }
    final uri = Uri.tryParse(backendOrigin);
    if (uri != null && uri.host.isNotEmpty) {
      final scheme = uri.scheme.isNotEmpty ? uri.scheme : 'http';
      final host = uri.host == '10.0.2.2' ? 'localhost' : uri.host;
      if (scheme == 'https' || !uri.hasPort || uri.port == 80 || uri.port == 443) {
        return '$scheme://$host';
      }
      if (uri.port == 4000) {
        return '$scheme://$host:5173';
      }
      return '$scheme://$host:${uri.port}';
    }
    return 'http://localhost:5173';
  }

  static String publicJourneyUrl(String shareToken) =>
      '$publicWebBaseUrl/journey/$shareToken';

  static String publicTrackUrl(String shareToken) =>
      '$publicWebBaseUrl/track/$shareToken';

  static String publicInviteUrl(String inviteCode) =>
      '$publicWebBaseUrl/invite/$inviteCode';

  static String resolveMediaUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('http://') ||
        trimmed.startsWith('https://') ||
        trimmed.startsWith('data:')) {
      return trimmed;
    }
    final cleanPath = trimmed.replaceFirst(RegExp(r'^/+'), '');
    return '$backendOrigin/$cleanPath';
  }

  static const String userIdStorageKey = 'safesolo_user_id';

  static String get mapTilerApiKey {
    const value = String.fromEnvironment('MAPTILER_API_KEY');
    return value;
  }

  static String get mapTilerStyle {
    const value = String.fromEnvironment('MAPTILER_STYLE');
    return value.isNotEmpty ? value : _defaultMapTilerStyle;
  }

  static bool get hasMapTiler => mapTilerApiKey.isNotEmpty;

  static String get firebaseApiKey {
    const value = String.fromEnvironment('FIREBASE_API_KEY');
    return value;
  }

  static String get firebaseAppId {
    const value = String.fromEnvironment('FIREBASE_APP_ID');
    return value;
  }

  static String get firebaseMessagingSenderId {
    const value = String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID');
    return value;
  }

  static String get firebaseProjectId {
    const value = String.fromEnvironment('FIREBASE_PROJECT_ID');
    return value;
  }

  static String get firebaseStorageBucket {
    const value = String.fromEnvironment('FIREBASE_STORAGE_BUCKET');
    return value;
  }

  static bool get hasFirebaseConfig =>
      firebaseApiKey.isNotEmpty &&
      firebaseAppId.isNotEmpty &&
      firebaseMessagingSenderId.isNotEmpty &&
      firebaseProjectId.isNotEmpty;

  static bool get firebasePushEnabled {
    const value = String.fromEnvironment('FIREBASE_PUSH_ENABLED');
    if (value.isEmpty) {
      return hasFirebaseConfig;
    }
    return value.toLowerCase() == 'true';
  }

  static String? mapTilerRasterTileUrl(int x, int y, int zoom) {
    if (!hasMapTiler) {
      return null;
    }
    return 'https://api.maptiler.com/maps/$mapTilerStyle/$zoom/$x/$y.png?key=$mapTilerApiKey';
  }
}
