// Flutter translation of cocoa/src/app/pages/TalentSettings.tsx

import 'package:flutter/material.dart';

import '../../core/services/auth_service.dart';
import '../../core/services/talent_profile_service.dart';
import '../shared/background_permissions_sheet.dart';
import '../shared/loading_splash.dart';
import 'talent_agency_screen.dart';
import 'talent_ui_shared.dart';
import '../../core/l10n/app_language.dart';
import '../shared/language_picker.dart';
import '../shared/skeleton.dart';
import '../shared/coach_mark.dart';

class TalentSettingsScreen extends StatefulWidget {
  const TalentSettingsScreen({
    Key? key,
    this.showBottomNav = true,
    this.showBackButton = true,
  }) : super(key: key);

  final bool showBottomNav;
  final bool showBackButton;

  @override
  State<TalentSettingsScreen> createState() => _TalentSettingsScreenState();
}

class _TalentSettingsScreenState extends State<TalentSettingsScreen> {
  String activeTab = 'basic';
  bool showCurrentPassword = false;
  bool showNewPassword = false;
  bool showConfirmPassword = false;
  TalentProfileData? _profile;
  bool _isLoadingProfile = false;
  late final TextEditingController _referralCodeController;
  late final TextEditingController _callNameController;
  late final TextEditingController _emailController;
  late final TextEditingController _phoneCountryCodeController;
  late final TextEditingController _phoneController;
  late final TextEditingController _addressController;
  late final TextEditingController _cityController;
  late final TextEditingController _countryController;
  late final TextEditingController _postcodeController;
  late final TextEditingController _currentPasswordController;
  late final TextEditingController _newPasswordController;
  late final TextEditingController _confirmPasswordController;
  late bool _isReferralCodeLocked;

  final List<String> availableLanguages = [
    'Indonesian',
    'English',
    'Spanish',
    'French',
    'German',
    'Italian',
    'Portuguese',
    'Chinese',
    'Japanese',
    'Korean',
    'Arabic',
  ];
  final List<String> availableSpecialties = [
    'Casual Chat',
    'Gaming',
    'Music',
    'Art',
    'Fitness',
    'Cooking',
    'Travel',
    'Technology',
    'Fashion',
    'Business',
  ];
  final List<String> selectedLanguages = [];
  final List<String> selectedSpecialties = [];

  @override
  void initState() {
    super.initState();
    _referralCodeController = TextEditingController();
    _callNameController = TextEditingController();
    _emailController = TextEditingController();
    _phoneCountryCodeController = TextEditingController();
    _phoneController = TextEditingController();
    _addressController = TextEditingController();
    _cityController = TextEditingController();
    _countryController = TextEditingController();
    _postcodeController = TextEditingController();
    _currentPasswordController = TextEditingController();
    _newPasswordController = TextEditingController();
    _confirmPasswordController = TextEditingController();
    _isReferralCodeLocked = _referralCodeController.text.trim().isNotEmpty;

    final cachedProfile = TalentProfileService.peekCachedMyProfile();
    if (cachedProfile != null) {
      _applyProfile(cachedProfile);
    }

    _loadProfile(forceRefresh: cachedProfile != null);
  }

