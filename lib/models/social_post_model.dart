import '../core/providers/app_provider.dart';

enum SocialPostCategory {
  status,
  photo,
  video,
  music,
  recipe,
  news,
  activity,
  checkinStory,
  safetyTip,
}

enum SocialVisibility { friends, family, community }

enum SocialReactionType { heart, hug, yummy, music, useful, clap }

extension SocialPostCategoryX on SocialPostCategory {
  String get apiValue {
    switch (this) {
      case SocialPostCategory.status:
        return 'STATUS';
      case SocialPostCategory.photo:
        return 'PHOTO';
      case SocialPostCategory.video:
        return 'VIDEO';
      case SocialPostCategory.music:
        return 'MUSIC';
      case SocialPostCategory.recipe:
        return 'RECIPE';
      case SocialPostCategory.news:
        return 'NEWS';
      case SocialPostCategory.activity:
        return 'ACTIVITY';
      case SocialPostCategory.checkinStory:
        return 'CHECKIN_STORY';
      case SocialPostCategory.safetyTip:
        return 'SAFETY_TIP';
    }
  }

  String get labelVi {
    switch (this) {
      case SocialPostCategory.status:
        return 'Trạng thái';
      case SocialPostCategory.photo:
        return 'Ảnh';
      case SocialPostCategory.video:
        return 'Video';
      case SocialPostCategory.music:
        return 'Nhạc';
      case SocialPostCategory.recipe:
        return 'Nấu ăn';
      case SocialPostCategory.news:
        return 'Tin tức';
      case SocialPostCategory.activity:
        return 'Hoạt động';
      case SocialPostCategory.checkinStory:
        return 'Điểm danh';
      case SocialPostCategory.safetyTip:
        return 'An toàn';
    }
  }

  String get emoji {
    switch (this) {
      case SocialPostCategory.status:
        return '✨';
      case SocialPostCategory.photo:
        return '📷';
      case SocialPostCategory.video:
        return '🎬';
      case SocialPostCategory.music:
        return '🎵';
      case SocialPostCategory.recipe:
        return '🍳';
      case SocialPostCategory.news:
        return '📰';
      case SocialPostCategory.activity:
        return '🏃';
      case SocialPostCategory.checkinStory:
        return '✅';
      case SocialPostCategory.safetyTip:
        return '🛡️';
    }
  }

  static SocialPostCategory fromApi(String? raw) {
    switch ((raw ?? '').trim().toUpperCase()) {
      case 'PHOTO':
        return SocialPostCategory.photo;
      case 'VIDEO':
        return SocialPostCategory.video;
      case 'MUSIC':
        return SocialPostCategory.music;
      case 'RECIPE':
        return SocialPostCategory.recipe;
      case 'NEWS':
        return SocialPostCategory.news;
      case 'ACTIVITY':
        return SocialPostCategory.activity;
      case 'CHECKIN_STORY':
        return SocialPostCategory.checkinStory;
      case 'SAFETY_TIP':
        return SocialPostCategory.safetyTip;
      case 'STATUS':
      default:
        return SocialPostCategory.status;
    }
  }
}

extension SocialVisibilityX on SocialVisibility {
  String get apiValue {
    switch (this) {
      case SocialVisibility.friends:
        return 'FRIENDS';
      case SocialVisibility.family:
        return 'FAMILY';
      case SocialVisibility.community:
        return 'COMMUNITY';
    }
  }

  String get labelVi {
    switch (this) {
      case SocialVisibility.friends:
        return 'Bạn bè';
      case SocialVisibility.family:
        return 'Gia đình';
      case SocialVisibility.community:
        return 'Cộng đồng';
    }
  }

  static SocialVisibility fromApi(String? raw) {
    switch ((raw ?? '').trim().toUpperCase()) {
      case 'FAMILY':
        return SocialVisibility.family;
      case 'COMMUNITY':
        return SocialVisibility.community;
      case 'FRIENDS':
      default:
        return SocialVisibility.friends;
    }
  }
}

