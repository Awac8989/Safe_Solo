class SafeMomentReaction {
  final String userId;
  final String userName;
  final String emoji;
  final DateTime createdAt;

  const SafeMomentReaction({
    required this.userId,
    required this.userName,
    required this.emoji,
    required this.createdAt,
  });

  factory SafeMomentReaction.fromJson(Map<String, dynamic> json) {
    return SafeMomentReaction(
      userId: json['userId']?.toString() ?? '',
      userName: json['userName']?.toString() ?? 'Người thân',
      emoji: json['emoji']?.toString() ?? '❤️',
      createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? '') ?? DateTime.now(),
    );
  }
}

class SafeMomentReply {
  final String id;
  final String userId;
  final String userName;
  final String message;
  final DateTime createdAt;

  const SafeMomentReply({
    required this.id,
    required this.userId,
    required this.userName,
    required this.message,
    required this.createdAt,
  });

  factory SafeMomentReply.fromJson(Map<String, dynamic> json) {
    return SafeMomentReply(
      id: json['id']?.toString() ?? '',
      userId: json['userId']?.toString() ?? '',
      userName: json['userName']?.toString() ?? 'Người thân',
      message: json['message']?.toString() ?? '',
      createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? '') ?? DateTime.now(),
    );
  }
}

class SafeMomentSafetySnapshot {
  final int? batteryLevel;
  final int? heartRateBpm;
  final String approxArea;
  final double? lat;
  final double? lng;
  final bool verifiedLiveCamera;
  final DateTime? deadmanExtendedTo;

  const SafeMomentSafetySnapshot({
    this.batteryLevel,
    this.heartRateBpm,
    this.approxArea = '',
    this.lat,
    this.lng,
    this.verifiedLiveCamera = false,
    this.deadmanExtendedTo,
  });

  bool get hasAnyTelemetry =>
      batteryLevel != null ||
      heartRateBpm != null ||
      approxArea.isNotEmpty ||
      verifiedLiveCamera;

  factory SafeMomentSafetySnapshot.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const SafeMomentSafetySnapshot();
    int? parseInt(dynamic v) => v == null ? null : int.tryParse(v.toString());
    double? parseDouble(dynamic v) => v == null ? null : double.tryParse(v.toString());
    return SafeMomentSafetySnapshot(
      batteryLevel: parseInt(json['batteryLevel']),
      heartRateBpm: parseInt(json['heartRateBpm']),
      approxArea: json['approxArea']?.toString() ?? '',
      lat: parseDouble(json['lat']),
      lng: parseDouble(json['lng']),
      verifiedLiveCamera: json['verifiedLiveCamera'] == true,
      deadmanExtendedTo: DateTime.tryParse(json['deadmanExtendedTo']?.toString() ?? ''),
    );
  }
}

class SafeMoment {
  final String id;
  final String userId;
  final String authorName;
  final String? avatarUrl;
  final String mood;
  final String locationTag;
  final String visibility;
  final String momentType; // NORMAL_SAFE | SAFE_ARRIVAL | NEED_CHECK_IN
  final SafeMomentSafetySnapshot safetySnapshot;
  final bool autoCheckedIn;
  final String? voiceNoteUrl;
  final String? photoUrl;
  final String caption;
  final List<SafeMomentReaction> reactions;
  final List<SafeMomentReply> replies;
  final DateTime createdAt;
  final DateTime expiresAt;

  SafeMoment({
    required this.id,
    required this.userId,
    required this.authorName,
    this.avatarUrl,
    required this.mood,
    this.locationTag = '',
    this.visibility = 'ALL_GUARDIANS',
    this.momentType = 'NORMAL_SAFE',
    this.safetySnapshot = const SafeMomentSafetySnapshot(),
    this.autoCheckedIn = true,
    this.voiceNoteUrl,
    this.photoUrl,
    required this.caption,
    this.reactions = const [],
    this.replies = const [],
    required this.createdAt,
    required this.expiresAt,
  });

  bool get isSafeArrival => momentType == 'SAFE_ARRIVAL';
  bool get isNeedCheckIn => momentType == 'NEED_CHECK_IN';

  SafeMoment copyWith({
    List<SafeMomentReaction>? reactions,
    List<SafeMomentReply>? replies,
  }) {
    return SafeMoment(
      id: id,
      userId: userId,
      authorName: authorName,
      avatarUrl: avatarUrl,
      mood: mood,
      locationTag: locationTag,
      visibility: visibility,
      momentType: momentType,
      safetySnapshot: safetySnapshot,
      autoCheckedIn: autoCheckedIn,
      voiceNoteUrl: voiceNoteUrl,
      photoUrl: photoUrl,
      caption: caption,
      reactions: reactions ?? this.reactions,
      replies: replies ?? this.replies,
      createdAt: createdAt,
      expiresAt: expiresAt,
    );
  }

  factory SafeMoment.fromJson(Map<String, dynamic> json) {
    final rawReactions = (json['reactions'] as List? ?? [])
        .whereType<Map>()
        .map((e) => SafeMomentReaction.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final rawReplies = (json['replies'] as List? ?? [])
        .whereType<Map>()
        .map((e) => SafeMomentReply.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final rawSnap = json['safetySnapshot'] is Map
        ? Map<String, dynamic>.from(json['safetySnapshot'] as Map)
        : null;

    return SafeMoment(
      id: (json['_id'] ?? json['id'] ?? '').toString(),
      userId: json['userId']?.toString() ?? '',
      authorName: json['authorName']?.toString() ?? 'Người thân',
      avatarUrl: json['avatarUrl']?.toString(),
      mood: json['mood']?.toString() ?? 'calm',
      locationTag: json['locationTag']?.toString() ?? '',
      visibility: json['visibility']?.toString() ?? 'ALL_GUARDIANS',
      momentType: json['momentType']?.toString() ?? 'NORMAL_SAFE',
      safetySnapshot: SafeMomentSafetySnapshot.fromJson(rawSnap),
      autoCheckedIn: json['autoCheckedIn'] == true,
      voiceNoteUrl: json['voiceNoteUrl']?.toString(),
      photoUrl: json['photoUrl']?.toString(),
      caption: json['caption']?.toString() ?? '',
      reactions: rawReactions,
      replies: rawReplies,
      createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? '') ?? DateTime.now(),
      expiresAt: DateTime.tryParse(json['expiresAt']?.toString() ?? '') ??
          DateTime.now().add(const Duration(days: 7)),
    );
  }
}