  @override
  void dispose() {
    _referralCodeController.dispose();
    _callNameController.dispose();
    _emailController.dispose();
    _phoneCountryCodeController.dispose();
    _phoneController.dispose();
    _addressController.dispose();
    _cityController.dispose();
    _countryController.dispose();
    _postcodeController.dispose();
    _currentPasswordController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  void _applyProfile(TalentProfileData profile) {
    _profile = profile;
    _callNameController.text = profile.callName;
    _emailController.text = profile.email;
    _phoneCountryCodeController.text = profile.phoneCountryCode;
    _phoneController.text = profile.phone;
    _addressController.text = profile.address;
    _cityController.text = profile.city;
    _countryController.text = profile.country;
    _postcodeController.text = profile.postcode;
  }

  Future<void> _loadProfile({bool forceRefresh = false}) async {
    if (_isLoadingProfile) {
      return;
    }

    setState(() => _isLoadingProfile = true);
    try {
      final profile = await TalentProfileService.getMyProfile(
        forceRefresh: forceRefresh,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _applyProfile(profile);
      });
    } on AuthServiceException catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Failed to load talent settings: $error',
              'Gagal memuat pengaturan talent: $error',
            ),
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isLoadingProfile = false);
      }
    }
  }

  Future<void> _saveBasicSettings() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(tr('Confirm Changes', 'Konfirmasi Perubahan')),
          content: Text(
            tr(
              'Are you sure you want to change these settings?',
              'Apakah anda yakin ingin mengubah pengaturan ini?',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(tr('Cancel', 'Batal')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(tr('Yes', 'Ya')),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) {
      return;
    }

    try {
      final profile = await AppLoadingOverlay.of(context)
          .run<TalentProfileData>(() async {
            return TalentProfileService.updateBasicSettings(
              callName: _callNameController.text.trim(),
              email: _emailController.text.trim(),
              phoneCountryCode: _phoneCountryCodeController.text.trim(),
              phone: _phoneController.text.trim(),
              address: _addressController.text.trim(),
              city: _cityController.text.trim(),
              country: _countryController.text.trim(),
              postcode: _postcodeController.text.trim(),
            );
          });

      if (!mounted) {
        return;
      }

      setState(() {
        _applyProfile(profile);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Talent settings saved.',
              'Pengaturan talent berhasil disimpan.',
            ),
          ),
        ),
      );
    } on AuthServiceException catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Failed to save talent settings: $error',
              'Gagal menyimpan pengaturan talent: $error',
            ),
          ),
        ),
      );
    }
  }

  Future<void> _handleSaveChanges() async {
    if (activeTab == 'basic') {
      await _saveBasicSettings();
      return;
    }

    if (activeTab == 'security') {
      await _changePassword();
      return;
    }

    if (activeTab == 'talent' &&
        !_isReferralCodeLocked &&
        _referralCodeController.text.trim().isNotEmpty) {
      setState(() {
        _isReferralCodeLocked = true;
      });
    }

    if (!mounted) {
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          activeTab == 'security'
              ? tr(
                  'Password updated successfully.',
                  'Kata sandi berhasil diperbarui.',
                )
              : tr(
                  'Changes saved successfully.',
                  'Perubahan berhasil disimpan.',
                ),
        ),
      ),
    );
  }

  Future<void> _changePassword() async {
    final currentPassword = _currentPasswordController.text;
    final newPassword = _newPasswordController.text;
    final confirmPassword = _confirmPasswordController.text;

    if (currentPassword.isEmpty ||
        newPassword.isEmpty ||
        confirmPassword.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'All password fields are required.',
              'Semua kolom kata sandi harus diisi.',
            ),
          ),
        ),
      );
      return;
    }

    if (newPassword != confirmPassword) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'The new password confirmation does not match.',
              'Konfirmasi kata sandi baru tidak cocok.',
            ),
          ),
        ),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(tr('Confirm Changes', 'Konfirmasi Perubahan')),
          content: Text(
            tr(
              'Are you sure you want to change this password?',
              'Apakah anda yakin ingin mengubah kata sandi ini?',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(tr('Cancel', 'Batal')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(tr('OK', 'Oke')),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) {
      return;
    }

    try {
      await AppLoadingOverlay.of(context).run<void>(() async {
        await TalentProfileService.changePassword(
          currentPassword: currentPassword,
          newPassword: newPassword,
          confirmPassword: confirmPassword,
        );
      });

      _currentPasswordController.clear();
      _newPasswordController.clear();
      _confirmPasswordController.clear();

      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Talent password updated.',
              'Kata sandi talent berhasil diperbarui.',
            ),
          ),
        ),
      );
    } on AuthServiceException catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Failed to change the talent password: $error',
              'Gagal mengubah kata sandi talent: $error',
            ),
          ),
        ),
      );
    }
  }

  String _displayValue(String value) {
    final trimmed = value.trim();
    return trimmed.isNotEmpty ? trimmed : '-';
  }

  void _handleBack() {
    if (!widget.showBackButton) {
      navigateToTalentTab(context, '/talent-home');
      return;
    }

    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
      return;
    }

    navigateToTalentTab(context, '/talent-home');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: talentBg,
      bottomNavigationBar: widget.showBottomNav
          ? const TalentBottomNav(currentRoute: '/talent-settings')
          : null,
      body: PopScope(
        canPop: !widget.showBackButton,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop && widget.showBackButton) {
            _handleBack();
          }
        },
        child: SafeArea(
          bottom: false,
          child: Stack(
            children: [
              Column(
                children: [
                  Container(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        colors: [talentAmberDark, talentAmber],
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                      ),
                    ),
                    child: Row(
                      children: [
                        if (widget.showBackButton)
                          IconButton(
                            onPressed: _handleBack,
                            icon: const Icon(
                              Icons.chevron_left_rounded,
                              color: Colors.white,
                              size: 30,
                            ),
                          )
                        else
                          const SizedBox(width: 12),
                        const SizedBox(width: 4),
                        Text(
                          tr('Talent Settings', 'Pengaturan Talent'),
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 24,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    color: Colors.white,
                    child: Row(
                      children: [
                        _topTab('basic', tr('Basic', 'Dasar')),
                        _topTab('talent', 'Talent'),
                        _topTab('security', tr('Security', 'Keamanan')),
                        _topTab('verification', tr('Verify', 'Verifikasi')),
                      ],
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
                      child: Column(
                        children: [
                          if (activeTab == 'basic') ...[
                            TalentSectionCard(
                              child: ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: const CircleAvatar(
                                  backgroundColor: Color(0xFFE6F6EC),
                                  child: Icon(
                                    Icons.translate_rounded,
                                    color: Color(0xFF2FA655),
                                  ),
                                ),
                                title: Text(
                                  tr('Language', 'Bahasa'),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                subtitle: Text(languageLabel(context)),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () => showLanguagePicker(context),
                              ),
                            ),
                            const SizedBox(height: 16),
                            TalentSectionCard(
                              child: ListTile(
                                key: const ValueKey('talent-replay-guide'),
                                contentPadding: EdgeInsets.zero,
                                leading: const CircleAvatar(
                                  backgroundColor: Color(0xFFFDE7C8),
                                  child: Icon(
                                    Icons.lightbulb_outline_rounded,
                                    color: talentAmberDark,
                                  ),
                                ),
                                title: Text(
                                  tr(
                                    'Replay app guide',
                                    'Ulangi panduan aplikasi',
                                  ),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                subtitle: Text(
                                  tr(
                                    'Show the tips on Home again',
                                    'Tampilkan lagi petunjuk di Beranda',
                                  ),
                                ),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () async {
                                  navigateToTalentTab(context, '/talent-home');
                                  await CoachMarks.replay(
                                    CoachMarks.talentHomeTour,
                                  );
                                },
                              ),
                            ),
                            const SizedBox(height: 16),
                            TalentSectionCard(
                              child: ListTile(
                                key: const ValueKey('talent-agency-entry'),
                                contentPadding: EdgeInsets.zero,
                                leading: const CircleAvatar(
                                  backgroundColor: Color(0xFFFDE7C8),
                                  child: Icon(
                                    Icons.business_rounded,
                                    color: talentAmberDark,
                                  ),
                                ),
                                title: Text(
                                  tr('My agency', 'Agensi saya'),
                                  style: TextStyle(fontWeight: FontWeight.w700),
                                ),
                                subtitle: Text(
                                  tr(
                                    'See your agency and join invitations',
                                    'Lihat agensi dan undangan bergabung',
                                  ),
                                ),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () async {
                                  await Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) =>
                                          const TalentAgencyScreen(),
                                    ),
                                  );
                                  if (mounted) {
                                    _loadProfile(forceRefresh: true);
                                  }
                                },
                              ),
                            ),
                            const SizedBox(height: 16),
                            TalentSectionCard(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    tr('Personal Information', 'Data Pribadi'),
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 16,
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                  if (_isLoadingProfile && _profile == null)
                                    const Padding(
                                      padding: EdgeInsets.only(bottom: 14),
                                      child: SkeletonLines(lines: 2),
                                    ),
                                  TalentField(
                                    label: tr(
                                      'Call Name (Nickname)',
                                      'Nama Panggilan',
                                    ),
                                    icon: Icons.person_outline_rounded,
                                    initialValue: '',
                                    controller: _callNameController,
                                    helper: tr(
                                      'This is your personal nickname',
                                      'Ini nama panggilan pribadimu',
                                    ),
                                  ),
                                  TalentField(
                                    label: tr('Email Address', 'Alamat Email'),
                                    icon: Icons.mail_outline_rounded,
                                    initialValue: '',
                                    controller: _emailController,
                                    helper: tr(
                                      'Changing email requires re-verification',
                                      'Mengganti email butuh verifikasi ulang',
                                    ),
                                    trailing: const Icon(
                                      Icons.check_circle,
                                      color: Color(0xFF2FA655),
                                    ),
                                  ),
                                  TalentField(
                                    label: tr(
                                      'Phone Country Code',
                                      'Kode Negara HP',
                                    ),
                                    icon: Icons.flag_outlined,
                                    initialValue: '',
                                    controller: _phoneCountryCodeController,
                                    helper: tr('Example: +62', 'Contoh: +62'),
                                  ),
                                  TalentField(
                                    label: tr('Phone Number', 'Nomor HP'),
                                    icon: Icons.phone_outlined,
                                    initialValue: '',
                                    controller: _phoneController,
                                    helper: tr(
                                      'Changing phone requires re-verification',
                                      'Mengganti nomor HP butuh verifikasi ulang',
                                    ),
                                    trailing: const Icon(
                                      Icons.check_circle,
                                      color: Color(0xFF2FA655),
                                    ),
                                  ),
                                  TalentField(
                                    label: tr('Address', 'Alamat'),
                                    icon: Icons.home_outlined,
                                    initialValue: '',
                                    controller: _addressController,
                                    maxLines: 3,
                                  ),
                                  TalentField(
                                    label: tr('Country', 'Negara'),
                                    icon: Icons.public_rounded,
                                    initialValue: '',
                                    controller: _countryController,
                                  ),
                                  TalentField(
                                    label: tr('City', 'Kota'),
                                    icon: Icons.location_on_outlined,
                                    initialValue: '',
                                    controller: _cityController,
                                  ),
                                  TalentField(
                                    label: tr(
                                      'Postcode / ZIP Code',
                                      'Kode Pos',
                                    ),
                                    icon: Icons.pin_drop_outlined,
                                    initialValue: '',
                                    controller: _postcodeController,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),
                            TalentSectionCard(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    tr(
                                      'Registration Information',
                                      'Data Pendaftaran',
                                    ),
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 16,
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                  TalentField(
                                    label: tr('First Name', 'Nama Depan'),
                                    icon: Icons.person_outline_rounded,
                                    initialValue: _displayValue(
                                      _profile?.firstName ?? '',
                                    ),
                                    enabled: false,
                                  ),
                                  TalentField(
                                    label: tr('Last Name', 'Nama Belakang'),
                                    icon: Icons.person_outline_rounded,
                                    initialValue: _displayValue(
                                      _profile?.lastName ?? '',
                                    ),
                                    enabled: false,
                                  ),
                                  TalentField(
                                    label: tr('Gender', 'Jenis Kelamin'),
                                    icon: Icons.groups_rounded,
                                    initialValue: _displayValue(
                                      _profile?.gender ?? '',
                                    ),
                                    enabled: false,
                                  ),
                                  TalentField(
                                    label: tr('Date of Birth', 'Tanggal Lahir'),
                                    icon: Icons.calendar_month_outlined,
                                    initialValue: _displayValue(
                                      _profile?.dateOfBirth ?? '',
                                    ),
                                    enabled: false,
                                  ),
                                ],
                              ),
                            ),
                          ],
                          if (activeTab == 'talent') ...[
                            TalentSectionCard(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Icon(
                                        Icons.auto_awesome_rounded,
                                        color: talentPurple,
                                      ),
                                      SizedBox(width: 8),
                                      Text(
                                        tr('Talent Profile', 'Profil Talent'),
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 16,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 14),
                                  TalentField(
                                    label: tr('Stage Name', 'Nama Panggung'),
                                    icon: Icons.star_rounded,
                                    key: ValueKey(_profile?.stageName),
                                    initialValue: _profile?.stageName ?? '',
                                    helper: tr(
                                      'This is how users will see you on the platform',
                                      'Begini pengguna akan melihat kamu di aplikasi',
                                    ),
                                  ),
                                  TalentField(
                                    label: tr(
                                      'Bio / Description',
                                      'Bio / Deskripsi',
                                    ),
                                    icon: Icons.person_outline_rounded,
                                    initialValue: '',
                                    maxLines: 4,
                                  ),
                                  TalentField(
                                    label: tr(
                                      'Referral Agency Code',
                                      'Kode Referal Agensi',
                                    ),
                                    icon: Icons.business_rounded,
                                    initialValue: '',
                                    controller: _referralCodeController,
                                    enabled: !_isReferralCodeLocked,
                                    helper: _isReferralCodeLocked
                                        ? tr(
                                            'This referral code has already been assigned and cannot be changed.',
                                            'Kode referal ini sudah terpasang dan tidak bisa diubah.',
                                          )
                                        : tr(
                                            'If this field is empty, you can enter a talent referral code once.',
                                            'Kalau kolom ini kosong, kamu bisa memasukkan kode referal talent satu kali.',
                                          ),
                                    trailing: _isReferralCodeLocked
                                        ? const Icon(
                                            Icons.lock_rounded,
                                            color: Color(0xFFA59D96),
                                          )
                                        : const Icon(
                                            Icons.edit_rounded,
                                            color: talentPurple,
                                          ),
                                  ),
                                  TalentField(
                                    label: tr(
                                      'Years of Experience',
                                      'Lama Pengalaman',
                                    ),
                                    icon: Icons.work_outline_rounded,
                                    initialValue: '',
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    tr('Languages', 'Bahasa'),
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: availableLanguages.map((
                                      language,
                                    ) {
                                      final active = selectedLanguages.contains(
                                        language,
                                      );
                                      return FilterChip(
                                        label: Text(language),
                                        selected: active,
                                        onSelected: (_) {
                                          setState(() {
                                            if (active) {
                                              selectedLanguages.remove(
                                                language,
                                              );
                                            } else {
                                              selectedLanguages.add(language);
                                            }
                                          });
                                        },
                                        selectedColor: const Color(0xFFEDE5FF),
                                        checkmarkColor: talentPurple,
                                      );
                                    }).toList(),
                                  ),
                                  const SizedBox(height: 18),
                                  Text(
                                    tr('Specialties', 'Keahlian'),
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: availableSpecialties.map((
                                      specialty,
                                    ) {
                                      final active = selectedSpecialties
                                          .contains(specialty);
                                      return FilterChip(
                                        label: Text(specialty),
                                        selected: active,
                                        onSelected: (_) {
                                          setState(() {
                                            if (active) {
                                              selectedSpecialties.remove(
                                                specialty,
                                              );
                                            } else {
                                              selectedSpecialties.add(
                                                specialty,
                                              );
                                            }
                                          });
                                        },
                                        selectedColor: const Color(0xFFFFE9F3),
                                        checkmarkColor: talentPink,
                                      );
                                    }).toList(),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          if (activeTab == 'security') ...[
                            TalentSectionCard(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    tr(
                                      'Password & Security',
                                      'Kata Sandi & Keamanan',
                                    ),
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 16,
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                  _passwordField(
                                    tr(
                                      'Current Password',
                                      'Kata Sandi Saat Ini',
                                    ),
                                    showCurrentPassword,
                                    () => setState(
                                      () => showCurrentPassword =
                                          !showCurrentPassword,
                                    ),
                                    controller: _currentPasswordController,
                                  ),
                                  _passwordField(
                                    tr('New Password', 'Kata Sandi Baru'),
                                    showNewPassword,
                                    () => setState(
                                      () => showNewPassword = !showNewPassword,
                                    ),
                                    controller: _newPasswordController,
                                  ),
                                  _passwordField(
                                    tr(
                                      'Confirm New Password',
                                      'Konfirmasi Kata Sandi Baru',
                                    ),
                                    showConfirmPassword,
                                    () => setState(
                                      () => showConfirmPassword =
                                          !showConfirmPassword,
                                    ),
                                    controller: _confirmPasswordController,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFF5E3),
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                  color: const Color(0xFFF3D8A7),
                                ),
                              ),
                              child: Text(
                                tr(
                                  'Password Requirements\n\n• At least 8 characters\n• Include uppercase and lowercase letters\n• Include at least one number\n• Include at least one special character',
                                  'Syarat Kata Sandi\n\n• Minimal 8 karakter\n• Ada huruf besar dan huruf kecil\n• Ada minimal satu angka\n• Ada minimal satu karakter khusus',
                                ),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF805F20),
                                ),
                              ),
                            ),
                          ],
                          if (activeTab == 'verification') ...[
                            TalentSectionCard(
                              child: Column(
                                children: [
                                  Row(
                                    children: [
                                      CircleAvatar(
                                        backgroundColor: talentAmberDark,
                                        child: Icon(
                                          Icons.verified_user_rounded,
                                          color: Colors.white,
                                        ),
                                      ),
                                      SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              tr(
                                                'Account Verification',
                                                'Verifikasi Akun',
                                              ),
                                              style: TextStyle(
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 18),
                                  _verifyTile(
                                    tr(
                                      'Email Verification',
                                      'Verifikasi Email',
                                    ),
                                    _profile?.email ?? '',
                                    Icons.mail_outline_rounded,
                                    const Color(0xFF2FA655),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 14),
                            OutlinedButton.icon(
                              onPressed: () => showBackgroundPermissionsSheet(
                                context,
                                receivesCalls: true,
                              ),
                              icon: const Icon(Icons.shield_outlined),
                              label: Text(
                                tr(
                                  'Call & notification permissions on this phone',
                                  'Izin panggilan & notifikasi di HP',
                                ),
                              ),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size.fromHeight(48),
                              ),
                            ),
                          ],
                          const SizedBox(height: 18),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton(
                              onPressed: _handleSaveChanges,
                              style: FilledButton.styleFrom(
                                backgroundColor: talentAmberDark,
                                foregroundColor: Colors.white,
                                minimumSize: const Size.fromHeight(52),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(18),
                                ),
                              ),
                              child: Text(
                                activeTab == 'security'
                                    ? tr(
                                        'Update Password',
                                        'Perbarui Kata Sandi',
                                      )
                                    : tr('Save Changes', 'Simpan Perubahan'),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _topTab(String value, String label) {
    final active = activeTab == value;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => activeTab = value),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: active ? talentAmberDark : Colors.transparent,
                width: 2,
              ),
            ),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: active ? talentAmberDark : const Color(0xFF8E8780),
              fontWeight: FontWeight.w600,
              fontSize: 13,
            ),
          ),
        ),
      ),
    );
  }

  Widget _passwordField(
    String label,
    bool visible,
    VoidCallback onToggle, {
    required TextEditingController controller,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 13, color: Color(0xFF7F7770)),
          ),
          const SizedBox(height: 6),
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE6DED6)),
            ),
            child: Row(
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(14, 14, 10, 14),
                  child: Icon(
                    Icons.lock_outline_rounded,
                    color: Color(0xFFA59D96),
                  ),
                ),
                Expanded(
                  child: TextField(
                    controller: controller,
                    obscureText: !visible,
                    decoration: InputDecoration(
                      border: InputBorder.none,
                      hintText: tr('Enter $label', 'Isi $label'),
                    ),
                  ),
                ),
                IconButton(
                  onPressed: onToggle,
                  icon: Icon(
                    visible
                        ? Icons.visibility_off_rounded
                        : Icons.visibility_rounded,
                    color: const Color(0xFFA59D96),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _verifyTile(
    String title,
    String subtitle,
    IconData icon,
    Color color,
  ) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF8F5F1),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: color.withValues(alpha: 0.12),
            child: Icon(icon, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF817A74),
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.check_circle, color: Color(0xFF2FA655)),
        ],
      ),
    );
  }
}