extension SocialReactionTypeX on SocialReactionType {
  String get apiValue {
    switch (this) {
      case SocialReactionType.heart:
        return 'HEART';
      case SocialReactionType.hug:
        return 'HUG';
      case SocialReactionType.yummy:
        return 'YUMMY';
      case SocialReactionType.music:
        return 'MUSIC';
      case SocialReactionType.useful:
        return 'USEFUL';
      case SocialReactionType.clap:
        return 'CLAP';
    }
  }

  String get emoji {
    switch (this) {
      case SocialReactionType.heart:
        return '❤️';
      case SocialReactionType.hug:
        return '🫂';
      case SocialReactionType.yummy:
        return '😋';
      case SocialReactionType.music:
        return '🎵';
      case SocialReactionType.useful:
        return '💡';
      case SocialReactionType.clap:
        return '👏';
    }
  }

  String get labelVi {
    switch (this) {
      case SocialReactionType.heart:
        return 'Thích';
      case SocialReactionType.hug:
        return 'Ôm';
      case SocialReactionType.yummy:
        return 'Ngon';
      case SocialReactionType.music:
        return 'Hay';
      case SocialReactionType.useful:
        return 'Hữu ích';
      case SocialReactionType.clap:
        return 'Tuyệt';
    }
  }

  static SocialReactionType? fromApi(String? raw) {
    switch ((raw ?? '').trim().toUpperCase()) {
      case 'HEART':
        return SocialReactionType.heart;
      case 'HUG':
        return SocialReactionType.hug;
      case 'YUMMY':
        return SocialReactionType.yummy;
      case 'MUSIC':
        return SocialReactionType.music;
      case 'USEFUL':
        return SocialReactionType.useful;
      case 'CLAP':
        return SocialReactionType.clap;
      default:
        return null;
    }
  }
}

class SocialMediaItem {
  const SocialMediaItem({
    required this.type,
    required this.url,
    this.thumbnailUrl,
    this.mimeType = '',
    this.durationSec = 0,
    this.sizeBytes = 0,
  });

  final String type; // IMAGE | VIDEO | AUDIO
  final String url;
  final String? thumbnailUrl;
  final String mimeType;
  final int durationSec;
  final int sizeBytes;

  factory SocialMediaItem.fromJson(Map<String, dynamic> json) {
    return SocialMediaItem(
      type: (json['type'] ?? 'IMAGE').toString().toUpperCase(),
      url: (json['url'] ?? '').toString(),
      thumbnailUrl: json['thumbnailUrl']?.toString(),
      mimeType: (json['mimeType'] ?? '').toString(),
      durationSec: (json['durationSec'] as num?)?.toInt() ?? 0,
      sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
    'type': type,
    'url': url,
    if (thumbnailUrl != null && thumbnailUrl!.isNotEmpty) 'thumbnailUrl': thumbnailUrl,
    if (mimeType.isNotEmpty) 'mimeType': mimeType,
    if (durationSec > 0) 'durationSec': durationSec,
    if (sizeBytes > 0) 'sizeBytes': sizeBytes,
  };
}

class SocialMusicAttachment {
  const SocialMusicAttachment({
    required this.title,
    this.artist = '',
    this.coverUrl = '',
    this.sourceUrl = '',
    this.audioUrl = '',
    this.provider = 'LINK',
    this.durationSec = 0,
  });

  final String title;
  final String artist;
  final String coverUrl;
  final String sourceUrl;
  final String audioUrl;
  final String provider;
  final int durationSec;

  bool get isEmpty => title.isEmpty && sourceUrl.isEmpty && audioUrl.isEmpty;

