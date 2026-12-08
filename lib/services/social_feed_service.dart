import 'dart:convert';
import 'package:http/http.dart' as http;

import '../core/constants.dart';
import '../models/social_post_model.dart';
import 'chat_service.dart';

class SocialFeedPageResult {
  const SocialFeedPageResult({
    required this.items,
    required this.hasMore,
    this.nextCursor,
  });

  final List<SocialPostModel> items;
  final bool hasMore;
  final String? nextCursor;
}

class SocialFeedService {
  SocialFeedService._();
  static final SocialFeedService instance = SocialFeedService._();

  final http.Client _client = http.Client();

  String get _serverOrigin {
    final base = AppConstants.backendBaseUrl;
    if (base.endsWith('/api')) {
      return base.substring(0, base.length - 4);
    }
    return base;
  }

  String resolveMediaUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    if (trimmed.startsWith('/')) {
      return '$_serverOrigin$trimmed';
    }
    return '$_serverOrigin/$trimmed';
  }

  Map<String, String> _headers({
    String? token,
    String? userId,
    bool jsonContent = true,
  }) {
    final effectiveToken =
        (token != null && token.isNotEmpty) ? token : ChatService.instance.token;
    final effectiveUserId =
        (userId != null && userId.isNotEmpty) ? userId : ChatService.instance.userId;
    return {
      if (jsonContent) 'Content-Type': 'application/json',
      'x-api-key': 'android-app-key-abc',
      if (effectiveToken != null && effectiveToken.isNotEmpty)
        'Authorization': 'Bearer $effectiveToken',
      if (effectiveUserId != null && effectiveUserId.isNotEmpty)
        'x-user-id': effectiveUserId,
    };
  }

  Future<SocialFeedPageResult> fetchFeed({
    String scope = 'FRIENDS',
    String? category,
    bool bookmarkedOnly = false,
    String? query,
    String? cursor,
    int limit = 20,
    String? token,
    String? userId,
  }) async {
    final params = <String, String>{
      'scope': scope,
      'limit': '$limit',
      if (category != null && category.isNotEmpty && category != 'ALL')
        'category': category,
      if (bookmarkedOnly) 'bookmarked': 'true',
      if (query != null && query.trim().isNotEmpty) 'q': query.trim(),
      if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
    };
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/social/feed')
        .replace(queryParameters: params);
    final res = await _client.get(
      uri,
      headers: _headers(token: token, userId: userId),
    );
    if (res.statusCode >= 200 && res.statusCode < 300) {
      final decoded = jsonDecode(res.body) as Map<String, dynamic>;
      final data = Map<String, dynamic>.from(decoded['data'] as Map? ?? const {});
      final rawItems = (data['items'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((e) => SocialPostModel.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      return SocialFeedPageResult(
        items: rawItems,
        hasMore: data['hasMore'] == true,
        nextCursor: data['nextCursor']?.toString(),
      );
    }
    throw Exception('Không thể tải bảng tin (${res.statusCode})');
  }

  Future<List<SocialMediaItem>> uploadMediaFiles(
    List<String> filePaths, {
    int? durationSec,
    String? token,
    String? userId,
  }) async {
    if (filePaths.isEmpty) return const [];
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/social/upload-media');
    final request = http.MultipartRequest('POST', uri)
      ..headers.addAll(_headers(token: token, userId: userId, jsonContent: false));
    for (final path in filePaths.take(4)) {
      request.files.add(await http.MultipartFile.fromPath('media', path));
    }
    if (durationSec != null && durationSec > 0) {
      request.fields['durationSec'] = '$durationSec';
    }
    final streamed = await request.send();
    final res = await http.Response.fromStream(streamed);
    if (res.statusCode >= 200 && res.statusCode < 300) {
      final decoded = jsonDecode(res.body) as Map<String, dynamic>;
      final data = Map<String, dynamic>.from(decoded['data'] as Map? ?? const {});
      return (data['media'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((m) => SocialMediaItem.fromJson(Map<String, dynamic>.from(m)))
          .toList();
    }
    String errMsg = 'Tải tệp thất bại (${res.statusCode})';
    try {
      final parsed = jsonDecode(res.body);
      if (parsed is Map && parsed['error'] != null) {
        errMsg = parsed['error'].toString();
      }
    } catch (_) {}
    throw Exception(errMsg);
  }

  Future<SocialLinkPreview> fetchLinkPreview(
    String url, {
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/social/link-preview');
    final res = await _client.post(
      uri,
      headers: _headers(token: token, userId: userId),
      body: jsonEncode({'url': url.trim()}),
    );
    if (res.statusCode >= 200 && res.statusCode < 300) {
      final decoded = jsonDecode(res.body) as Map<String, dynamic>;
      final previewMap = Map<String, dynamic>.from(
        (decoded['data'] as Map?)?['preview'] as Map? ?? const {},
      );
      return SocialLinkPreview.fromJson(previewMap);
    }
    String errMsg = 'Không thể đọc xem trước liên kết';
    try {
      final parsed = jsonDecode(res.body);
      if (parsed is Map && parsed['error'] != null) {
        errMsg = parsed['error'].toString();
      }
    } catch (_) {}
    throw Exception(errMsg);
  }

  Future<SocialPostModel> createPost({
    required SocialPostCategory category,
    required SocialVisibility visibility,
    String title = '',
    String content = '',
    String mood = '',
    List<String> tags = const [],
    List<SocialMediaItem> media = const [],
    SocialMusicAttachment? music,
    SocialRecipeAttachment? recipe,
    SocialNewsAttachment? news,
    SocialSafetyBadge? safetyBadge,
    SocialActivityAttachment? activityCard,
    SocialCheckinStoryAttachment? checkinStory,
    SocialDomainEventAttachment? domainEvent,
    SocialPollAttachment? poll,
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/social/posts');
    final body = <String, dynamic>{
      'category': category.apiValue,
      'visibility': visibility.apiValue,
      if (title.trim().isNotEmpty) 'title': title.trim(),
      if (content.trim().isNotEmpty) 'content': content.trim(),
      if (mood.trim().isNotEmpty) 'mood': mood.trim(),
      if (tags.isNotEmpty) 'tags': tags,
      if (media.isNotEmpty) 'media': media.map((m) => m.toJson()).toList(),
      if (music != null && !music.isEmpty) 'music': music.toJson(),
      if (recipe != null && !recipe.isEmpty) 'recipe': recipe.toJson(),
      if (news != null && !news.isEmpty) 'news': news.toJson(),
      if (safetyBadge != null && !safetyBadge.isEmpty)
        'safetyBadge': safetyBadge.toJson(),
      if (activityCard != null && !activityCard.isEmpty)
        'activityCard': activityCard.toJson(),
      if (checkinStory != null && !checkinStory.isEmpty)
        'checkinStory': checkinStory.toJson(),
      if (domainEvent != null && !domainEvent.isEmpty)
        'domainEvent': domainEvent.toJson(),
      if (poll != null && !poll.isEmpty) 'poll': poll.toJson(),
    };
    final res = await _client.post(
      uri,
      headers: _headers(token: token, userId: userId),
      body: jsonEncode(body),
    );
    if (res.statusCode >= 200 && res.statusCode < 300) {
      final decoded = jsonDecode(res.body) as Map<String, dynamic>;
      final postMap = Map<String, dynamic>.from(
        (decoded['data'] as Map?)?['post'] as Map? ?? const {},
      );
      return SocialPostModel.fromJson(postMap);
    }
    String errMsg = 'Đăng bài thất bại (${res.statusCode})';
    try {
      final parsed = jsonDecode(res.body);
      if (parsed is Map && parsed['error'] != null) {
        errMsg = parsed['error'].toString();
      }
    } catch (_) {}
    throw Exception(errMsg);
  }

  Future<SocialPostModel> toggleReaction(
    String postId,
    SocialReactionType type, {
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/social/posts/$postId/react');
    final res = await _client.post(
      uri,
      headers: _headers(token: token, userId: userId),
      body: jsonEncode({'type': type.apiValue}),
    );
    if (res.statusCode >= 200 && res.statusCode < 300) {
      final decoded = jsonDecode(res.body) as Map<String, dynamic>;
      final postMap = Map<String, dynamic>.from(
        (decoded['data'] as Map?)?['post'] as Map? ?? const {},
      );
      return SocialPostModel.fromJson(postMap);
    }
    throw Exception('Không thể gửi biểu cảm (${res.statusCode})');
  }

  Future<SocialPostModel> addComment(
    String postId,
    String content, {
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/social/posts/$postId/comments');
    final res = await _client.post(
      uri,
      headers: _headers(token: token, userId: userId),
      body: jsonEncode({'content': content.trim()}),
    );
    if (res.statusCode >= 200 && res.statusCode < 300) {
      final decoded = jsonDecode(res.body) as Map<String, dynamic>;
      final postMap = Map<String, dynamic>.from(
        (decoded['data'] as Map?)?['post'] as Map? ?? const {},
      );
      return SocialPostModel.fromJson(postMap);
    }
    throw Exception('Không thể gửi bình luận (${res.statusCode})');
  }

  Future<SocialPostModel> toggleBookmark(
    String postId, {
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/social/posts/$postId/bookmark');
    final res = await _client.post(
      uri,
      headers: _headers(token: token, userId: userId),
    );
    if (res.statusCode >= 200 && res.statusCode < 300) {
      final decoded = jsonDecode(res.body) as Map<String, dynamic>;
      final postMap = Map<String, dynamic>.from(
        (decoded['data'] as Map?)?['post'] as Map? ?? const {},
      );
      return SocialPostModel.fromJson(postMap);
    }
    throw Exception('Không thể lưu bài viết (${res.statusCode})');
  }

  Future<void> deletePost(
    String postId, {
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/social/posts/$postId');
    final res = await _client.delete(
      uri,
      headers: _headers(token: token, userId: userId),
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Không thể xóa bài viết (${res.statusCode})');
    }
  }

  Future<void> reportPost(
    String postId,
    String reason, {
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/social/posts/$postId/report');
    final res = await _client.post(
      uri,
      headers: _headers(token: token, userId: userId),
      body: jsonEncode({'reason': reason}),
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Không thể gửi báo cáo (${res.statusCode})');
    }
  }

  Future<SocialPostModel> votePoll(
    String postId,
    String optionId, {
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/social/posts/$postId/poll-vote');
    final res = await _client.post(
      uri,
      headers: _headers(token: token, userId: userId),
      body: jsonEncode({'optionId': optionId}),
    );
    if (res.statusCode >= 200 && res.statusCode < 300) {
      final decoded = jsonDecode(res.body) as Map<String, dynamic>;
      final postMap = Map<String, dynamic>.from(
        (decoded['data'] as Map?)?['post'] as Map? ?? const {},
      );
      return SocialPostModel.fromJson(postMap);
    }
    throw Exception('Không thể bình chọn (${res.statusCode})');
  }

  Future<SocialPostModel> toggleEventRsvp(
    String postId,
    String status, {
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/social/posts/$postId/rsvp');
    final res = await _client.post(
      uri,
      headers: _headers(token: token, userId: userId),
      body: jsonEncode({'status': status}),
    );
    if (res.statusCode >= 200 && res.statusCode < 300) {
      final decoded = jsonDecode(res.body) as Map<String, dynamic>;
      final postMap = Map<String, dynamic>.from(
        (decoded['data'] as Map?)?['post'] as Map? ?? const {},
      );
      return SocialPostModel.fromJson(postMap);
    }
    throw Exception('Không thể cập nhật tham gia (${res.statusCode})');
  }

  Future<SocialPostModel> repostPost(
    String sourcePostId, {
    String comment = '',
    SocialVisibility visibility = SocialVisibility.friends,
    String? token,
    String? userId,
  }) async {
    final uri = Uri.parse('${AppConstants.backendBaseUrl}/social/posts/$sourcePostId/repost');
    final res = await _client.post(
      uri,
      headers: _headers(token: token, userId: userId),
      body: jsonEncode({
        'comment': comment.trim(),
        'visibility': visibility.apiValue,
      }),
    );
    if (res.statusCode >= 200 && res.statusCode < 300) {
      final decoded = jsonDecode(res.body) as Map<String, dynamic>;
      final postMap = Map<String, dynamic>.from(
        (decoded['data'] as Map?)?['post'] as Map? ?? const {},
      );
      return SocialPostModel.fromJson(postMap);
    }
    throw Exception('Không thể đăng lại bài viết (${res.statusCode})');
  }
}
