import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../../core/app_strings.dart';
import '../../../core/app_theme.dart';
import '../../../core/providers/app_provider.dart';
import '../../../core/widgets/top_toast.dart';
import '../../../models/social_post_model.dart';
import '../../../services/audio_note_service.dart';
import '../../../services/social_feed_service.dart';

class SocialComposerSheet extends StatefulWidget {
  const SocialComposerSheet({
    super.key,
    this.initialCategory = SocialPostCategory.status,
    this.initialVisibility = SocialVisibility.friends,
    this.initialActivityCard,
    this.initialCheckinStory,
    this.initialCaption = '',
  });

  final SocialPostCategory initialCategory;
  final SocialVisibility initialVisibility;
  final SocialActivityAttachment? initialActivityCard;
  final SocialCheckinStoryAttachment? initialCheckinStory;
  final String initialCaption;

  static Future<SocialPostModel?> show(
    BuildContext context, {
    SocialPostCategory initialCategory = SocialPostCategory.status,
    SocialVisibility initialVisibility = SocialVisibility.friends,
    SocialActivityAttachment? initialActivityCard,
    SocialCheckinStoryAttachment? initialCheckinStory,
    String initialCaption = '',
  }) {
    return showModalBottomSheet<SocialPostModel>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SocialComposerSheet(
        initialCategory: initialCategory,
        initialVisibility: initialVisibility,
        initialActivityCard: initialActivityCard,
        initialCheckinStory: initialCheckinStory,
        initialCaption: initialCaption,
      ),
    );
  }

  @override
  State<SocialComposerSheet> createState() => _SocialComposerSheetState();
}

class _SocialComposerSheetState extends State<SocialComposerSheet> {
  final ImagePicker _picker = ImagePicker();
  final AudioNoteService _audioRecorder = AudioNoteService();

  late SocialPostCategory _category;
  late SocialVisibility _visibility;
  Mood _mood = Mood.calm;

  // Common controllers
  final TextEditingController _captionCtrl = TextEditingController();
  final TextEditingController _tagsCtrl = TextEditingController();

  // Music tab
  final TextEditingController _musicUrlCtrl = TextEditingController();
  final TextEditingController _musicTitleCtrl = TextEditingController();
  final TextEditingController _musicArtistCtrl = TextEditingController();
  String _musicCoverUrl = '';
  String _musicProvider = 'LINK';

  // Video tab
  final TextEditingController _videoUrlCtrl = TextEditingController();
  final TextEditingController _videoTitleCtrl = TextEditingController();
  String _videoThumbUrl = '';
  String? _localVideoPath;

  // Recipe tab
  final TextEditingController _dishNameCtrl = TextEditingController();
  final TextEditingController _prepMinCtrl = TextEditingController(text: '15');
  final TextEditingController _cookMinCtrl = TextEditingController(text: '25');
  final TextEditingController _servingsCtrl = TextEditingController(text: '2');
  final TextEditingController _nutritionCtrl = TextEditingController();
  final TextEditingController _ingredientInputCtrl = TextEditingController();
  final TextEditingController _stepInputCtrl = TextEditingController();
  String _difficulty = 'EASY';
  final List<String> _ingredients = [];
  final List<String> _steps = [];

  // News tab
  final TextEditingController _newsUrlCtrl = TextEditingController();
  final TextEditingController _newsHeadlineCtrl = TextEditingController();
  final TextEditingController _newsSummaryCtrl = TextEditingController();
  final TextEditingController _newsSourceCtrl = TextEditingController();
  String _newsImageUrl = '';

  // Nhóm 51: Activity, Check-in Story, Safety Domain Event & Optional Poll
  String _activityType = 'RUN';
  final TextEditingController _actDistCtrl = TextEditingController();
  final TextEditingController _actStepsCtrl = TextEditingController();
  final TextEditingController _actMinCtrl = TextEditingController();
  final TextEditingController _actAreaCtrl = TextEditingController();
  SocialActivityAttachment? _prefilledActivity;
  SocialCheckinStoryAttachment? _prefilledCheckin;

  final TextEditingController _eventLocCtrl = TextEditingController();
  final TextEditingController _eventTimeCtrl = TextEditingController();
  String _eventPriority = 'INFO';

  bool _attachPoll = false;
  final TextEditingController _pollQuestionCtrl = TextEditingController();
  final TextEditingController _pollOpt1Ctrl = TextEditingController();
  final TextEditingController _pollOpt2Ctrl = TextEditingController();
  final TextEditingController _pollOpt3Ctrl = TextEditingController();

  // Media attachments (photos / voice note)
  final List<String> _localImagePaths = [];
  RecordedAudioNote? _recordedVoice;
  bool _isRecordingVoice = false;
  int _recordSec = 0;
  Timer? _recordTimer;

  bool _isFetchingPreview = false;
  bool _isSubmitting = false;

  static const List<SocialPostCategory> _composerTabs = [
    SocialPostCategory.status,
    SocialPostCategory.activity,
    SocialPostCategory.checkinStory,
    SocialPostCategory.safetyTip,
    SocialPostCategory.news,
    SocialPostCategory.music,
    SocialPostCategory.video,
    SocialPostCategory.recipe,
  ];