  factory SocialMusicAttachment.fromJson(Map<String, dynamic> json) {
    return SocialMusicAttachment(
      title: (json['title'] ?? '').toString(),
      artist: (json['artist'] ?? '').toString(),
      coverUrl: (json['coverUrl'] ?? '').toString(),
      sourceUrl: (json['sourceUrl'] ?? '').toString(),
      audioUrl: (json['audioUrl'] ?? '').toString(),
      provider: (json['provider'] ?? 'LINK').toString().toUpperCase(),
      durationSec: (json['durationSec'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
    'title': title,
    'artist': artist,
    'coverUrl': coverUrl,
    'sourceUrl': sourceUrl,
    'audioUrl': audioUrl,
    'provider': provider,
    'durationSec': durationSec,
  };
}

class SocialRecipeAttachment {
  const SocialRecipeAttachment({
    required this.dishName,
    this.prepMinutes = 0,
    this.cookMinutes = 0,
    this.servings = 1,
    this.difficulty = 'EASY',
    this.ingredients = const [],
    this.steps = const [],
    this.nutritionNote = '',
  });

  final String dishName;
  final int prepMinutes;
  final int cookMinutes;
  final int servings;
  final String difficulty; // EASY | MEDIUM | HARD
  final List<String> ingredients;
  final List<String> steps;
  final String nutritionNote;

  bool get isEmpty => dishName.isEmpty && ingredients.isEmpty && steps.isEmpty;

  String get difficultyLabelVi {
    switch (difficulty.toUpperCase()) {
      case 'HARD':
        return 'Khó';
      case 'MEDIUM':
        return 'Trung bình';
      case 'EASY':
      default:
        return 'Dễ làm';
    }
  }

  factory SocialRecipeAttachment.fromJson(Map<String, dynamic> json) {
    return SocialRecipeAttachment(
      dishName: (json['dishName'] ?? '').toString(),
      prepMinutes: (json['prepMinutes'] as num?)?.toInt() ?? 0,
      cookMinutes: (json['cookMinutes'] as num?)?.toInt() ?? 0,
      servings: (json['servings'] as num?)?.toInt() ?? 1,
      difficulty: (json['difficulty'] ?? 'EASY').toString().toUpperCase(),
      ingredients: (json['ingredients'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .where((e) => e.trim().isNotEmpty)
          .toList(),
      steps: (json['steps'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .where((e) => e.trim().isNotEmpty)
          .toList(),
      nutritionNote: (json['nutritionNote'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
    'dishName': dishName,
    'prepMinutes': prepMinutes,
    'cookMinutes': cookMinutes,
    'servings': servings,
    'difficulty': difficulty,
    'ingredients': ingredients,
    'steps': steps,
    'nutritionNote': nutritionNote,
  };
}

class SocialNewsAttachment {
  const SocialNewsAttachment({
    required this.url,
    required this.headline,
    this.summary = '',
    this.sourceName = '',
    this.imageUrl = '',
    this.publishedAt = '',
  });

  final String url;
  final String headline;
  final String summary;
  final String sourceName;
  final String imageUrl;
  final String publishedAt;

  bool get isEmpty => url.isEmpty && headline.isEmpty;

  factory SocialNewsAttachment.fromJson(Map<String, dynamic> json) {
    return SocialNewsAttachment(
      url: (json['url'] ?? '').toString(),
      headline: (json['headline'] ?? '').toString(),
      summary: (json['summary'] ?? '').toString(),
      sourceName: (json['sourceName'] ?? '').toString(),
      imageUrl: (json['imageUrl'] ?? '').toString(),
      publishedAt: (json['publishedAt'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
    'url': url,
    'headline': headline,
    'summary': summary,
    'sourceName': sourceName,
    'imageUrl': imageUrl,
    'publishedAt': publishedAt,
  };
}

class SocialSafetyBadge {
  const SocialSafetyBadge({
    required this.type,
    required this.label,
  });

  final String type;
  final String label;

  bool get isEmpty => label.trim().isEmpty;

  factory SocialSafetyBadge.fromJson(Map<String, dynamic> json) {
    return SocialSafetyBadge(
      type: (json['type'] ?? '').toString(),
      label: (json['label'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => {'type': type, 'label': label};
}

class SocialCommentModel {
  const SocialCommentModel({
    required this.id,
    required this.userId,
    required this.userName,
    this.userAvatar,
    required this.content,
    required this.createdAt,
  });

  final String id;
  final String userId;
  final String userName;
  final String? userAvatar;
  final String content;
  final DateTime createdAt;

  factory SocialCommentModel.fromJson(Map<String, dynamic> json) {
    return SocialCommentModel(
      id: (json['id'] ?? json['_id'] ?? '').toString(),
      userId: (json['userId'] ?? '').toString(),
      userName: (json['userName'] ?? 'Thành viên SafeSolo').toString(),
      userAvatar: json['userAvatar']?.toString(),
      content: (json['content'] ?? '').toString(),
      createdAt: DateTime.tryParse((json['createdAt'] ?? '').toString()) ?? DateTime.now(),
    );
  }
}

class SocialLinkPreview {
  const SocialLinkPreview({
    required this.url,
    required this.title,
    this.description = '',
    this.imageUrl = '',
    this.siteName = '',
    this.authorName = '',
    this.provider = 'LINK',
    this.suggestedCategory = 'NEWS',
  });

  final String url;
  final String title;
  final String description;
  final String imageUrl;
  final String siteName;
  final String authorName;
  final String provider;
  final String suggestedCategory;

  factory SocialLinkPreview.fromJson(Map<String, dynamic> json) {
    return SocialLinkPreview(
      url: (json['url'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      imageUrl: (json['imageUrl'] ?? '').toString(),
      siteName: (json['siteName'] ?? '').toString(),
      authorName: (json['authorName'] ?? '').toString(),
      provider: (json['provider'] ?? 'LINK').toString(),
      suggestedCategory: (json['suggestedCategory'] ?? 'NEWS').toString(),
    );
  }
}

class SocialActivityAttachment {
  const SocialActivityAttachment({
    this.activityType = 'RUN',
    this.distanceKm = 0,
    this.steps = 0,
    this.durationSec = 0,
    this.avgPaceMinPerKm = 0,
    this.calories = 0,
    this.avgHeartRate = 0,
    this.areaLabel = '',
    this.safetyShieldUsed = true,
    this.workoutSessionId = '',
  });

  final String activityType; // RUN | WALK | CYCLE
  final double distanceKm;
  final int steps;
  final int durationSec;
  final double avgPaceMinPerKm;
  final int calories;
  final int avgHeartRate;
  final String areaLabel;
  final bool safetyShieldUsed;
  final String workoutSessionId;

  bool get isEmpty => distanceKm <= 0 && steps <= 0 && durationSec <= 0 && areaLabel.isEmpty;

  String get activityLabelVi {
    switch (activityType.toUpperCase()) {
      case 'WALK':
        return 'Đi bộ nhanh';
      case 'CYCLE':
        return 'Đạp xe';
      case 'RUN':
      default:
        return 'Chạy bộ';
    }
  }

  String get formattedDuration {
    final m = durationSec ~/ 60;
    final s = durationSec % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  String get formattedPace {
    if (avgPaceMinPerKm <= 0) return '--:--';
    final w = avgPaceMinPerKm.floor();
    final sec = ((avgPaceMinPerKm - w) * 60).round().clamp(0, 59);
    return "$w'${sec.toString().padLeft(2, '0')}\"";
  }

  Map<String, dynamic> toJson() => {
        'activityType': activityType,
        'distanceKm': distanceKm,
        'steps': steps,
        'durationSec': durationSec,
        'avgPaceMinPerKm': avgPaceMinPerKm,
        'calories': calories,
        'avgHeartRate': avgHeartRate,
        'areaLabel': areaLabel,
        'safetyShieldUsed': safetyShieldUsed,
        'workoutSessionId': workoutSessionId,
      };

  factory SocialActivityAttachment.fromJson(Map<String, dynamic> json) {
    return SocialActivityAttachment(
      activityType: (json['activityType'] ?? 'RUN').toString().toUpperCase(),
      distanceKm: (json['distanceKm'] as num?)?.toDouble() ?? 0,
      steps: (json['steps'] as num?)?.toInt() ?? 0,
      durationSec: (json['durationSec'] as num?)?.toInt() ?? 0,
      avgPaceMinPerKm: (json['avgPaceMinPerKm'] as num?)?.toDouble() ?? 0,
      calories: (json['calories'] as num?)?.toInt() ?? 0,
      avgHeartRate: (json['avgHeartRate'] as num?)?.toInt() ?? 0,
      areaLabel: (json['areaLabel'] ?? '').toString(),
      safetyShieldUsed: json['safetyShieldUsed'] != false,
      workoutSessionId: (json['workoutSessionId'] ?? '').toString(),
    );
  }
}

class SocialCheckinStoryAttachment {
  const SocialCheckinStoryAttachment({
    this.streakDays = 0,
    this.vitalityScore = 0,
    this.stepsToday = 0,
    this.stepGoal = 6000,
    this.waterMl = 0,
    this.waterGoalMl = 2000,
    this.moodLabel = '',
    this.energyLevel = 4,
  });

  final int streakDays;
  final int vitalityScore;
  final int stepsToday;
  final int stepGoal;
  final int waterMl;
  final int waterGoalMl;
  final String moodLabel;
  final int energyLevel;

  bool get isEmpty => streakDays <= 0 && vitalityScore <= 0 && moodLabel.isEmpty;

  Map<String, dynamic> toJson() => {
        'streakDays': streakDays,
        'vitalityScore': vitalityScore,
        'stepsToday': stepsToday,
        'stepGoal': stepGoal,
        'waterMl': waterMl,
        'waterGoalMl': waterGoalMl,
        'moodLabel': moodLabel,
        'energyLevel': energyLevel,
      };

  factory SocialCheckinStoryAttachment.fromJson(Map<String, dynamic> json) {
    return SocialCheckinStoryAttachment(
      streakDays: (json['streakDays'] as num?)?.toInt() ?? 0,
      vitalityScore: (json['vitalityScore'] as num?)?.toInt() ?? 0,
      stepsToday: (json['stepsToday'] as num?)?.toInt() ?? 0,
      stepGoal: (json['stepGoal'] as num?)?.toInt() ?? 6000,
      waterMl: (json['waterMl'] as num?)?.toInt() ?? 0,
      waterGoalMl: (json['waterGoalMl'] as num?)?.toInt() ?? 2000,
      moodLabel: (json['moodLabel'] ?? '').toString(),
      energyLevel: (json['energyLevel'] as num?)?.toInt() ?? 4,
    );
  }
}

class SocialDomainEventAttachment {
  const SocialDomainEventAttachment({
    this.eventType = 'COMMUNITY_EVENT',
    this.locationLabel = '',
    this.scheduledAt = '',
    this.priority = 'INFO',
    this.linkedHazardId = '',
    this.goingCount = 0,
    this.interestedCount = 0,
    this.myRsvpStatus,
  });

  final String eventType;
  final String locationLabel;
  final String scheduledAt;
  final String priority; // INFO | ADVISORY | URGENT
  final String linkedHazardId;
  final int goingCount;
  final int interestedCount;
  final String? myRsvpStatus; // GOING | INTERESTED | null

  bool get isEmpty => eventType.isEmpty && locationLabel.isEmpty && scheduledAt.isEmpty;

  SocialDomainEventAttachment copyWith({
    int? goingCount,
    int? interestedCount,
    String? myRsvpStatus,
    bool clearMyRsvp = false,
  }) {
    return SocialDomainEventAttachment(
      eventType: eventType,
      locationLabel: locationLabel,
      scheduledAt: scheduledAt,
      priority: priority,
      linkedHazardId: linkedHazardId,
      goingCount: goingCount ?? this.goingCount,
      interestedCount: interestedCount ?? this.interestedCount,
      myRsvpStatus: clearMyRsvp ? null : (myRsvpStatus ?? this.myRsvpStatus),
    );
  }

  Map<String, dynamic> toJson() => {
        'eventType': eventType,
        'locationLabel': locationLabel,
        'scheduledAt': scheduledAt,
        'priority': priority,
        if (linkedHazardId.isNotEmpty) 'linkedHazardId': linkedHazardId,
      };

  factory SocialDomainEventAttachment.fromJson(Map<String, dynamic> json) {
    return SocialDomainEventAttachment(
      eventType: (json['eventType'] ?? '').toString(),
      locationLabel: (json['locationLabel'] ?? '').toString(),
      scheduledAt: (json['scheduledAt'] ?? '').toString(),
      priority: (json['priority'] ?? 'INFO').toString().toUpperCase(),
      linkedHazardId: (json['linkedHazardId'] ?? '').toString(),
      goingCount: (json['goingCount'] as num?)?.toInt() ?? 0,
      interestedCount: (json['interestedCount'] as num?)?.toInt() ?? 0,
      myRsvpStatus: json['myRsvpStatus']?.toString(),
    );
  }
}

class SocialPollOption {
  const SocialPollOption({
    required this.id,
    required this.label,
    this.votes = 0,
    this.percent = 0,
  });

  final String id;
  final String label;
  final int votes;
  final int percent;

  Map<String, dynamic> toJson() => {'id': id, 'label': label};

  factory SocialPollOption.fromJson(Map<String, dynamic> json) {
    return SocialPollOption(
      id: (json['id'] ?? '').toString(),
      label: (json['label'] ?? '').toString(),
      votes: (json['votes'] as num?)?.toInt() ?? 0,
      percent: (json['percent'] as num?)?.toInt() ?? 0,
    );
  }
}

class SocialPollAttachment {
  const SocialPollAttachment({
    required this.question,
    required this.options,
    this.totalVotes = 0,
    this.myOptionId,
  });

  final String question;
  final List<SocialPollOption> options;
  final int totalVotes;
  final String? myOptionId;

  bool get isEmpty => question.trim().isEmpty || options.length < 2;

  Map<String, dynamic> toJson() => {
        'question': question,
        'options': options.map((o) => o.toJson()).toList(),
      };

  factory SocialPollAttachment.fromJson(Map<String, dynamic> json) {
    final opts = (json['options'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((m) => SocialPollOption.fromJson(Map<String, dynamic>.from(m)))
        .toList();
    return SocialPollAttachment(
      question: (json['question'] ?? '').toString(),
      options: opts,
      totalVotes: (json['totalVotes'] as num?)?.toInt() ?? 0,
      myOptionId: json['myOptionId']?.toString(),
    );
  }
}

class SocialRepostAttachment {
  const SocialRepostAttachment({
    required this.postId,
    required this.authorName,
    this.category = '',
    this.snippet = '',
  });

  final String postId;
  final String authorName;
  final String category;
  final String snippet;

  bool get isEmpty => postId.trim().isEmpty;

  factory SocialRepostAttachment.fromJson(Map<String, dynamic> json) {
    return SocialRepostAttachment(
      postId: (json['postId'] ?? '').toString(),
      authorName: (json['authorName'] ?? '').toString(),
      category: (json['category'] ?? '').toString(),
      snippet: (json['snippet'] ?? '').toString(),
    );
  }
}

class SocialPostModel {
  const SocialPostModel({
    required this.id,
    required this.authorId,
    required this.authorName,
    this.authorAvatar,
    this.authorRole = 'USER',
    this.authorStatus = 'SAFE',
    required this.category,
    required this.visibility,
    this.title = '',
    this.content = '',
    this.mood = '',
    this.tags = const [],
    this.media = const [],
    this.music,
    this.recipe,
    this.news,
    this.safetyBadge,
    this.activityCard,
    this.checkinStory,
    this.domainEvent,
    this.poll,
    this.repostOf,
    this.repostCount = 0,
    this.myReaction,
    this.reactionCounts = const {},
    this.reactionsCount = 0,
    this.commentsCount = 0,
    this.comments = const [],
    this.isBookmarked = false,
    this.isMine = false,
    this.isLocalLegacy = false,
    required this.createdAt,
  });

  final String id;
  final String authorId;
  final String authorName;
  final String? authorAvatar;
  final String authorRole;
  final String authorStatus;
  final SocialPostCategory category;
  final SocialVisibility visibility;
  final String title;
  final String content;
  final String mood;
  final List<String> tags;
  final List<SocialMediaItem> media;
  final SocialMusicAttachment? music;
  final SocialRecipeAttachment? recipe;
  final SocialNewsAttachment? news;
  final SocialSafetyBadge? safetyBadge;
  final SocialActivityAttachment? activityCard;
  final SocialCheckinStoryAttachment? checkinStory;
  final SocialDomainEventAttachment? domainEvent;
  final SocialPollAttachment? poll;
  final SocialRepostAttachment? repostOf;
  final int repostCount;
  final SocialReactionType? myReaction;
  final Map<String, int> reactionCounts;
  final int reactionsCount;
  final int commentsCount;
  final List<SocialCommentModel> comments;
  final bool isBookmarked;
  final bool isMine;
  final bool isLocalLegacy;
  final DateTime createdAt;

  SocialPostModel copyWith({
    SocialReactionType? myReaction,
    bool clearMyReaction = false,
    Map<String, int>? reactionCounts,
    int? reactionsCount,
    int? commentsCount,
    List<SocialCommentModel>? comments,
    bool? isBookmarked,
    SocialPollAttachment? poll,
    SocialDomainEventAttachment? domainEvent,
    int? repostCount,
  }) {
    return SocialPostModel(
      id: id,
      authorId: authorId,
      authorName: authorName,
      authorAvatar: authorAvatar,
      authorRole: authorRole,
      authorStatus: authorStatus,
      category: category,
      visibility: visibility,
      title: title,
      content: content,
      mood: mood,
      tags: tags,
      media: media,
      music: music,
      recipe: recipe,
      news: news,
      safetyBadge: safetyBadge,
      activityCard: activityCard,
      checkinStory: checkinStory,
      domainEvent: domainEvent ?? this.domainEvent,
      poll: poll ?? this.poll,
      repostOf: repostOf,
      repostCount: repostCount ?? this.repostCount,
      myReaction: clearMyReaction ? null : (myReaction ?? this.myReaction),
      reactionCounts: reactionCounts ?? this.reactionCounts,
      reactionsCount: reactionsCount ?? this.reactionsCount,
      commentsCount: commentsCount ?? this.commentsCount,
      comments: comments ?? this.comments,
      isBookmarked: isBookmarked ?? this.isBookmarked,
      isMine: isMine,
      isLocalLegacy: isLocalLegacy,
      createdAt: createdAt,
    );
  }

  factory SocialPostModel.fromJson(Map<String, dynamic> json) {
    final rawCounts = json['reactionCounts'] is Map
        ? Map<String, dynamic>.from(json['reactionCounts'] as Map)
        : const <String, dynamic>{};
    final counts = <String, int>{};
    for (final entry in rawCounts.entries) {
      counts[entry.key] = (entry.value as num?)?.toInt() ?? 0;
    }

    final rawMusic = json['music'] is Map
        ? SocialMusicAttachment.fromJson(Map<String, dynamic>.from(json['music'] as Map))
        : null;
    final rawRecipe = json['recipe'] is Map
        ? SocialRecipeAttachment.fromJson(Map<String, dynamic>.from(json['recipe'] as Map))
        : null;
    final rawNews = json['news'] is Map
        ? SocialNewsAttachment.fromJson(Map<String, dynamic>.from(json['news'] as Map))
        : null;
    final rawBadge = json['safetyBadge'] is Map
        ? SocialSafetyBadge.fromJson(Map<String, dynamic>.from(json['safetyBadge'] as Map))
        : null;
    final rawActivity = json['activityCard'] is Map
        ? SocialActivityAttachment.fromJson(Map<String, dynamic>.from(json['activityCard'] as Map))
        : null;
    final rawCheckin = json['checkinStory'] is Map
        ? SocialCheckinStoryAttachment.fromJson(Map<String, dynamic>.from(json['checkinStory'] as Map))
        : null;
    final rawEvent = json['domainEvent'] is Map
        ? SocialDomainEventAttachment.fromJson(Map<String, dynamic>.from(json['domainEvent'] as Map))
        : null;
    final rawPoll = json['poll'] is Map
        ? SocialPollAttachment.fromJson(Map<String, dynamic>.from(json['poll'] as Map))
        : null;
    final rawRepost = json['repostOf'] is Map
        ? SocialRepostAttachment.fromJson(Map<String, dynamic>.from(json['repostOf'] as Map))
        : null;

    return SocialPostModel(
      id: (json['id'] ?? json['_id'] ?? '').toString(),
      authorId: (json['authorId'] ?? '').toString(),
      authorName: (json['authorName'] ?? 'Thành viên SafeSolo').toString(),
      authorAvatar: json['authorAvatar']?.toString(),
      authorRole: (json['authorRole'] ?? 'USER').toString(),
      authorStatus: (json['authorStatus'] ?? 'SAFE').toString(),
      category: SocialPostCategoryX.fromApi(json['category']?.toString()),
      visibility: SocialVisibilityX.fromApi(json['visibility']?.toString()),
      title: (json['title'] ?? '').toString(),
      content: (json['content'] ?? '').toString(),
      mood: (json['mood'] ?? '').toString(),
      tags: (json['tags'] as List<dynamic>? ?? const []).map((e) => e.toString()).toList(),
      media: (json['media'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((m) => SocialMediaItem.fromJson(Map<String, dynamic>.from(m)))
          .toList(),
      music: (rawMusic != null && !rawMusic.isEmpty) ? rawMusic : null,
      recipe: (rawRecipe != null && !rawRecipe.isEmpty) ? rawRecipe : null,
      news: (rawNews != null && !rawNews.isEmpty) ? rawNews : null,
      safetyBadge: (rawBadge != null && !rawBadge.isEmpty) ? rawBadge : null,
      activityCard: (rawActivity != null && !rawActivity.isEmpty) ? rawActivity : null,
      checkinStory: (rawCheckin != null && !rawCheckin.isEmpty) ? rawCheckin : null,
      domainEvent: (rawEvent != null && !rawEvent.isEmpty) ? rawEvent : null,
      poll: (rawPoll != null && !rawPoll.isEmpty) ? rawPoll : null,
      repostOf: (rawRepost != null && !rawRepost.isEmpty) ? rawRepost : null,
      repostCount: (json['repostCount'] as num?)?.toInt() ?? 0,
      myReaction: SocialReactionTypeX.fromApi(json['myReaction']?.toString()),
      reactionCounts: counts,
      reactionsCount: (json['reactionsCount'] as num?)?.toInt() ?? 0,
      commentsCount: (json['commentsCount'] as num?)?.toInt() ?? 0,
      comments: (json['comments'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((c) => SocialCommentModel.fromJson(Map<String, dynamic>.from(c)))
          .toList(),
      isBookmarked: json['isBookmarked'] == true,
      isMine: json['isMine'] == true,
      createdAt: DateTime.tryParse((json['createdAt'] ?? '').toString()) ?? DateTime.now(),
    );
  }

  /// Chuyển đổi bài tự động từ NightShield / MorningCheckin / SafetyCapsule sang SocialPostModel.
  factory SocialPostModel.fromLegacyCirclePost(CirclePost legacy) {
    SocialSafetyBadge? badge;
    final msg = legacy.message;
    if (msg.contains('Khiên Bảo Vệ Đêm') || msg.contains('khóa cửa')) {
      badge = const SocialSafetyBadge(type: 'NIGHT_SHIELD', label: '🛡️ Khiên Đêm');
    } else if (msg.contains('Bình minh') || msg.contains('thức dậy')) {
      badge = const SocialSafetyBadge(type: 'MORNING_CHECKIN', label: '☀️ Điểm danh sáng');
    } else if (msg.contains('Bưu thiếp') || msg.contains('AI Capsule')) {
      badge = const SocialSafetyBadge(type: 'SAFETY_CAPSULE', label: '💌 Bưu thiếp bình an');
    }

    return SocialPostModel(
      id: legacy.id,
      authorId: legacy.mine ? 'me' : 'circle_${legacy.id}',
      authorName: legacy.author,
      category: SocialPostCategory.status,
      visibility: legacy.scope == CircleScope.community
          ? SocialVisibility.community
          : SocialVisibility.family,
      content: legacy.message,
      mood: legacy.moodLabel,
      safetyBadge: badge,
      myReaction: legacy.cheeredByMe ? SocialReactionType.hug : null,
      reactionCounts: legacy.cheers > 0 ? {'HUG': legacy.cheers} : const {},
      reactionsCount: legacy.cheers,
      commentsCount: legacy.replyItems.length,
      comments: legacy.replyItems
          .map(
            (r) => SocialCommentModel(
              id: r.id,
              userId: r.mine ? 'me' : 'peer',
              userName: r.author,
              content: r.message,
              createdAt: r.createdAt,
            ),
          )
          .toList(),
      isMine: legacy.mine,
      isLocalLegacy: true,
      createdAt: legacy.createdAt,
    );
  }
}
