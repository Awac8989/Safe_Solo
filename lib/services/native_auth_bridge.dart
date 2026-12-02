import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'watch_sync_manager.dart';

class DeviceAuthIdentity {
  final String deviceId;
  final String deviceName;
  final bool biometricAvailable;

  const DeviceAuthIdentity({
    required this.deviceId,
    required this.deviceName,
    required this.biometricAvailable,
  });
}

class BiometricAuthResult {
  final bool authenticated;
  final String code;
  final String? error;

  const BiometricAuthResult({
    required this.authenticated,
    required this.code,
    this.error,
  });
}

class NativeAuthBridge {
  static const MethodChannel _channel = MethodChannel('com.example.safesolo/auth_native');

  static Future<DeviceAuthIdentity> getDeviceIdentity() async {
    if (WatchSyncManager.kIsTesting) {
      return const DeviceAuthIdentity(
        deviceId: 'test_safesolo_device',
        deviceName: 'SafeSolo Test Device',
        biometricAvailable: false,
      );
    }
    if (kIsWeb) {
      return const DeviceAuthIdentity(
        deviceId: 'web_safesolo_browser',
        deviceName: 'Trình duyệt Web SafeSolo',
        biometricAvailable: false,
      );
    }
    try {
      final raw = await _channel.invokeMethod<dynamic>('getDeviceIdentity');
      if (raw is Map) {
        final deviceId = (raw['deviceId'] ?? '').toString().trim();
        final deviceName = (raw['deviceName'] ?? '').toString().trim();
        final bio = raw['biometricAvailable'] == true;
        return DeviceAuthIdentity(
          deviceId: deviceId.isNotEmpty ? deviceId : 'android_safesolo_device',
          deviceName: deviceName.isNotEmpty ? deviceName : 'Thiết bị Android SafeSolo',
          biometricAvailable: bio,
        );
      }
    } catch (_) {}
    return const DeviceAuthIdentity(
      deviceId: 'android_safesolo_device',
      deviceName: 'Thiết bị Android SafeSolo',
      biometricAvailable: false,
    );
  }

  static Future<BiometricAuthResult> authenticateBiometric({
    String title = 'Mở khóa SafeSolo',
    String subtitle = 'Quét vân tay hoặc khuôn mặt để đăng nhập nhanh an toàn',
  }) async {
    if (kIsWeb) {
      return const BiometricAuthResult(
        authenticated: false,
        code: 'UNSUPPORTED_WEB',
        error: 'Trình duyệt Web chưa hỗ trợ mở khóa sinh trắc học thiết bị.',
      );
    }
    try {
      final raw = await _channel.invokeMethod<dynamic>('authenticateBiometric', {
        'title': title,
        'subtitle': subtitle,
      });
      if (raw is Map) {
        return BiometricAuthResult(
          authenticated: raw['authenticated'] == true,
          code: (raw['code'] ?? 'UNKNOWN').toString(),
          error: raw['error']?.toString(),
        );
      }
    } on PlatformException catch (e) {
      return BiometricAuthResult(
        authenticated: false,
        code: e.code,
        error: e.message ?? 'Không thể xác thực sinh trắc học.',
      );
    } catch (e) {
      return BiometricAuthResult(
        authenticated: false,
        code: 'EXCEPTION',
        error: e.toString(),
      );
    }
    return const BiometricAuthResult(
      authenticated: false,
      code: 'FAILED',
      error: 'Xác thực sinh trắc học không thành công.',
    );
  }

  static Future<bool> openGmailApp() async {
    if (!kIsWeb) {
      try {
        final opened = await _channel.invokeMethod<bool>('openGmailApp');
        if (opened == true) return true;
      } catch (_) {}
    }
    final webGmail = Uri.parse('https://mail.google.com');
    try {
      return await launchUrl(webGmail, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }
}