  @override
  void initState() {
    super.initState();
    _category = widget.initialCategory == SocialPostCategory.photo
        ? SocialPostCategory.status
        : widget.initialCategory;
    _visibility = widget.initialVisibility;
    if (widget.initialCaption.isNotEmpty) {
      _captionCtrl.text = widget.initialCaption;
    }
    _prefilledActivity = widget.initialActivityCard;
    if (_prefilledActivity != null) {
      _activityType = _prefilledActivity!.activityType;
      if (_prefilledActivity!.distanceKm > 0) {
        _actDistCtrl.text = _prefilledActivity!.distanceKm.toStringAsFixed(2);
      }
      if (_prefilledActivity!.steps > 0) {
        _actStepsCtrl.text = '${_prefilledActivity!.steps}';
      }
      if (_prefilledActivity!.durationSec > 0) {
        _actMinCtrl.text = '${(_prefilledActivity!.durationSec / 60).ceil()}';
      }
      _actAreaCtrl.text = _prefilledActivity!.areaLabel;
    }
    _prefilledCheckin = widget.initialCheckinStory;
  }

  @override
  void dispose() {
    _recordTimer?.cancel();
    _audioRecorder.dispose();
    _captionCtrl.dispose();
    _tagsCtrl.dispose();
    _musicUrlCtrl.dispose();
    _musicTitleCtrl.dispose();
    _musicArtistCtrl.dispose();
    _videoUrlCtrl.dispose();
    _videoTitleCtrl.dispose();
    _dishNameCtrl.dispose();
    _prepMinCtrl.dispose();
    _cookMinCtrl.dispose();
    _servingsCtrl.dispose();
    _nutritionCtrl.dispose();
    _ingredientInputCtrl.dispose();
    _stepInputCtrl.dispose();
    _newsUrlCtrl.dispose();
    _newsHeadlineCtrl.dispose();
    _newsSummaryCtrl.dispose();
    _newsSourceCtrl.dispose();
    _actDistCtrl.dispose();
    _actStepsCtrl.dispose();
    _actMinCtrl.dispose();
    _actAreaCtrl.dispose();
    _eventLocCtrl.dispose();
    _eventTimeCtrl.dispose();
    _pollQuestionCtrl.dispose();
    _pollOpt1Ctrl.dispose();
    _pollOpt2Ctrl.dispose();
    _pollOpt3Ctrl.dispose();
    super.dispose();
  }

  Future<void> _pickImages() async {
    try {
      final picked = await _picker.pickMultiImage(imageQuality: 82, maxWidth: 1600);
      if (picked.isEmpty || !mounted) return;
      setState(() {
        for (final x in picked) {
          if (_localImagePaths.length < 4 && !_localImagePaths.contains(x.path)) {
            _localImagePaths.add(x.path);
          }
        }
      });
    } catch (_) {}
  }

  Future<void> _pickVideo({bool fromCamera = false}) async {
    try {
      final file = await _picker.pickVideo(
        source: fromCamera ? ImageSource.camera : ImageSource.gallery,
        maxDuration: const Duration(seconds: 60),
      );
      if (file == null || !mounted) return;
      final sizeBytes = await File(file.path).length();
      if (sizeBytes > 30 * 1024 * 1024) {
        if (!mounted) return;
        TopToast.show(
          context,
          message: 'Video vượt quá 30MB. Vui lòng chọn clip ngắn hơn (tối đa 60 giây).',
          icon: Icons.warning_amber_rounded,
        );
        return;
      }
      setState(() => _localVideoPath = file.path);
    } catch (_) {}
  }

