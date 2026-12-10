import 'dart:convert';

// Flutter translation of cocoa/src/app/pages/RegisterTalent.tsx

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/services/auth_service.dart';
import '../../core/utils/register_rules.dart';
import '../shared/google_signup_banner.dart';
import '../shared/loading_splash.dart';
import '../shared/location_picker.dart';
import 'talent_ui_shared.dart';
import '../../core/l10n/app_language.dart';

class RegisterTalentScreen extends StatefulWidget {
  const RegisterTalentScreen({super.key, this.google});

  /// Set when finishing a "Sign in with Google" for a new account.
  final GoogleSignup? google;

  @override
  State<RegisterTalentScreen> createState() => _RegisterTalentScreenState();
}

class _RegisterTalentScreenState extends State<RegisterTalentScreen> {
  bool showPassword = false;
  bool showConfirmPassword = false;
  String selectedGender = '';
  String selectedYearsOfExperience = '';
  final ImagePicker _imagePicker = ImagePicker();
  String? _identityDocumentPath;
  String? _selfieVerificationPath;

  final TextEditingController usernameController = TextEditingController();
  final TextEditingController passwordController = TextEditingController();
  final TextEditingController confirmPasswordController =
      TextEditingController();
  final TextEditingController stageNameController = TextEditingController();
  final TextEditingController bioController = TextEditingController();
  final TextEditingController firstNameController = TextEditingController();
  final TextEditingController lastNameController = TextEditingController();
  final TextEditingController emailController = TextEditingController();
  final TextEditingController birthDateController = TextEditingController();
  final TextEditingController phoneCountryCodeController =
      TextEditingController(text: '+62');
  final TextEditingController phoneNumberController = TextEditingController();
  final TextEditingController addressController = TextEditingController();
  final TextEditingController cityController = TextEditingController();
  final TextEditingController countryController = TextEditingController();
  final TextEditingController postcodeController = TextEditingController();
  late final RegisterLocationController _location = RegisterLocationController(
    country: countryController,
    phoneCode: phoneCountryCodeController,
    city: cityController,
  )..addListener(_locationChanged);

  void _locationChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  final List<String> selectedLanguages = [];
  final List<String> selectedSpecialties = [];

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

  bool get _withGoogle => widget.google != null;

  @override
  void initState() {
    super.initState();
    final google = widget.google;
    if (google != null) {
      emailController.text = google.email;
      firstNameController.text = google.givenName;
      lastNameController.text = google.familyName;
    }
  }

