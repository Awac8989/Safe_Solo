class SecuritySettingsModel {
  const SecuritySettingsModel({
    required this.userId,
    required this.stealthMode,
    required this.autoWipeDays,
    required this.encryptionEnabled,
    this.lastAutoWipeDueAt,
    this.pinHint = '',
    this.allowBiometricRecovery = true,
    this.hasRealPin = false,
    this.hasDuressPin = false,
    this.recoveryEmailMasked = '',
    this.pinUpdatedAt,
  });

  final String userId;
  final bool stealthMode;
  final int autoWipeDays;
  final bool encryptionEnabled;
  final DateTime? lastAutoWipeDueAt;
  final String pinHint;
  final bool allowBiometricRecovery;
  final bool hasRealPin;
  final bool hasDuressPin;
  final String recoveryEmailMasked;
  final DateTime? pinUpdatedAt;

  factory SecuritySettingsModel.fromJson(Map<String, dynamic> json) {
    return SecuritySettingsModel(
      userId: json['userId'] as String? ?? '',
      stealthMode: json['stealthMode'] as bool? ?? false,
      autoWipeDays: json['autoWipeDays'] as int? ?? 0,
      encryptionEnabled: json['encryptionEnabled'] as bool? ?? true,
      lastAutoWipeDueAt: json['lastAutoWipeDueAt'] != null
          ? DateTime.tryParse(json['lastAutoWipeDueAt'] as String)
          : null,
      pinHint: (json['pinHint'] as String? ?? '').trim(),
      allowBiometricRecovery: json['allowBiometricRecovery'] as bool? ?? true,
      hasRealPin: json['hasRealPin'] as bool? ?? false,
      hasDuressPin: json['hasDuressPin'] as bool? ?? false,
      recoveryEmailMasked: (json['recoveryEmailMasked'] as String? ?? '').trim(),
      pinUpdatedAt: json['pinUpdatedAt'] != null
          ? DateTime.tryParse(json['pinUpdatedAt'] as String)
          : null,
    );
  }
}