  Future<void> _toggleVoiceRecording() async {
    if (_isRecordingVoice) {
      _recordTimer?.cancel();
      final note = await _audioRecorder.stop();
      if (!mounted) return;
      setState(() {
        _isRecordingVoice = false;
        _recordedVoice = note;
      });
      return;
    }

    final started = await _audioRecorder.start();
    if (!started || !mounted) {
      if (mounted) {
        TopToast.show(
          context,
          message: 'Cần cấp quyền Micro để ghi âm lời nhắn.',
          icon: Icons.mic_off_rounded,
        );
      }
      return;
    }
    setState(() {
      _isRecordingVoice = true;
      _recordSec = 0;
      _recordedVoice = null;
    });
    _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _recordSec++);
      if (_recordSec >= 60) {
        unawaited(_toggleVoiceRecording());
      }
    });
  }

  Future<void> _fetchPreviewFor(String rawUrl) async {
    final clean = rawUrl.trim();
    if (clean.isEmpty || _isFetchingPreview) return;
    setState(() => _isFetchingPreview = true);
    final appProvider = context.read<AppProvider>();
    try {
      final preview = await SocialFeedService.instance.fetchLinkPreview(
        clean,
        token: appProvider.authToken,
        userId: appProvider.user?.id,
      );
      if (!mounted) return;
      setState(() {
        _isFetchingPreview = false;
        if (_category == SocialPostCategory.music) {
          if (_musicTitleCtrl.text.trim().isEmpty) _musicTitleCtrl.text = preview.title;
          if (_musicArtistCtrl.text.trim().isEmpty) {
            _musicArtistCtrl.text = preview.authorName.isNotEmpty
                ? preview.authorName
                : preview.siteName;
          }
          _musicCoverUrl = preview.imageUrl;
          _musicProvider = preview.provider;
        } else if (_category == SocialPostCategory.video) {
          if (_videoTitleCtrl.text.trim().isEmpty) _videoTitleCtrl.text = preview.title;
          _videoThumbUrl = preview.imageUrl;
        } else if (_category == SocialPostCategory.news) {
          if (_newsHeadlineCtrl.text.trim().isEmpty) _newsHeadlineCtrl.text = preview.title;
          if (_newsSummaryCtrl.text.trim().isEmpty) _newsSummaryCtrl.text = preview.description;
          if (_newsSourceCtrl.text.trim().isEmpty) _newsSourceCtrl.text = preview.siteName;
          _newsImageUrl = preview.imageUrl;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isFetchingPreview = false);
      TopToast.show(
        context,
        message: 'Không lấy được xem trước: $e',
        icon: Icons.link_off_rounded,
      );
    }
  }

  void _addIngredient() {
    final item = _ingredientInputCtrl.text.trim();
    if (item.isEmpty) return;
    setState(() {
      _ingredients.add(item);
      _ingredientInputCtrl.clear();
    });
  }

  void _addStep() {
    final item = _stepInputCtrl.text.trim();
    if (item.isEmpty) return;
    setState(() {
      _steps.add(item);
      _stepInputCtrl.clear();
    });
  }

  List<String> _parseTags() {
    return _tagsCtrl.text
        .split(RegExp(r'[\s,]+'))
        .map((e) => e.trim().replaceAll('#', ''))
        .where((e) => e.isNotEmpty)
        .toSet()
        .take(8)
        .toList();
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    final appProvider = context.read<AppProvider>();
    final strings = AppStrings(appProvider.language);

    // Auto-add pending text inside ingredient/step input boxes so users don't forget to press '+'
    if (_ingredientInputCtrl.text.trim().isNotEmpty) _addIngredient();
    if (_stepInputCtrl.text.trim().isNotEmpty) _addStep();

    final caption = _captionCtrl.text.trim();
    SocialPostCategory effectiveCategory = _category;
    if (_category == SocialPostCategory.status && _localImagePaths.isNotEmpty) {
      effectiveCategory = SocialPostCategory.photo;
    }

    // Validate per category
    if (_category == SocialPostCategory.status &&
        caption.isEmpty &&
        _localImagePaths.isEmpty &&
        _recordedVoice == null) {
      TopToast.show(context, message: 'Hãy viết vài dòng, thêm ảnh hoặc ghi âm nhé!');
      return;
    }
    if (_category == SocialPostCategory.music &&
        _musicTitleCtrl.text.trim().isEmpty &&
        _musicUrlCtrl.text.trim().isEmpty &&
        _recordedVoice == null) {
      TopToast.show(context, message: 'Hãy dán link bài hát, nhập tên bài hát hoặc ghi âm đoạn nhạc!');
      return;
    }
    if (_category == SocialPostCategory.video &&
        _localVideoPath == null &&
        _videoUrlCtrl.text.trim().isEmpty) {
      TopToast.show(context, message: 'Hãy chọn video ngắn từ máy hoặc dán liên kết YouTube/Video!');
      return;
    }
    if (_category == SocialPostCategory.recipe && _dishNameCtrl.text.trim().isEmpty) {
      TopToast.show(context, message: 'Hãy nhập tên món ăn bạn muốn chia sẻ!');
      return;
    }
    if (_category == SocialPostCategory.news &&
        _newsUrlCtrl.text.trim().isEmpty &&
        _newsHeadlineCtrl.text.trim().isEmpty) {
      TopToast.show(context, message: 'Hãy dán đường dẫn bài báo hoặc nhập tiêu đề tin tức!');
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      final uploadedMedia = <SocialMediaItem>[];
      if (_localImagePaths.isNotEmpty) {
        final imgs = await SocialFeedService.instance.uploadMediaFiles(
          _localImagePaths,
          token: appProvider.authToken,
          userId: appProvider.user?.id,
        );
        uploadedMedia.addAll(imgs);
      }
      if (_localVideoPath != null) {
        final vids = await SocialFeedService.instance.uploadMediaFiles(
          [_localVideoPath!],
          token: appProvider.authToken,
          userId: appProvider.user?.id,
        );
        uploadedMedia.addAll(vids);
      }
      String uploadedAudioUrl = '';
      if (_recordedVoice != null) {
        final auds = await SocialFeedService.instance.uploadMediaFiles(
          [_recordedVoice!.path],
          durationSec: _recordedVoice!.durationSeconds,
          token: appProvider.authToken,
          userId: appProvider.user?.id,
        );
        uploadedMedia.addAll(auds);
        if (auds.isNotEmpty) uploadedAudioUrl = auds.first.url;
      }

      SocialMusicAttachment? music;
      if (_category == SocialPostCategory.music) {
        music = SocialMusicAttachment(
          title: _musicTitleCtrl.text.trim().isNotEmpty
              ? _musicTitleCtrl.text.trim()
              : 'Bài hát chia sẻ',
          artist: _musicArtistCtrl.text.trim(),
          coverUrl: _musicCoverUrl,
          sourceUrl: _musicUrlCtrl.text.trim(),
          audioUrl: uploadedAudioUrl,
          provider: uploadedAudioUrl.isNotEmpty ? 'AUDIO' : _musicProvider,
          durationSec: _recordedVoice?.durationSeconds ?? 0,
        );
      }

      SocialRecipeAttachment? recipe;
      if (_category == SocialPostCategory.recipe) {
        recipe = SocialRecipeAttachment(
          dishName: _dishNameCtrl.text.trim(),
          prepMinutes: int.tryParse(_prepMinCtrl.text.trim()) ?? 0,
          cookMinutes: int.tryParse(_cookMinCtrl.text.trim()) ?? 0,
          servings: int.tryParse(_servingsCtrl.text.trim()) ?? 1,
          difficulty: _difficulty,
          ingredients: List<String>.from(_ingredients),
          steps: List<String>.from(_steps),
          nutritionNote: _nutritionCtrl.text.trim(),
        );
      }

      SocialNewsAttachment? news;
      if (_category == SocialPostCategory.news) {
        news = SocialNewsAttachment(
          url: _newsUrlCtrl.text.trim(),
          headline: _newsHeadlineCtrl.text.trim().isNotEmpty
              ? _newsHeadlineCtrl.text.trim()
              : _newsUrlCtrl.text.trim(),
          summary: _newsSummaryCtrl.text.trim(),
          sourceName: _newsSourceCtrl.text.trim(),
          imageUrl: _newsImageUrl,
        );
      } else if (_category == SocialPostCategory.video &&
          _localVideoPath == null &&
          _videoUrlCtrl.text.trim().isNotEmpty) {
        // Video shared via external link (YouTube / TikTok)
        news = SocialNewsAttachment(
          url: _videoUrlCtrl.text.trim(),
          headline: _videoTitleCtrl.text.trim().isNotEmpty
              ? _videoTitleCtrl.text.trim()
              : 'Video được chia sẻ',
          sourceName: 'Video Link',
          imageUrl: _videoThumbUrl,
        );
      }

      SocialActivityAttachment? activityCard;
      if (_category == SocialPostCategory.activity) {
        final dist = double.tryParse(_actDistCtrl.text.trim().replaceAll(',', '.')) ??
            (_prefilledActivity?.distanceKm ?? 0);
        final st = int.tryParse(_actStepsCtrl.text.trim()) ?? (_prefilledActivity?.steps ?? 0);
        final mins = int.tryParse(_actMinCtrl.text.trim()) ??
            ((_prefilledActivity?.durationSec ?? 0) ~/ 60);
        final durSec = _prefilledActivity != null && _prefilledActivity!.durationSec > 0
            ? _prefilledActivity!.durationSec
            : mins * 60;
        final pace = dist > 0.01 && durSec > 0
            ? double.parse(((durSec / 60.0) / dist).toStringAsFixed(2))
            : (_prefilledActivity?.avgPaceMinPerKm ?? 0);
        activityCard = SocialActivityAttachment(
          activityType: _activityType,
          distanceKm: dist,
          steps: st,
          durationSec: durSec,
          avgPaceMinPerKm: pace,
          calories: _prefilledActivity?.calories ?? (dist * 58).round(),
          avgHeartRate: _prefilledActivity?.avgHeartRate ?? 0,
          areaLabel: _actAreaCtrl.text.trim(),
          safetyShieldUsed: true,
          workoutSessionId: _prefilledActivity?.workoutSessionId ?? '',
        );
      }

      SocialCheckinStoryAttachment? checkinStory;
      if (_category == SocialPostCategory.checkinStory) {
        checkinStory = _prefilledCheckin ??
            SocialCheckinStoryAttachment(
              streakDays: appProvider.streak,
              vitalityScore: 82,
              stepsToday: appProvider.stepsToday,
              stepGoal: 6000,
              waterMl: 1250,
              waterGoalMl: 2000,
              moodLabel: strings.moodLabel(_mood),
              energyLevel: 4,
            );
      }

      SocialDomainEventAttachment? domainEvent;
      if (_category == SocialPostCategory.safetyTip &&
          (_eventLocCtrl.text.trim().isNotEmpty || _eventTimeCtrl.text.trim().isNotEmpty)) {
        domainEvent = SocialDomainEventAttachment(
          eventType: _eventPriority == 'URGENT' ? 'SAFETY_ALERT' : 'COMMUNITY_EVENT',
          locationLabel: _eventLocCtrl.text.trim(),
          scheduledAt: _eventTimeCtrl.text.trim(),
          priority: _eventPriority,
        );
      }

      SocialPollAttachment? poll;
      if (_attachPoll && _pollQuestionCtrl.text.trim().isNotEmpty) {
        final rawOpts = [
          _pollOpt1Ctrl.text.trim(),
          _pollOpt2Ctrl.text.trim(),
          _pollOpt3Ctrl.text.trim(),
        ].where((s) => s.isNotEmpty).toList();
        if (rawOpts.length >= 2) {
          poll = SocialPollAttachment(
            question: _pollQuestionCtrl.text.trim(),
            options: List.generate(
              rawOpts.length,
              (i) => SocialPollOption(id: 'opt_${i + 1}', label: rawOpts[i]),
            ),
          );
        }
      }

      final created = await SocialFeedService.instance.createPost(
        category: effectiveCategory,
        visibility: _visibility,
        title: _category == SocialPostCategory.video
            ? _videoTitleCtrl.text.trim()
            : (_category == SocialPostCategory.recipe
                ? _dishNameCtrl.text.trim()
                : ''),
        content: caption,
        mood: _category == SocialPostCategory.status ? strings.moodLabel(_mood) : '',
        tags: _parseTags(),
        media: uploadedMedia,
        music: music,
        recipe: recipe,
        news: news,
        activityCard: activityCard,
        checkinStory: checkinStory,
        domainEvent: domainEvent,
        poll: poll,
        token: appProvider.authToken,
        userId: appProvider.user?.id,
      );

      if (!mounted) return;
      Navigator.pop(context, created);
    } catch (e) {
      // Offline graceful fallback so Nhóm 51 posts work smoothly even when Azure VM is stopped
      if (_category == SocialPostCategory.activity ||
          _category == SocialPostCategory.checkinStory ||
          _category == SocialPostCategory.safetyTip ||
          _attachPoll) {
        final localPost = SocialPostModel(
          id: 'local_social_${DateTime.now().millisecondsSinceEpoch}',
          authorId: appProvider.user?.id ?? 'me',
          authorName: appProvider.user?.name ?? 'Bạn',
          category: _category,
          visibility: _visibility,
          content: caption.isNotEmpty ? caption : 'Chia sẻ hoạt động từ SafeSolo',
          tags: _parseTags(),
          activityCard: _category == SocialPostCategory.activity
              ? SocialActivityAttachment(
                  activityType: _activityType,
                  distanceKm: double.tryParse(_actDistCtrl.text.trim().replaceAll(',', '.')) ??
                      (_prefilledActivity?.distanceKm ?? 0),
                  steps: int.tryParse(_actStepsCtrl.text.trim()) ?? (_prefilledActivity?.steps ?? 0),
                  durationSec: _prefilledActivity?.durationSec ??
                      ((int.tryParse(_actMinCtrl.text.trim()) ?? 20) * 60),
                  avgPaceMinPerKm: _prefilledActivity?.avgPaceMinPerKm ?? 0,
                  calories: _prefilledActivity?.calories ?? 180,
                  areaLabel: _actAreaCtrl.text.trim(),
                  safetyShieldUsed: true,
                )
              : null,
          checkinStory: _category == SocialPostCategory.checkinStory
              ? (_prefilledCheckin ??
                  SocialCheckinStoryAttachment(
                    streakDays: appProvider.streak,
                    vitalityScore: 82,
                    stepsToday: appProvider.stepsToday,
                    moodLabel: strings.moodLabel(_mood),
                  ))
              : null,
          domainEvent: _category == SocialPostCategory.safetyTip &&
                  (_eventLocCtrl.text.trim().isNotEmpty || _eventTimeCtrl.text.trim().isNotEmpty)
              ? SocialDomainEventAttachment(
                  locationLabel: _eventLocCtrl.text.trim(),
                  scheduledAt: _eventTimeCtrl.text.trim(),
                  priority: _eventPriority,
                )
              : null,
          poll: _attachPoll && _pollQuestionCtrl.text.trim().isNotEmpty
              ? SocialPollAttachment(
                  question: _pollQuestionCtrl.text.trim(),
                  options: [
                    _pollOpt1Ctrl.text.trim(),
                    _pollOpt2Ctrl.text.trim(),
                    _pollOpt3Ctrl.text.trim(),
                  ]
                      .where((s) => s.isNotEmpty)
                      .toList()
                      .asMap()
                      .entries
                      .map((en) => SocialPollOption(id: 'opt_${en.key + 1}', label: en.value))
                      .toList(),
                )
              : null,
          isMine: true,
          createdAt: DateTime.now(),
        );
        if (!mounted) return;
        Navigator.pop(context, localPost);
        return;
      }
      if (_category == SocialPostCategory.status && caption.isNotEmpty) {
        await appProvider.createCirclePost(
          message: caption,
          mood: _mood,
          scope: _visibility == SocialVisibility.community
              ? CircleScope.community
              : CircleScope.family,
        );
        if (!mounted) return;
        Navigator.pop(context, null);
        return;
      }
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      TopToast.show(
        context,
        message: 'Không thể đăng bài: $e',
        icon: Icons.error_outline_rounded,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? AppDarkColors.surface : AppColors.surface;
    final textPrimary = isDark ? AppDarkColors.textPrimary : AppColors.textPrimary;
    final textSecondary = isDark ? AppDarkColors.textSecondary : AppColors.textSecondary;
    final cardSoft = isDark ? AppDarkColors.cardSoft : const Color(0xFFF4F7F5);
    final borderColor = isDark ? AppDarkColors.border : AppColors.border;
    final strings = AppStrings.of(context);

    return Container(
      key: const Key('social_composer_sheet'),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.90,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 12,
        bottom: MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Center(
            child: Container(
              width: 44,
              height: 4,
              decoration: BoxDecoration(
                color: borderColor,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Đăng lên SafeFeed',
                  style: AppTextStyles.h3.copyWith(color: textPrimary, fontSize: 19),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: Icon(Icons.close_rounded, color: textSecondary),
              ),
            ],
          ),

          // Category Tabs (5 rich tabs)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: _composerTabs.map((cat) {
                final selected = _category == cat;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    key: Key('composer_tab_${cat.apiValue}'),
                    selected: selected,
                    onSelected: (_) => setState(() => _category = cat),
                    showCheckmark: false,
                    label: Text(
                      '${cat.emoji} ${cat.labelVi}',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: selected ? Colors.white : textPrimary,
                      ),
                    ),
                    selectedColor: AppColors.primary,
                    backgroundColor: cardSoft,
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 8),

          // Visibility Selector
          Row(
            children: [
              Text(
                'Ai xem được:',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: textSecondary),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: SocialVisibility.values.map((vis) {
                      final active = _visibility == vis;
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          selected: active,
                          onSelected: (_) => setState(() => _visibility = vis),
                          showCheckmark: false,
                          visualDensity: VisualDensity.compact,
                          label: Text(
                            vis.labelVi,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: active ? AppColors.primary : textSecondary,
                            ),
                          ),
                          selectedColor: AppColors.primary.withValues(alpha: 0.16),
                          backgroundColor: cardSoft,
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Scrollable Form Body
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_category == SocialPostCategory.status)
                    _buildStatusSection(strings, isDark, textPrimary, textSecondary, cardSoft),
                  if (_category == SocialPostCategory.activity)
                    _buildActivitySection(textPrimary, textSecondary, cardSoft),
                  if (_category == SocialPostCategory.checkinStory)
                    _buildCheckinStorySection(textPrimary, textSecondary, cardSoft),
                  if (_category == SocialPostCategory.safetyTip)
                    _buildSafetyTipSection(textPrimary, textSecondary, cardSoft),
                  if (_category == SocialPostCategory.music)
                    _buildMusicSection(isDark, textPrimary, textSecondary, cardSoft),
                  if (_category == SocialPostCategory.video)
                    _buildVideoSection(isDark, textPrimary, textSecondary, cardSoft),
                  if (_category == SocialPostCategory.recipe)
                    _buildRecipeSection(isDark, textPrimary, textSecondary, cardSoft, borderColor),
                  if (_category == SocialPostCategory.news)
                    _buildNewsSection(isDark, textPrimary, textSecondary, cardSoft),

                  const SizedBox(height: 10),
                  // Optional Poll Attachment Toggle
                  SwitchListTile.adaptive(
                    key: const Key('composer_poll_toggle'),
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(
                      '📊 Đính kèm Bình chọn nhanh (Poll)',
                      style: TextStyle(color: textPrimary, fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                    value: _attachPoll,
                    onChanged: (v) => setState(() => _attachPoll = v),
                  ),
                  if (_attachPoll) ...[
                    TextField(
                      controller: _pollQuestionCtrl,
                      style: TextStyle(color: textPrimary, fontSize: 13),
                      decoration: const InputDecoration(
                        labelText: 'Câu hỏi bình chọn',
                        hintText: 'Cuối tuần này nhóm mình chạy ở đâu?',
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _pollOpt1Ctrl,
                      style: TextStyle(color: textPrimary, fontSize: 13),
                      decoration: const InputDecoration(labelText: 'Lựa chọn 1'),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _pollOpt2Ctrl,
                      style: TextStyle(color: textPrimary, fontSize: 13),
                      decoration: const InputDecoration(labelText: 'Lựa chọn 2'),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _pollOpt3Ctrl,
                      style: TextStyle(color: textPrimary, fontSize: 13),
                      decoration: const InputDecoration(labelText: 'Lựa chọn 3 (tùy chọn)'),
                    ),
                  ],

                  const SizedBox(height: 12),
                  TextField(
                    controller: _captionCtrl,
                    maxLines: 3,
                    style: TextStyle(color: textPrimary),
                    decoration: InputDecoration(
                      labelText: _category == SocialPostCategory.status
                          ? 'Bạn đang nghĩ gì hôm nay?'
                          : 'Lời nhắn / cảm nhận kèm theo (tùy chọn)',
                      hintText: _category == SocialPostCategory.recipe
                          ? 'Ví dụ: Món này nấu cho người sống một mình siêu nhanh...'
                          : 'Chia sẻ cảm xúc cùng người thân & bạn bè...',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _tagsCtrl,
                    style: TextStyle(color: textPrimary),
                    decoration: const InputDecoration(
                      labelText: 'Hashtag (tùy chọn)',
                      hintText: 'songmotminh, monngon, nhacchill',
                      prefixIcon: Icon(Icons.tag_rounded, size: 18),
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
              ),
            ),
          ),

          // Submit Button
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              key: const Key('composer_submit_btn'),
              onPressed: _isSubmitting ? null : _submit,
              icon: _isSubmitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.send_rounded, size: 18),
              label: Text(
                _isSubmitting ? 'Đang tải lên & đăng bài...' : 'Đăng lên SafeFeed',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActivitySection(Color textPrimary, Color textSecondary, Color cardSoft) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: const Text('🏃 Chạy bộ'),
              selected: _activityType == 'RUN',
              onSelected: (_) => setState(() => _activityType = 'RUN'),
            ),
            ChoiceChip(
              label: const Text('🚶 Đi bộ'),
              selected: _activityType == 'WALK',
              onSelected: (_) => setState(() => _activityType = 'WALK'),
            ),
            ChoiceChip(
              label: const Text('🚴 Đạp xe'),
              selected: _activityType == 'CYCLE',
              onSelected: (_) => setState(() => _activityType = 'CYCLE'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _actDistCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                style: TextStyle(color: textPrimary),
                decoration: const InputDecoration(labelText: 'Quãng đường (km)', hintText: '5.2'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _actStepsCtrl,
                keyboardType: TextInputType.number,
                style: TextStyle(color: textPrimary),
                decoration: const InputDecoration(labelText: 'Số bước', hintText: '6500'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _actMinCtrl,
                keyboardType: TextInputType.number,
                style: TextStyle(color: textPrimary),
                decoration: const InputDecoration(labelText: 'Phút', hintText: '32'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _actAreaCtrl,
          style: TextStyle(color: textPrimary),
          decoration: const InputDecoration(
            labelText: 'Khu vực tập luyện',
            hintText: 'Công viên Gia Định / Bờ kè Thủ Dầu Một',
          ),
        ),
      ],
    );
  }

  Widget _buildCheckinStorySection(Color textPrimary, Color textSecondary, Color cardSoft) {
    final s = _prefilledCheckin;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cardSoft,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '✅ Thẻ Nhật ký Điểm danh & Sức khỏe đính kèm',
            style: TextStyle(color: textPrimary, fontSize: 13, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            s != null
                ? '🔥 Chuỗi ${s.streakDays} ngày · ⚡ ${s.vitalityScore}/100 · 👟 ${s.stepsToday} bước · 💧 ${s.waterMl}ml'
                : 'Tự động đính kèm chuỗi điểm danh và chỉ số sức khỏe hôm nay để gia đình an tâm.',
            style: TextStyle(color: textSecondary, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _buildSafetyTipSection(Color textPrimary, Color textSecondary, Color cardSoft) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: const Text('Sự kiện / Rủ chạy'),
              selected: _eventPriority == 'INFO',
              onSelected: (_) => setState(() => _eventPriority = 'INFO'),
            ),
            ChoiceChip(
              label: const Text('Lưu ý an toàn'),
              selected: _eventPriority == 'ADVISORY',
              onSelected: (_) => setState(() => _eventPriority = 'ADVISORY'),
            ),
            ChoiceChip(
              label: const Text('Cảnh báo khẩn'),
              selected: _eventPriority == 'URGENT',
              onSelected: (_) => setState(() => _eventPriority = 'URGENT'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _eventLocCtrl,
          style: TextStyle(color: textPrimary),
          decoration: const InputDecoration(
            labelText: 'Địa điểm / Khu vực (có nút RSVP tham gia)',
            hintText: 'Công viên Thủ Dầu Một · Tập huấn sơ cứu / Chạy 5km',
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _eventTimeCtrl,
          style: TextStyle(color: textPrimary),
          decoration: const InputDecoration(
            labelText: 'Thời gian diễn ra (tùy chọn)',
            hintText: '06:00 Chủ nhật tuần này',
          ),
        ),
      ],
    );
  }

  Widget _buildStatusSection(
    AppStrings strings,
    bool isDark,
    Color textPrimary,
    Color textSecondary,
    Color cardSoft,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DropdownButtonFormField<Mood>(
          isExpanded: true,
          initialValue: _mood,
          dropdownColor: isDark ? AppDarkColors.surfaceElevated : AppColors.surface,
          style: AppTextStyles.bodyLarge.copyWith(color: textPrimary),
          decoration: const InputDecoration(labelText: 'Cảm xúc hiện tại'),
          items: Mood.values
              .map(
                (m) => DropdownMenuItem<Mood>(
                  value: m,
                  child: Text(
                    strings.moodLabel(m),
                    style: TextStyle(color: textPrimary),
                  ),
                ),
              )
              .toList(),
          onChanged: (v) => setState(() => _mood = v ?? Mood.calm),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: _pickImages,
              icon: const Icon(Icons.photo_library_outlined, size: 18),
              label: Text('Thêm ảnh (${_localImagePaths.length}/4)'),
            ),
            OutlinedButton.icon(
              onPressed: _toggleVoiceRecording,
              icon: Icon(
                _isRecordingVoice ? Icons.stop_circle_rounded : Icons.mic_none_rounded,
                size: 18,
                color: _isRecordingVoice ? AppColors.destructive : null,
              ),
              label: Text(
                _isRecordingVoice
                    ? 'Dừng ghi (${_recordSec}s)'
                    : (_recordedVoice != null
                        ? 'Đã ghi (${_recordedVoice!.durationSeconds}s)'
                        : 'Ghi âm giọng nói'),
              ),
            ),
          ],
        ),
        if (_localImagePaths.isNotEmpty) ...[
          const SizedBox(height: 10),
          SizedBox(
            height: 76,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _localImagePaths.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, idx) => Stack(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.file(
                      File(_localImagePaths[idx]),
                      width: 76,
                      height: 76,
                      fit: BoxFit.cover,
                    ),
                  ),
                  Positioned(
                    right: 2,
                    top: 2,
                    child: InkWell(
                      onTap: () => setState(() => _localImagePaths.removeAt(idx)),
                      child: Container(
                        padding: const EdgeInsets.all(2),
                        decoration: const BoxDecoration(
                          color: Colors.black54,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.close, size: 14, color: Colors.white),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildMusicSection(
    bool isDark,
    Color textPrimary,
    Color textSecondary,
    Color cardSoft,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _musicUrlCtrl,
                style: TextStyle(color: textPrimary),
                decoration: const InputDecoration(
                  labelText: 'Link YouTube / Spotify / SoundCloud / ZingMP3',
                  hintText: 'https://youtu.be/...',
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              onPressed: _isFetchingPreview
                  ? null
                  : () => _fetchPreviewFor(_musicUrlCtrl.text),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              ),
              child: _isFetchingPreview
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Text('Lấy TT'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _musicTitleCtrl,
          style: TextStyle(color: textPrimary),
          decoration: const InputDecoration(
            labelText: 'Tên bài hát *',
            hintText: 'Ví dụ: Có Chàng Trai Viết Lên Cây',
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _musicArtistCtrl,
          style: TextStyle(color: textPrimary),
          decoration: const InputDecoration(
            labelText: 'Ca sĩ / Nhạc sĩ',
            hintText: 'Ví dụ: Phan Mạnh Quỳnh',
          ),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _toggleVoiceRecording,
          icon: Icon(
            _isRecordingVoice ? Icons.stop_circle_rounded : Icons.mic_rounded,
            size: 18,
            color: _isRecordingVoice ? AppColors.destructive : const Color(0xFF7C3AED),
          ),
          label: Text(
            _isRecordingVoice
                ? 'Đang thu âm đoạn nhạc (${_recordSec}s) - Bấm dừng'
                : (_recordedVoice != null
                    ? 'Đã đính kèm đoạn thu âm (${_recordedVoice!.durationSeconds}s)'
                    : 'Hoặc tự hát / thu âm đoạn nhạc ngắn'),
          ),
        ),
      ],
    );
  }

  Widget _buildVideoSection(
    bool isDark,
    Color textPrimary,
    Color textSecondary,
    Color cardSoft,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ElevatedButton.icon(
              onPressed: () => _pickVideo(fromCamera: false),
              icon: const Icon(Icons.video_library_rounded, size: 18),
              label: const Text('Chọn video từ máy (≤60s)'),
            ),
            OutlinedButton.icon(
              onPressed: () => _pickVideo(fromCamera: true),
              icon: const Icon(Icons.videocam_rounded, size: 18),
              label: const Text('Quay video mới'),
            ),
          ],
        ),
        if (_localVideoPath != null) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: cardSoft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                const Icon(Icons.check_circle_rounded, color: AppColors.primary, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Đã chọn video: ${_localVideoPath!.split(RegExp(r'[\\/]')).last}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: textPrimary, fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() => _localVideoPath = null),
                  icon: const Icon(Icons.close, size: 18),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _videoUrlCtrl,
                style: TextStyle(color: textPrimary),
                decoration: const InputDecoration(
                  labelText: 'Hoặc dán link YouTube / Video',
                  hintText: 'https://www.youtube.com/watch?v=...',
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              onPressed: _isFetchingPreview
                  ? null
                  : () => _fetchPreviewFor(_videoUrlCtrl.text),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              ),
              child: const Text('Xem trước'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _videoTitleCtrl,
          style: TextStyle(color: textPrimary),
          decoration: const InputDecoration(
            labelText: 'Tiêu đề video',
            hintText: 'Ví dụ: Góc nấu ăn tối ấm áp tại nhà',
          ),
        ),
      ],
    );
  }

  Widget _buildRecipeSection(
    bool isDark,
    Color textPrimary,
    Color textSecondary,
    Color cardSoft,
    Color borderColor,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          key: const Key('composer_recipe_dish_input'),
          controller: _dishNameCtrl,
          style: TextStyle(color: textPrimary),
          decoration: const InputDecoration(
            labelText: 'Tên món ăn *',
            hintText: 'Ví dụ: Canh bí đỏ nấu tôm cực bổ dưỡng',
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _prepMinCtrl,
                keyboardType: TextInputType.number,
                style: TextStyle(color: textPrimary),
                decoration: const InputDecoration(labelText: 'Chuẩn bị (phút)', isDense: true),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _cookMinCtrl,
                keyboardType: TextInputType.number,
                style: TextStyle(color: textPrimary),
                decoration: const InputDecoration(labelText: 'Nấu (phút)', isDense: true),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _servingsCtrl,
                keyboardType: TextInputType.number,
                style: TextStyle(color: textPrimary),
                decoration: const InputDecoration(labelText: 'Khẩu phần', isDense: true),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 6,
          runSpacing: 6,
          children: [
            Text(
              'Độ khó:',
              style: TextStyle(fontSize: 12.5, color: textSecondary, fontWeight: FontWeight.w600),
            ),
            for (final entry in const [
              ('EASY', 'Dễ làm'),
              ('MEDIUM', 'Trung bình'),
              ('HARD', 'Khó'),
            ])
              ChoiceChip(
                selected: _difficulty == entry.$1,
                onSelected: (_) => setState(() => _difficulty = entry.$1),
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
                label: Text(
                  entry.$2,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: _difficulty == entry.$1 ? Colors.white : textPrimary,
                  ),
                ),
                selectedColor: const Color(0xFFEA580C),
                backgroundColor: cardSoft,
              ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _ingredientInputCtrl,
                style: TextStyle(color: textPrimary),
                onSubmitted: (_) => _addIngredient(),
                decoration: const InputDecoration(
                  labelText: 'Thêm nguyên liệu',
                  hintText: 'Ví dụ: 300g bí đỏ, 150g tôm tươi',
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 6),
            IconButton.filled(
              onPressed: _addIngredient,
              icon: const Icon(Icons.add_rounded),
            ),
          ],
        ),
        if (_ingredients.isNotEmpty) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: _ingredients.asMap().entries.map((e) {
              return Chip(
                label: Text(e.value, style: TextStyle(fontSize: 12, color: textPrimary)),
                backgroundColor: cardSoft,
                onDeleted: () => setState(() => _ingredients.removeAt(e.key)),
              );
            }).toList(),
          ),
        ],
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _stepInputCtrl,
                style: TextStyle(color: textPrimary),
                onSubmitted: (_) => _addStep(),
                decoration: const InputDecoration(
                  labelText: 'Thêm bước nấu ăn',
                  hintText: 'Ví dụ: Phi thơm hành, xào tôm chín tới rồi cho nước...',
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 6),
            IconButton.filled(
              onPressed: _addStep,
              icon: const Icon(Icons.add_rounded),
            ),
          ],
        ),
        if (_steps.isNotEmpty) ...[
          const SizedBox(height: 6),
          for (var i = 0; i < _steps.length; i++)
            Container(
              margin: const EdgeInsets.only(bottom: 4),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: cardSoft,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: borderColor),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Bước ${i + 1}: ${_steps[i]}',
                      style: TextStyle(fontSize: 12.5, color: textPrimary),
                    ),
                  ),
                  InkWell(
                    onTap: () => setState(() => _steps.removeAt(i)),
                    child: Icon(Icons.close_rounded, size: 16, color: textSecondary),
                  ),
                ],
              ),
            ),
        ],
        const SizedBox(height: 8),
        TextField(
          controller: _nutritionCtrl,
          style: TextStyle(color: textPrimary),
          decoration: const InputDecoration(
            labelText: 'Mẹo nhỏ / Lưu ý dinh dưỡng (tùy chọn)',
            hintText: 'Ít dầu mỡ, dễ tiêu hóa cho bữa tối',
            isDense: true,
          ),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _pickImages,
          icon: const Icon(Icons.add_a_photo_outlined, size: 18),
          label: Text('Thêm ảnh món ăn (${_localImagePaths.length}/4)'),
        ),
      ],
    );
  }

  Widget _buildNewsSection(
    bool isDark,
    Color textPrimary,
    Color textSecondary,
    Color cardSoft,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _newsUrlCtrl,
                style: TextStyle(color: textPrimary),
                decoration: const InputDecoration(
                  labelText: 'Đường dẫn bài báo / tin tức *',
                  hintText: 'https://vnexpress.net/...',
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              onPressed: _isFetchingPreview
                  ? null
                  : () => _fetchPreviewFor(_newsUrlCtrl.text),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              ),
              child: _isFetchingPreview
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Text('Xem trước'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _newsHeadlineCtrl,
          style: TextStyle(color: textPrimary),
          decoration: const InputDecoration(
            labelText: 'Tiêu đề bài báo *',
            hintText: 'Tự điền khi bấm Xem trước hoặc tự nhập',
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _newsSummaryCtrl,
          maxLines: 2,
          style: TextStyle(color: textPrimary),
          decoration: const InputDecoration(
            labelText: 'Tóm tắt ngắn',
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _newsSourceCtrl,
          style: TextStyle(color: textPrimary),
          decoration: const InputDecoration(
            labelText: 'Nguồn báo',
            hintText: 'Ví dụ: VnExpress, Tuổi Trẻ, Bộ Y Tế',
            isDense: true,
          ),
        ),
      ],
    );
  }
}
