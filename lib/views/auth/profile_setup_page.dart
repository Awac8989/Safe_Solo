import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../core/providers/app_provider.dart';
import '../../core/widgets/app_shell.dart';
import '../../services/api_service.dart';

class ProfileSetupPage extends StatefulWidget {
  const ProfileSetupPage({super.key});

  @override
  State<ProfileSetupPage> createState() => _ProfileSetupPageState();
}

class _ProfileSetupPageState extends State<ProfileSetupPage> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  final _phoneController = TextEditingController();
  final _emailController = TextEditingController();
  final _emergencyNameController = TextEditingController();
  final _emergencyPhoneController = TextEditingController();
  final _allergiesController = TextEditingController();

  String _selectedRelation = 'Người thân';
  String? _selectedBloodType; // Mặc định null — không chọn sẵn nhóm máu
  bool _showMedicalOptional = false; // Mặc định ẩn gọn để người dùng tự mở hoặc điền sau
  int _timerIntervalMinutes = 720;
  String _selectedPersona = 'GENERAL_SOLO';
  bool _isSubmitting = false;

  static const List<Map<String, dynamic>> _personaOptions = [
    {
      'key': 'GENERAL_SOLO',
      'title': 'Sống 1 mình',
      'subtitle': 'SV/NVVP · Nhắc mỗi 12 giờ',
      'minutes': 720,
      'icon': Icons.home_rounded,
    },
    {
      'key': 'ELDERLY_CARE',
      'title': 'Người cao tuổi',
      'subtitle': '6h · Nhắc thuốc & AI Ngã',
      'minutes': 360,
      'icon': Icons.elderly_rounded,
    },
    {
      'key': 'NIGHT_SHIFT',
      'title': 'Đi làm về đêm',
      'subtitle': '8h · Lắc SOS & Safe Ride',
      'minutes': 480,
      'icon': Icons.nightlight_round,
    },
    {
      'key': 'COMMUNITY_HERO',
      'title': 'Hiệp sĩ CĐ',
      'subtitle': '12h · Sẵn sàng cứu hộ',
      'minutes': 720,
      'icon': Icons.volunteer_activism_rounded,
    },
  ];

  final List<String> _bloodTypes = ['A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-'];
  final List<String> _relations = ['Bố / Mẹ', 'Vợ / Chồng', 'Con cái', 'Anh / Chị / Em', 'Bạn thân', 'Người thân'];

  @override
  void initState() {
    super.initState();
    final provider = context.read<AppProvider>();
    final user = provider.user;
    final medical = provider.medical;
    _nameController = TextEditingController(text: user?.name ?? '');
    _emailController.text = user?.email ?? '';
    if (user?.phoneNumber.isNotEmpty ?? false) {
      _phoneController.text = user!.phoneNumber;
    }
    if (user != null && user.emergencyContacts.isNotEmpty) {
      final first = user.emergencyContacts.first;
      _emergencyNameController.text = first.name;
      _emergencyPhoneController.text = first.phone;
      if (_relations.contains(first.relation)) {
        _selectedRelation = first.relation;
      }
    }
    if (user != null && user.timerIntervalMinutes > 0) {
      _timerIntervalMinutes = user.timerIntervalMinutes;
    }
    // Chỉ hiển thị nhóm máu nếu user thực sự đã chọn 1 trong 8 nhóm máu chuẩn (tuyệt đối không tự pick sẵn!)
    final savedBlood = medical.bloodType.trim().toUpperCase();
    if (_bloodTypes.contains(savedBlood)) {
      _selectedBloodType = savedBlood;
    }
    if (medical.allergies.trim().isNotEmpty) {
      _allergiesController.text = medical.allergies.trim();
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _emergencyNameController.dispose();
    _emergencyPhoneController.dispose();
    _allergiesController.dispose();
    super.dispose();
  }

  Future<void> _handleSubmit() async {
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    setState(() => _isSubmitting = true);
    final provider = context.read<AppProvider>();
    final strings = AppStrings(provider.language);

    try {
      await provider.completeProfileSetup(
        fullName: _nameController.text.trim(),
        phoneNumber: _phoneController.text.trim(),
        email: _emailController.text.trim(),
        emergencyName: _emergencyNameController.text.trim(),
        emergencyPhone: _emergencyPhoneController.text.trim(),
        emergencyRelation: _selectedRelation,
        bloodType: _selectedBloodType,
        allergies: _allergiesController.text.trim(),
        timerIntervalMinutes: _timerIntervalMinutes,
      );
      final userId = provider.user?.id;
      if (userId != null && userId.isNotEmpty) {
        try {
          await ApiService.instance.applyPersonaPreset(
            userId: userId,
            personaType: _selectedPersona,
          );
        } catch (_) {}
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            strings.text('Lỗi lưu hồ sơ: $error', 'Failed to save profile: $error'),
          ),
          backgroundColor: AppColors.destructive,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final appProvider = context.watch<AppProvider>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textPrimary = AppTheme.textPrimary(context);
    final textSecondary = AppTheme.textSecondary(context);
    final cardColor = isDark ? AppDarkColors.card : AppColors.card;
    final borderColor = isDark ? AppDarkColors.border : AppColors.border;
    final surfaceAltColor = isDark ? AppDarkColors.cardSoft : AppColors.backgroundAlt;
    final dropdownBg = isDark ? AppDarkColors.surfaceElevated : AppColors.surface;

    return Scaffold(
      body: AppPage(
        safeBottom: true,
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.only(top: 20, bottom: 32),
            children: [
              // Header Badge & Title
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.verified_user_rounded,
                      color: AppColors.primary,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'SafeSolo Protection',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.title.copyWith(
                        color: AppColors.primary,
                        fontSize: 15,
                      ),
                    ),
                  ),
                  TextButton(
                    key: const Key('profile_skip_top_btn'),
                    style: TextButton.styleFrom(
                      minimumSize: Size.zero,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: _isSubmitting
                        ? null
                        : () => context.read<AppProvider>().skipProfileSetupForNow(),
                    child: Text(
                      strings.text('Để sau', 'Skip'),
                      style: TextStyle(
                        color: textSecondary,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                strings.text('Thiết lập Hồ sơ An toàn', 'Set Up Safety Profile'),
                style: AppTextStyles.h1.copyWith(fontSize: 28),
              ),
              const SizedBox(height: 8),
              Text(
                strings.text(
                  'Chào mừng bạn đến với SafeSolo! Vui lòng hoàn tất thông tin bảo vệ để hệ thống có thể kết nối cứu hộ và thông báo cho người thân khi bạn gặp sự cố.',
                  'Welcome to SafeSolo! Please complete your protection profile so our emergency network can assist and notify loved ones in distress.',
                ),
                style: AppTextStyles.bodyLarge.copyWith(
                  color: textSecondary,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 14),

              // Nhóm 13B: Chọn Gói Bảo Vệ 1 Chạm (Persona Preset Onboarding — hàng ngang nhỏ gọn)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: _personaOptions.map((opt) {
                    final keyStr = opt['key'] as String;
                    final selected = _selectedPersona == keyStr;
                    return Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: InkWell(
                        key: Key('persona_card_$keyStr'),
                        borderRadius: BorderRadius.circular(12),
                        onTap: () {
                          setState(() {
                            _selectedPersona = keyStr;
                            _timerIntervalMinutes = opt['minutes'] as int;
                          });
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                          decoration: BoxDecoration(
                            color: selected ? AppColors.primary.withValues(alpha: 0.14) : cardColor,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: selected ? AppColors.primary : borderColor,
                              width: selected ? 1.6 : 1,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                opt['icon'] as IconData,
                                color: selected ? AppColors.primary : AppTheme.textMuted(context),
                                size: 18,
                              ),
                              const SizedBox(width: 6),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    opt['title'] as String,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: selected ? AppColors.primary : textPrimary,
                                    ),
                                  ),
                                  Text(
                                    opt['subtitle'] as String,
                                    style: TextStyle(fontSize: 9.5, color: textSecondary),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: 14),

              // Card 1: Thông tin cá nhân
              _buildSectionHeader(
                icon: Icons.person_rounded,
                title: strings.text('1. Thông tin cá nhân của bạn', '1. Your Personal Info'),
              ),
              const SizedBox(height: 10),
              AppCard(
                child: Column(
                  children: [
                    TextFormField(
                      controller: _nameController,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: strings.text('Họ và tên *', 'Full name *'),
                        prefixIcon: const Icon(Icons.badge_outlined),
                      ),
                      validator: (value) => (value == null || value.trim().isEmpty)
                          ? strings.text('Vui lòng nhập họ và tên', 'Please enter full name')
                          : null,
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _phoneController,
                      textInputAction: TextInputAction.next,
                      keyboardType: TextInputType.phone,
                      decoration: InputDecoration(
                        labelText: strings.text('Số điện thoại của bạn *', 'Your phone number *'),
                        prefixIcon: const Icon(Icons.phone_outlined),
                        hintText: '0901234567',
                      ),
                      validator: (value) {
                        if (value == null || value.trim().length < 8) {
                          return strings.text(
                            'Vui lòng nhập số điện thoại hợp lệ',
                            'Please enter a valid phone number',
                          );
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _emailController,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: strings.text('Địa chỉ Email', 'Email address'),
                        prefixIcon: const Icon(Icons.mail_outline_rounded),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),

              // Card 2: Người liên hệ khẩn cấp (Guardian / Circle)
              _buildSectionHeader(
                icon: Icons.emergency_rounded,
                title: strings.text(
                  '2. Người liên hệ khẩn cấp (Người thân)',
                  '2. Emergency Contact (Guardian)',
                ),
                isDestructive: true,
              ),
              const SizedBox(height: 10),
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      strings.text(
                        'Khi bạn quá hạn điểm danh hoặc bấm SOS, SafeSolo sẽ tự động gửi tọa độ GPS và thông báo đến người này:',
                        'When check-in expires or SOS is pressed, SafeSolo will notify this contact with your live GPS:',
                      ),
                      style: AppTextStyles.caption.copyWith(
                        color: textSecondary,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _emergencyNameController,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: strings.text(
                          'Tên người thân / Người giám hộ *',
                          'Emergency contact name *',
                        ),
                        prefixIcon: const Icon(Icons.family_restroom_outlined),
                        hintText: 'VD: Mẹ, Vợ, Bạn thân...',
                      ),
                      validator: (value) => (value == null || value.trim().isEmpty)
                          ? strings.text(
                              'Vui lòng nhập tên người liên hệ',
                              'Please enter contact name',
                            )
                          : null,
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _emergencyPhoneController,
                      keyboardType: TextInputType.phone,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: strings.text(
                          'Số điện thoại khẩn cấp *',
                          'Emergency phone number *',
                        ),
                        prefixIcon: const Icon(Icons.contact_phone_outlined),
                        hintText: '0987654321',
                      ),
                      validator: (value) {
                        if (value == null || value.trim().length < 8) {
                          return strings.text(
                            'Vui lòng nhập số điện thoại khẩn cấp',
                            'Please enter valid emergency phone number',
                          );
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 14),
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: _selectedRelation,
                      dropdownColor: dropdownBg,
                      iconEnabledColor: textSecondary,
                      style: AppTextStyles.bodyLarge.copyWith(
                        color: textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                      decoration: InputDecoration(
                        labelText: strings.text('Mối quan hệ', 'Relationship'),
                        prefixIcon: const Icon(Icons.people_outline_rounded),
                      ),
                      items: _relations.map((relation) {
                        return DropdownMenuItem<String>(
                          value: relation,
                          child: Text(
                            relation,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.bodyLarge.copyWith(
                              color: textPrimary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        );
                      }).toList(),
                      onChanged: (val) {
                        if (val != null) setState(() => _selectedRelation = val);
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),

              // Card 3: Thông tin y tế cơ bản (Gợi ý ẩn/hiện — mặc định thu gọn & không tự pick nhóm máu)
              _buildSectionHeader(
                icon: Icons.medical_services_outlined,
                title: strings.text('3. Hồ sơ y tế khẩn cấp (Tùy chọn · Điền sau được)', '3. Medical Info (Optional · Can add later)'),
              ),
              const SizedBox(height: 10),
              AppCard(
                padding: EdgeInsets.zero,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    InkWell(
                      key: const Key('profile_toggle_medical_btn'),
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                      onTap: () => setState(() => _showMedicalOptional = !_showMedicalOptional),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Row(
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: AppColors.primary.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(Icons.favorite_outline_rounded, color: AppColors.primary, size: 19),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _selectedBloodType != null
                                        ? strings.text('Nhóm máu: $_selectedBloodType', 'Blood type: $_selectedBloodType')
                                        : strings.text(
                                            'Chưa cần chọn nhóm máu ngay',
                                            'No need to pick blood type now',
                                          ),
                                    style: AppTextStyles.bodyStrong.copyWith(fontSize: 13.5),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    _showMedicalOptional
                                        ? strings.text(
                                            'Điền nếu bạn nhớ hoặc thu gọn để cập nhật sau trong Hồ sơ Y tế.',
                                            'Fill in if you know, or collapse to update later in Medical ID.',
                                          )
                                        : strings.text(
                                            'Nhấn để điền thêm Nhóm máu & Dị ứng, hoặc bỏ qua bổ sung từ từ sau.',
                                            'Tap to add Blood type & Allergies, or skip and complete later.',
                                          ),
                                    style: AppTextStyles.caption.copyWith(color: textSecondary),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              _showMedicalOptional ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                              color: textSecondary,
                            ),
                          ],
                        ),
                      ),
                    ),
                    AnimatedCrossFade(
                      duration: const Duration(milliseconds: 220),
                      crossFadeState: _showMedicalOptional ? CrossFadeState.showSecond : CrossFadeState.showFirst,
                      firstChild: const SizedBox.shrink(),
                      secondChild: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Divider(height: 16, color: borderColor),
                            Text(
                              strings.text(
                                'Nhóm máu của bạn (không bắt buộc — chạm lại để bỏ chọn):',
                                'Your blood type (optional — tap again to unselect):',
                              ),
                              style: AppTextStyles.bodyStrong.copyWith(fontSize: 12.5),
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                ChoiceChip(
                                  key: const Key('profile_blood_unknown_chip'),
                                  label: Text(strings.text('Chưa rõ / Để sau', 'Unknown / Later')),
                                  selected: _selectedBloodType == null,
                                  backgroundColor: isDark ? AppDarkColors.secondary : AppColors.secondary,
                                  selectedColor: AppColors.primary.withValues(alpha: isDark ? 0.28 : 0.15),
                                  labelStyle: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: _selectedBloodType == null
                                        ? (isDark ? const Color(0xFF6EE7B7) : AppColors.primary)
                                        : textPrimary,
                                  ),
                                  onSelected: (_) => setState(() => _selectedBloodType = null),
                                ),
                                ..._bloodTypes.map((type) {
                                  final isSelected = _selectedBloodType == type;
                                  return ChoiceChip(
                                    key: Key('profile_blood_chip_$type'),
                                    label: Text(type),
                                    selected: isSelected,
                                    backgroundColor: isDark ? AppDarkColors.secondary : AppColors.secondary,
                                    selectedColor: const Color(0xFFEF4444).withValues(alpha: isDark ? 0.28 : 0.15),
                                    labelStyle: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: isSelected
                                          ? (isDark ? const Color(0xFFFCA5A5) : const Color(0xFFB91C1C))
                                          : textPrimary,
                                    ),
                                    onSelected: (selected) {
                                      setState(() {
                                        _selectedBloodType = selected ? type : null;
                                      });
                                    },
                                  );
                                }),
                              ],
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _allergiesController,
                              decoration: InputDecoration(
                                labelText: strings.text(
                                  'Dị ứng / Bệnh nền cần lưu ý',
                                  'Allergies / Conditions',
                                ),
                                prefixIcon: const Icon(Icons.health_and_safety_outlined),
                                hintText: strings.text(
                                  'VD: Dị ứng Penicillin, hen suyễn...',
                                  'e.g. Penicillin allergy, asthma...',
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),

              // Card 4: Chu kỳ điểm danh an toàn
              _buildSectionHeader(
                icon: Icons.timer_outlined,
                title: strings.text('4. Chu kỳ điểm danh SafeSolo', '4. SafeSolo Check-in Interval'),
              ),
              const SizedBox(height: 10),
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      strings.text(
                        'Thời gian tối đa giữa các lần chạm điểm danh an toàn:',
                        'Max time between safe check-in taps:',
                      ),
                      style: AppTextStyles.caption.copyWith(color: textSecondary),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [180, 360, 720, 1440].map((interval) {
                        final hours = (interval / 60).round();
                        final isSelected = _timerIntervalMinutes == interval;
                        return Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () => setState(() => _timerIntervalMinutes = interval),
                              child: Container(
                                padding: const EdgeInsets.symmetric(vertical: 10),
                                decoration: BoxDecoration(
                                  color: isSelected ? AppColors.primary : surfaceAltColor,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: isSelected ? AppColors.primary : borderColor,
                                  ),
                                ),
                                child: Center(
                                  child: Text(
                                    '${hours}h',
                                    style: TextStyle(
                                      color: isSelected ? Colors.white : textPrimary,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 32),

              // Submit Button
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    backgroundColor: AppColors.primary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                    ),
                    elevation: 0,
                  ),
                  onPressed: (_isSubmitting || appProvider.isBusy) ? null : _handleSubmit,
                  child: _isSubmitting
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                          ),
                        )
                      : Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(Icons.check_circle_rounded, size: 20, color: Colors.white),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                strings.text(
                                  'Hoàn tất hồ sơ & Vào SafeSolo',
                                  'Complete Profile & Enter SafeSolo',
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyles.title.copyWith(
                                  color: Colors.white,
                                  fontSize: 16,
                                ),
                              ),
                            ),
                          ],
                        ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: TextButton(
                  key: const Key('profile_skip_for_now_btn'),
                  onPressed: _isSubmitting
                      ? null
                      : () => context.read<AppProvider>().skipProfileSetupForNow(),
                  child: Text(
                    strings.text(
                      'Để sau, vào SafeSolo ngay →',
                      'Skip for now, enter SafeSolo →',
                    ),
                    style: TextStyle(
                      color: textSecondary,
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSectionHeader({
    required IconData icon,
    required String title,
    bool isDestructive = false,
  }) {
    final color = isDestructive ? const Color(0xFFEF4444) : AppColors.primary;
    return Row(
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            style: AppTextStyles.bodyStrong.copyWith(
              color: color,
              fontSize: 14,
            ),
          ),
        ),
      ],
    );
  }
}
