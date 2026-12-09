import 'dart:convert';

/// ============================================================================
/// SAFESOLO WATCH PROTOCOL (SSWP v1.0)
/// Chuẩn hóa cấu trúc gói tin đồng bộ hai chiều giữa Samsung Galaxy Watch 5 & Phone
/// ============================================================================

enum WatchSender {
  watch,
  phone,
  toc,
}

enum WatchPacketType {
  telemetry,
  emergency,
  command,
  ack,
  pairing,
}

class WatchAction {
  // Telemetry
  static const String vitalsUpdate = 'VITALS_UPDATE';
  static const String deadmanCheckin = 'DEADMAN_CHECKIN';

  // Emergency & Accidents
  static const String fallDetected = 'FALL_DETECTED';
  static const String softCollapseDetected = 'SOFT_COLLAPSE_DETECTED';
  static const String accidentCrash = 'ACCIDENT_CRASH';
  static const String freeFallImpact = 'FREE_FALL_IMPACT';
  static const String cardiacDistress = 'CARDIAC_DISTRESS';
  static const String restingHrAnomaly = 'RESTING_HR_ANOMALY';
  static const String strokeBefastResult = 'STROKE_BEFAST_RESULT';
  static const String strokeGoldenHourEmergency = 'STROKE_GOLDEN_HOUR_EMERGENCY';
  static const String hypoxiaRisk = 'HYPOXIA_RISK';
  static const String hardwareSos = 'HARDWARE_SOS';
  static const String criticalSpo2 = 'CRITICAL_SPO2';
  static const String alertCancelled = 'ALERT_CANCELLED';
  static const String duressSos = 'DURESS_SOS';

  // Commands from Phone
  static const String findWatchPing = 'FIND_WATCH_PING';
  static const String instantMeasureReq = 'INSTANT_MEASURE_REQ';
  static const String timerSync = 'TIMER_SYNC';
  static const String pinConfigSync = 'PIN_CONFIG_SYNC';
  static const String medicalProfileSync = 'MEDICAL_PROFILE_SYNC';
  static const String medicationSync = 'MEDICATION_SYNC';
  static const String fallSensitivitySync = 'FALL_SENSITIVITY_SYNC';
  static const String stepGoalSync = 'STEP_GOAL_SYNC';

  // Commands & ACKs with Web Admin TOC
  static const String tocDispatchAck = 'TOC_DISPATCH_ACK';
  static const String watchCommandAck = 'WATCH_COMMAND_ACK';
  static const String routeDeviationCheck = 'ROUTE_DEVIATION_CHECK';
  static const String journeyCheckSafe = 'JOURNEY_CHECK_SAFE';
  static const String cprSync = 'CPR_SYNC';

  // Nhóm 34: 7 Nghiệp vụ Đồng hồ Mở rộng 2 Chiều (Dual-Role Watch 5 Engine)
  static const String deadmanSnooze = 'DEADMAN_SNOOZE';
  static const String checkinReminder = 'CHECKIN_REMINDER';
  static const String checkinOverdue = 'CHECKIN_OVERDUE';
  static const String journeyStatusSync = 'JOURNEY_STATUS_SYNC';
  static const String rescueHudSync = 'RESCUE_HUD_SYNC';
  static const String incidentResolvedSync = 'INCIDENT_RESOLVED_SYNC';
  static const String heroDispatchAlert = 'HERO_DISPATCH_ALERT';
  static const String heroMissionSync = 'HERO_MISSION_SYNC';
  static const String heroAcceptIncident = 'HERO_ACCEPT_INCIDENT';
  static const String heroDeclineIncident = 'HERO_DECLINE_INCIDENT';
  static const String heroArrivedScene = 'HERO_ARRIVED_SCENE';
  static const String heroShieldCheckinDue = 'HEROSHIELD_CHECKIN_DUE';
  static const String heroShieldCheckinOverdue = 'HEROSHIELD_CHECKIN_OVERDUE';
  static const String heroShieldCheckin = 'HEROSHIELD_CHECKIN';
  static const String heroPanicSos = 'HERO_PANIC_SOS';
  static const String heroWelfarePing = 'HERO_WELFARE_PING';
  static const String heroWelfareAck = 'HERO_WELFARE_ACK';
  static const String tourniquetAlert = 'TOURNIQUET_ALERT';
  static const String disasterAlert = 'DISASTER_ALERT';
  static const String disasterAlertResolved = 'DISASTER_ALERT_RESOLVED';
  static const String disasterSafeAck = 'DISASTER_SAFE_ACK';
  static const String cprTelemetry = 'CPR_TELEMETRY';
  static const String cprSessionSummary = 'CPR_SESSION_SUMMARY';
  static const String cprCoachDirective = 'CPR_COACH_DIRECTIVE';
  static const String covertSosAck = 'COVERT_SOS_ACK';
  static const String covertSosUpdate = 'COVERT_SOS_UPDATE';

