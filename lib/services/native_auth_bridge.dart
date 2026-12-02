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

class GoogleNativeSignInResult {
  final bool success;
  final String? idToken;
  final String? email;
  final String? displayName;
  final String? photoUrl;
  final String code;
  final String? error;

  const GoogleNativeSignInResult({
    required this.success,
    this.idToken,
    this.email,
    this.displayName,
    this.photoUrl,
    required this.code,
    this.error,
  });
}

class GoogleAccountPickerResult {
  final bool selected;
  final String? email;
  final String code;

  const GoogleAccountPickerResult({
    required this.selected,
    this.email,
    required this.code,
  });
}

class NativeAuthBridge {
  static const MethodChannel _channel = MethodChannel('com.example.safesolo/auth_native');
  static void Function(String email, String token)? _magicLinkHandler;
  static bool _handlerRegistered = false;

  static void registerMagicLinkHandler(
    void Function(String email, String token)? handler,
  ) {
    _magicLinkHandler = handler;
    if (kIsWeb || WatchSyncManager.kIsTesting || _handlerRegistered) return;
    _handlerRegistered = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onMagicLinkReceived' && call.arguments is Map) {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        final email = (args['email'] ?? '').toString().trim();
        final token = (args['token'] ?? '').toString().trim();
        if (email.isNotEmpty && token.isNotEmpty) {
          _magicLinkHandler?.call(email, token);
        }
      }
    });
  }

  static Future<Map<String, String>?> consumePendingAuthMagicLink() async {
    if (kIsWeb || WatchSyncManager.kIsTesting) return null;
    try {
      final raw = await _channel.invokeMethod<dynamic>('consumePendingAuthMagicLink');
      if (raw is Map) {
        final email = (raw['email'] ?? '').toString().trim();
        final token = (raw['token'] ?? '').toString().trim();
        if (email.isNotEmpty && token.isNotEmpty) {
          return {'email': email, 'token': token};
        }
      }
    } catch (_) {}
    return null;
  }

  static Future<GoogleNativeSignInResult> signInWithGoogle({
    required String webClientId,
  }) async {
    if (kIsWeb || WatchSyncManager.kIsTesting) {
      return const GoogleNativeSignInResult(
        success: false,
        code: 'UNSUPPORTED',
        error: 'Chưa hỗ trợ Google Credential Manager trên môi trường này.',
      );
    }
    try {
      final raw = await _channel.invokeMethod<dynamic>('signInWithGoogle', {
        'webClientId': webClientId.trim(),
      });
      if (raw is Map) {
        return GoogleNativeSignInResult(
          success: raw['success'] == true,
          idToken: raw['idToken']?.toString(),
          email: raw['email']?.toString(),
          displayName: raw['displayName']?.toString(),
          photoUrl: raw['photoUrl']?.toString(),
          code: (raw['code'] ?? 'OK').toString(),
          error: raw['error']?.toString(),
        );
      }
    } catch (e) {
      return GoogleNativeSignInResult(
        success: false,
        code: 'EXCEPTION',
        error: e.toString(),
      );
    }
    return const GoogleNativeSignInResult(
      success: false,
      code: 'FAILED',
      error: 'Không thể lấy thông tin tài khoản Google.',
    );
  }

  static Future<GoogleAccountPickerResult> pickGoogleAccount() async {
    if (kIsWeb || WatchSyncManager.kIsTesting) {
      return const GoogleAccountPickerResult(selected: false, code: 'UNSUPPORTED');
    }
    try {
      final raw = await _channel.invokeMethod<dynamic>('pickGoogleAccount');
      if (raw is Map) {
        final selected = raw['selected'] == true;
        final email = raw['email']?.toString().trim();
        return GoogleAccountPickerResult(
          selected: selected && email != null && email.isNotEmpty,
          email: email,
          code: (raw['code'] ?? (selected ? 'OK' : 'CANCELLED')).toString(),
        );
      }
    } catch (_) {}
    return const GoogleAccountPickerResult(selected: false, code: 'ERROR');
  }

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
