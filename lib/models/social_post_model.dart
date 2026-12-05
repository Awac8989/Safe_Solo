import '../core/providers/app_provider.dart';

enum SocialPostCategory { status, photo, video, music, recipe, news }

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