  // Commands & Health Reports from Watch
  static const String findPhonePing = 'FIND_PHONE_PING';
  static const String precisionMeasureStart = 'PRECISION_MEASURE_START';
  static const String precisionMeasureResult = 'PRECISION_MEASURE_RESULT';
  static const String hrvCheckupResult = 'HRV_CHECKUP_RESULT';
  static const String medicationTaken = 'MEDICATION_TAKEN';
  static const String sensorInventorySync = 'SENSOR_INVENTORY_SYNC';
  static const String fallCountdownStarted = 'FALL_COUNTDOWN_STARTED';

  // Pairing & Zero-Touch Auto-Handshake
  static const String pairRequest = 'PAIR_REQUEST';
  static const String pairConfirmed = 'PAIR_CONFIRMED';
  static const String autoHandshakeHello = 'AUTO_HANDSHAKE_HELLO';
  static const String autoHandshakeAck = 'AUTO_HANDSHAKE_ACK';
  static const String watchAuthTokenSync = 'WATCH_AUTH_TOKEN_SYNC';
  static const String watchAuthRefreshReq = 'WATCH_AUTH_REFRESH_REQ';
  static const String ping = 'PING';
  static const String pong = 'PONG';
}

class WatchPacket {
  final String protocol;
  final String messageId;
  final DateTime timestamp;
  final WatchSender sender;
  final WatchPacketType type;
  final String action;
  final Map<String, dynamic> payload;

  const WatchPacket({
    this.protocol = 'SAFESOLO_WATCH_V1',
    required this.messageId,
    required this.timestamp,
    required this.sender,
    required this.type,
    required this.action,
    this.payload = const {},
  });

  factory WatchPacket.create({
    required WatchSender sender,
    required WatchPacketType type,
    required String action,
    Map<String, dynamic> payload = const {},
  }) {
    final now = DateTime.now();
    final id = 'msg_${now.millisecondsSinceEpoch}_${(now.microsecond % 1000).toString().padLeft(3, '0')}';
    return WatchPacket(
      messageId: id,
      timestamp: now,
      sender: sender,
      type: type,
      action: action,
      payload: payload,
    );
  }

  factory WatchPacket.fromJson(Map<String, dynamic> json) {
    return WatchPacket(
      protocol: json['protocol'] as String? ?? 'SAFESOLO_WATCH_V1',
      messageId: json['messageId'] as String? ?? '',
      timestamp: json['timestamp'] != null
          ? DateTime.tryParse(json['timestamp'] as String) ?? DateTime.now()
          : DateTime.now(),
      sender: json['sender'] == 'phone'
          ? WatchSender.phone
          : (json['sender'] == 'toc' ? WatchSender.toc : WatchSender.watch),
      type: WatchPacketType.values.firstWhere(
        (t) => t.name == json['type'],
        orElse: () => WatchPacketType.telemetry,
      ),
      action: json['action'] as String? ?? '',
      payload: json['payload'] is Map ? Map<String, dynamic>.from(json['payload'] as Map) : {},
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'protocol': protocol,
      'messageId': messageId,
      'timestamp': timestamp.toIso8601String(),
      'sender': sender.name,
      'type': type.name,
      'action': action,
      'payload': payload,
    };
  }

  String serialize() => jsonEncode(toJson());

  static WatchPacket? deserialize(String raw) {
    try {
      final map = jsonDecode(raw);
      if (map is Map<String, dynamic>) {
        return WatchPacket.fromJson(map);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  @override
  String toString() => 'WatchPacket($action by ${sender.name} at $timestamp: $payload)';
}