  @override
  void dispose() {
    usernameController.dispose();
    passwordController.dispose();
    confirmPasswordController.dispose();
    stageNameController.dispose();
    bioController.dispose();
    firstNameController.dispose();
    lastNameController.dispose();
    emailController.dispose();
    birthDateController.dispose();
    phoneCountryCodeController.dispose();
    phoneNumberController.dispose();
    addressController.dispose();
    cityController.dispose();
    countryController.dispose();
    _location.dispose();
    postcodeController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (usernameController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr('Username is required', 'Nama pengguna wajib diisi'),
          ),
        ),
      );
      return;
    }
    if (!_withGoogle && !isStrongPassword(passwordController.text)) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(passwordRuleMessage)));
      return;
    }
    if (!_withGoogle &&
        passwordController.text != confirmPasswordController.text) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr('Passwords do not match', 'Kata sandi tidak sama')),
        ),
      );
      return;
    }
    if (stageNameController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr('Stage name is required', 'Nama panggung wajib diisi'),
          ),
        ),
      );
      return;
    }
    if (bioController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Bio is required', 'Bio wajib diisi'))),
      );
      return;
    }
    if (selectedLanguages.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr('Select at least one language', 'Pilih minimal satu bahasa'),
          ),
        ),
      );
      return;
    }
    if (selectedSpecialties.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr('Select at least one specialty', 'Pilih minimal satu keahlian'),
          ),
        ),
      );
      return;
    }
    if (birthDateController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr('Birth date is required', 'Tanggal lahir wajib diisi'),
          ),
        ),
      );
      return;
    }
    final birthDate = _parseBirthDate();
    if (birthDate == null || !isOldEnough(birthDate)) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(minimumAgeMessage)));
      return;
    }
    if (selectedGender.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr('Gender is required', 'Jenis kelamin wajib diisi')),
        ),
      );
      return;
    }
    if (firstNameController.text.trim().isEmpty ||
        lastNameController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'First name and last name are required',
              'Nama depan dan nama belakang wajib diisi',
            ),
          ),
        ),
      );
      return;
    }
    if (emailController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Email is required', 'Email wajib diisi'))),
      );
      return;
    }
    if (phoneCountryCodeController.text.trim().isEmpty ||
        phoneNumberController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Phone country code and number are required',
              'Kode negara dan nomor HP wajib diisi',
            ),
          ),
        ),
      );
      return;
    }
    if (addressController.text.trim().isEmpty ||
        cityController.text.trim().isEmpty ||
        countryController.text.trim().isEmpty ||
        postcodeController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Address, city, country, and postcode are required',
              'Alamat, kota, negara dan kode pos wajib diisi',
            ),
          ),
        ),
      );
      return;
    }
    if (selectedYearsOfExperience.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Years of experience is required',
              'Lama pengalaman wajib diisi',
            ),
          ),
        ),
      );
      return;
    }
    final confirmed = await _showConfirmationDialog(
      title: tr('Confirm Registration', 'Konfirmasi Pendaftaran'),
      message: tr(
        'Are you sure you want to create this talent account?',
        'Apakah Anda yakin ingin membuat akun talent ini?',
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }

    final RegisterResult result;
    try {
      result = await AppLoadingOverlay.of(context).run<RegisterResult>(
        () => AuthService.registerTalent(
          fields: _buildRegisterPayload(),
          identityDocumentPath: _identityDocumentPath,
          selfieVerificationPath: _selfieVerificationPath,
        ),
        message: tr('Creating the talent account...', 'Membuat akun talent...'),
      );
    } on AuthServiceException catch (error) {
      if (!mounted) {
        return;
      }

      await _showRegisterResultDialog(
        title: tr('Registration Failed', 'Pendaftaran Gagal'),
        message: error.message,
      );
      return;
    } catch (_) {
      if (!mounted) {
        return;
      }

      await _showRegisterResultDialog(
        title: tr('Registration Failed', 'Pendaftaran Gagal'),
        message: tr(
          'Something went wrong while creating the talent account. Please try again.',
          'Terjadi kesalahan saat membuat akun talent. Coba lagi.',
        ),
      );
      return;
    }

    if (!mounted) {
      return;
    }

    // Signed up with Google: the account is active and signed in.
    if (result.login != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr('Talent account created.', 'Akun talent berhasil dibuat.'),
          ),
        ),
      );
      Navigator.pushNamedAndRemoveUntil(
        context,
        '/talent-home',
        (route) => false,
      );
      return;
    }

    await _showRegisterResultDialog(
      title: result.title,
      message: result.message,
    );

    if (!mounted) {
      return;
    }

    Navigator.pushReplacementNamed(context, '/login');
  }

  @override
  Widget build(BuildContext context) {
    final passwordsMatch =
        passwordController.text.isNotEmpty &&
        passwordController.text == confirmPasswordController.text;

    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [talentPurple, talentPink],
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                ),
              ),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(
                      Icons.chevron_left_rounded,
                      color: Colors.white,
                      size: 30,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    tr('Become a Talent', 'Jadi Talent'),
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    if (widget.google != null)
                      GoogleSignupBanner(signup: widget.google!),
                    TalentSectionCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr('Account Credentials', 'Data Akun'),
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 16,
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: usernameController,
                            decoration: _inputDecoration(
                              tr('Username', 'Nama pengguna'),
                              Icons.person_outline_rounded,
                            ),
                          ),
                          // Google sign-ups have no password.
                          if (!_withGoogle) ...[
                            const SizedBox(height: 14),
                            TextField(
                              controller: passwordController,
                              obscureText: !showPassword,
                              onChanged: (_) => setState(() {}),
                              decoration:
                                  _inputDecoration(
                                    tr('Password', 'Kata sandi'),
                                    Icons.lock_outline_rounded,
                                  ).copyWith(
                                    suffixIcon: IconButton(
                                      onPressed: () => setState(
                                        () => showPassword = !showPassword,
                                      ),
                                      icon: Icon(
                                        showPassword
                                            ? Icons.visibility_off_rounded
                                            : Icons.visibility_rounded,
                                      ),
                                    ),
                                  ),
                            ),
                            const SizedBox(height: 14),
                            TextField(
                              controller: confirmPasswordController,
                              obscureText: !showConfirmPassword,
                              onChanged: (_) => setState(() {}),
                              decoration:
                                  _inputDecoration(
                                    tr(
                                      'Confirm Password',
                                      'Konfirmasi Kata Sandi',
                                    ),
                                    Icons.lock_outline_rounded,
                                  ).copyWith(
                                    suffixIcon: IconButton(
                                      onPressed: () => setState(
                                        () => showConfirmPassword =
                                            !showConfirmPassword,
                                      ),
                                      icon: Icon(
                                        showConfirmPassword
                                            ? Icons.visibility_off_rounded
                                            : Icons.visibility_rounded,
                                      ),
                                    ),
                                  ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Icon(
                                  passwordsMatch
                                      ? Icons.check_circle
                                      : Icons.error_outline_rounded,
                                  size: 14,
                                  color: passwordsMatch
                                      ? const Color(0xFF2FA655)
                                      : const Color(0xFFD94B58),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  passwordsMatch
                                      ? tr(
                                          'Passwords match',
                                          'Kata sandi cocok',
                                        )
                                      : tr(
                                          'Passwords do not match',
                                          'Kata sandi tidak sama',
                                        ),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: passwordsMatch
                                        ? const Color(0xFF2FA655)
                                        : const Color(0xFFD94B58),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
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
                          TextField(
                            controller: stageNameController,
                            decoration: _inputDecoration(
                              tr('Stage Name', 'Nama Panggung'),
                              Icons.star_rounded,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              tr(
                                'This is how users will see you on the platform',
                                'Begini pengguna akan melihat kamu di aplikasi',
                              ),
                              style: TextStyle(
                                fontSize: 12,
                                color: Color(0xFF8E8780),
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: bioController,
                            maxLines: 4,
                            onChanged: (_) => setState(() {}),
                            inputFormatters: [
                              LengthLimitingTextInputFormatter(500),
                            ],
                            decoration: _inputDecoration(
                              tr('Bio / Description', 'Bio / Deskripsi'),
                              Icons.person_outline_rounded,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              tr(
                                '${bioController.text.length}/500 characters',
                                '${bioController.text.length}/500 karakter',
                              ),
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF8E8780),
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          DropdownButtonFormField<String>(
                            value: selectedYearsOfExperience.isEmpty
                                ? null
                                : selectedYearsOfExperience,
                            items: [
                              DropdownMenuItem(
                                value: '0',
                                child: Text(
                                  tr('Less than 1 year', 'Kurang dari 1 tahun'),
                                ),
                              ),
                              DropdownMenuItem(
                                value: '1',
                                child: Text(tr('1 year', '1 tahun')),
                              ),
                              DropdownMenuItem(
                                value: '2',
                                child: Text(tr('2 years', '2 tahun')),
                              ),
                              DropdownMenuItem(
                                value: '3',
                                child: Text(tr('3 years', '3 tahun')),
                              ),
                              DropdownMenuItem(
                                value: '4',
                                child: Text(tr('4 years', '4 tahun')),
                              ),
                              DropdownMenuItem(
                                value: '5',
                                child: Text(tr('5+ years', '5+ tahun')),
                              ),
                            ],
                            onChanged: (value) {
                              setState(() {
                                selectedYearsOfExperience = value ?? '';
                              });
                            },
                            decoration: _inputDecoration(
                              tr('Years of Experience', 'Lama Pengalaman'),
                              Icons.work_outline_rounded,
                            ),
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
                            tr('Personal Information', 'Data Pribadi'),
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 16,
                            ),
                          ),
                          const SizedBox(height: 14),
                          DropdownButtonFormField<String>(
                            value: selectedGender.isEmpty
                                ? null
                                : selectedGender,
                            items: [
                              DropdownMenuItem(
                                value: 'Male',
                                child: Text(tr('Male', 'Laki-laki')),
                              ),
                              DropdownMenuItem(
                                value: 'Female',
                                child: Text(tr('Female', 'Perempuan')),
                              ),
                              DropdownMenuItem(
                                value: 'Other',
                                child: Text(tr('Other', 'Lainnya')),
                              ),
                            ],
                            onChanged: (value) {
                              setState(() {
                                selectedGender = value ?? '';
                              });
                            },
                            decoration: _inputDecoration(
                              tr('Gender', 'Jenis Kelamin'),
                              Icons.people_outline_rounded,
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: firstNameController,
                            decoration: _inputDecoration(
                              tr('First Name', 'Nama Depan'),
                              Icons.person_outline_rounded,
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: lastNameController,
                            decoration: _inputDecoration(
                              tr('Last Name', 'Nama Belakang'),
                              Icons.person_outline_rounded,
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: birthDateController,
                            readOnly: true,
                            onTap: _pickBirthDate,
                            decoration: _inputDecoration(
                              tr('Birth Date (18+)', 'Tanggal Lahir (18+)'),
                              Icons.calendar_today_rounded,
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: emailController,
                            // The email Google proved.
                            readOnly: _withGoogle,
                            keyboardType: TextInputType.emailAddress,
                            decoration: _inputDecoration(
                              tr('Email Address', 'Alamat Email'),
                              Icons.email_outlined,
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: countryController,
                            readOnly: true,
                            onTap: () => _location.pickCountry(context),
                            decoration:
                                _inputDecoration(
                                  tr('Country', 'Negara'),
                                  Icons.public_rounded,
                                ).copyWith(
                                  suffixIcon: const Icon(
                                    Icons.keyboard_arrow_down,
                                  ),
                                ),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: phoneCountryCodeController,
                            decoration:
                                _inputDecoration(
                                  tr('Phone Country Code', 'Kode Negara HP'),
                                  Icons.add_call,
                                ).copyWith(
                                  helperText: tr(
                                    'Filled in automatically from the country.',
                                    'Terisi otomatis dari negara.',
                                  ),
                                ),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: phoneNumberController,
                            keyboardType: TextInputType.phone,
                            decoration: _inputDecoration(
                              tr('Phone Number', 'Nomor HP'),
                              Icons.phone_outlined,
                            ),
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
                            tr('Address Information', 'Data Alamat'),
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 16,
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: cityController,
                            readOnly: true,
                            onTap: () => _location.pickCity(context),
                            decoration:
                                _inputDecoration(
                                  _location.selectedCountry == null
                                      ? tr(
                                          'City (choose a country first)',
                                          'Kota (pilih negara dulu)',
                                        )
                                      : tr('City', 'Kota'),
                                  Icons.location_city_outlined,
                                ).copyWith(
                                  suffixIcon: const Icon(
                                    Icons.keyboard_arrow_down,
                                  ),
                                ),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: addressController,
                            maxLines: 3,
                            decoration: _inputDecoration(
                              tr('Address', 'Alamat'),
                              Icons.home_outlined,
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: postcodeController,
                            decoration: _inputDecoration(
                              tr('Postcode / ZIP Code', 'Kode Pos'),
                              Icons.markunread_mailbox_outlined,
                            ),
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
                            tr('Languages', 'Bahasa'),
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 16,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: availableLanguages.map((language) {
                              final active = selectedLanguages.contains(
                                language,
                              );
                              return FilterChip(
                                label: Text(language),
                                selected: active,
                                onSelected: (_) {
                                  setState(() {
                                    if (active) {
                                      selectedLanguages.remove(language);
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
                              fontSize: 16,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: availableSpecialties.map((specialty) {
                              final active = selectedSpecialties.contains(
                                specialty,
                              );
                              return FilterChip(
                                label: Text(specialty),
                                selected: active,
                                onSelected: (_) {
                                  setState(() {
                                    if (active) {
                                      selectedSpecialties.remove(specialty);
                                    } else {
                                      selectedSpecialties.add(specialty);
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
                    const SizedBox(height: 16),
                    TalentSectionCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr('Identity & Media', 'Identitas & Media'),
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 16,
                            ),
                          ),
                          const SizedBox(height: 14),
                          _uploadTile(
                            Icons.badge_outlined,
                            tr(
                              'Upload Identity Card (Optional)',
                              'Unggah KTP (Opsional)',
                            ),
                            tr(
                              'Used for verification',
                              'Dipakai untuk verifikasi',
                            ),
                            selectedLabel: _selectedFileName(
                              _identityDocumentPath,
                            ),
                            onPressed: _pickIdentityDocument,
                          ),
                          const SizedBox(height: 12),
                          _uploadTile(
                            Icons.camera_alt_rounded,
                            tr(
                              'Upload Selfie Verification (Optional)',
                              'Unggah Swafoto Verifikasi (Opsional)',
                            ),
                            tr(
                              'Take a selfie holding your ID',
                              'Swafoto sambil memegang KTP',
                            ),
                            selectedLabel: _selectedFileName(
                              _selfieVerificationPath,
                            ),
                            onPressed: _pickSelfieVerification,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _submit,
                        style: FilledButton.styleFrom(
                          backgroundColor: talentPurple,
                          foregroundColor: Colors.white,
                          minimumSize: const Size.fromHeight(54),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                        ),
                        child: Text(
                          tr('Create Talent Account', 'Buat Akun Talent'),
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
    );
  }

  InputDecoration _inputDecoration(String hint, IconData icon) {
    return InputDecoration(
      hintText: hint,
      prefixIcon: Icon(icon, color: const Color(0xFFA59D96)),
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: Color(0xFFE6DED6)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: Color(0xFFE6DED6)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: talentPurple),
      ),
    );
  }

  Future<void> _pickBirthDate() async {
    final initialDate = _parseBirthDate() ?? DateTime(2000, 1, 1);
    final picked = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: DateTime(1900),
      lastDate: latestAllowedBirthDate(),
    );

    if (picked == null) {
      return;
    }

    final day = picked.day.toString().padLeft(2, '0');
    final month = picked.month.toString().padLeft(2, '0');
    final year = picked.year.toString().padLeft(4, '0');

    setState(() {
      birthDateController.text = '$day/$month/$year';
    });
  }

  Map<String, String> _buildRegisterPayload() {
    return {
      'username': usernameController.text.trim(),
      if (!_withGoogle) 'password': passwordController.text,
      if (!_withGoogle) 'confirm_password': confirmPasswordController.text,
      if (widget.google != null)
        'google_signup_token': widget.google!.signupToken,
      'stage_name': stageNameController.text.trim(),
      'bio': bioController.text.trim(),
      'years_of_experience': selectedYearsOfExperience,
      'first_name': firstNameController.text.trim(),
      'last_name': lastNameController.text.trim(),
      'email': emailController.text.trim(),
      'languages': jsonEncode(selectedLanguages),
      'specialties': jsonEncode(selectedSpecialties),
      'gender': selectedGender.toLowerCase(),
      'date_of_birth': _formatBirthDateForApi(),
      'phone_country_code': phoneCountryCodeController.text.trim(),
      'phone': _normalizeLocalPhoneNumber(),
      'address': addressController.text.trim(),
      'city': cityController.text.trim(),
      'country': countryController.text.trim(),
      'postcode': postcodeController.text.trim(),
    };
  }

  String _formatBirthDateForApi() {
    final parsed = _parseBirthDate();
    if (parsed == null) {
      return '';
    }

    final year = parsed.year.toString().padLeft(4, '0');
    final month = parsed.month.toString().padLeft(2, '0');
    final day = parsed.day.toString().padLeft(2, '0');
    return '$year-$month-$day';
  }

  String _normalizeLocalPhoneNumber() {
    final rawPhone = phoneNumberController.text.trim();
    final countryCodeDigits = phoneCountryCodeController.text.replaceAll(
      RegExp(r'\D'),
      '',
    );
    final phoneDigits = rawPhone.replaceAll(RegExp(r'\D'), '');

    if (phoneDigits.isEmpty) {
      return rawPhone;
    }

    if (countryCodeDigits.isNotEmpty &&
        phoneDigits.startsWith(countryCodeDigits)) {
      return '0${phoneDigits.substring(countryCodeDigits.length)}';
    }

    return phoneDigits.startsWith('0') ? phoneDigits : rawPhone;
  }

  Future<void> _pickIdentityDocument() async {
    final file = await _imagePicker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 90,
    );
    if (file == null || !mounted) {
      return;
    }

    setState(() {
      _identityDocumentPath = file.path;
    });
  }

  Future<void> _pickSelfieVerification() async {
    final file = await _imagePicker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 90,
    );
    if (file == null || !mounted) {
      return;
    }

    setState(() {
      _selfieVerificationPath = file.path;
    });
  }

  String? _selectedFileName(String? path) {
    if (path == null || path.trim().isEmpty) {
      return null;
    }

    final normalized = path.replaceAll('\\', '/');
    return normalized.split('/').last;
  }

  Future<void> _showRegisterResultDialog({
    required String title,
    required String message,
  }) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(tr('OK', 'Oke')),
            ),
          ],
        );
      },
    );
  }

  Future<bool?> _showConfirmationDialog({
    required String title,
    required String message,
  }) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(tr('Cancel', 'Batal')),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(tr('Continue', 'Lanjut')),
            ),
          ],
        );
      },
    );
  }

  DateTime? _parseBirthDate() {
    final raw = birthDateController.text.trim();
    if (raw.isEmpty) {
      return null;
    }

    final parts = raw.split('/');
    if (parts.length != 3) {
      return null;
    }

    final day = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    final year = int.tryParse(parts[2]);
    if (day == null || month == null || year == null) {
      return null;
    }

    return DateTime(year, month, day);
  }

  Widget _uploadTile(
    IconData icon,
    String title,
    String subtitle, {
    required VoidCallback onPressed,
    String? selectedLabel,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF8F5F1),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE6DED6)),
      ),
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: const Color(0xFFEDE5FF),
            child: Icon(icon, color: talentPurple),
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
                if (selectedLabel != null && selectedLabel.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      selectedLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        color: talentPurple,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          OutlinedButton(
            onPressed: onPressed,
            child: Text(tr('Upload', 'Unggah')),
          ),
        ],
      ),
    );
  }
}
