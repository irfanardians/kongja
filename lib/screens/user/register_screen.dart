// Flutter translation of cocoa/src/app/pages/Register.tsx
//
// Semua input (username, password, nama, email, phone, dst) harus terhubung ke backend.
// Gunakan Provider/Bloc untuk state management dan koneksi API.
//
// Contoh endpoint:
// - POST /register { ... }
//
// Untuk pengembangan backend, pastikan validasi dan response sesuai kebutuhan UI.

import 'package:flutter/material.dart';

import '../../core/services/auth_service.dart';
import '../../core/utils/register_rules.dart';
import '../shared/google_signup_banner.dart';
import '../shared/loading_splash.dart';
import '../shared/location_picker.dart';
import '../../core/l10n/app_language.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key, this.google});

  /// Set when finishing a "Sign in with Google" for a new account.
  final GoogleSignup? google;

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final TextEditingController _usernameController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmPasswordController =
      TextEditingController();
  final TextEditingController _firstNameController = TextEditingController();
  final TextEditingController _lastNameController = TextEditingController();
  final TextEditingController _callNameController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _phoneCountryCodeController =
      TextEditingController(text: '+62');
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _dateOfBirthController = TextEditingController();
  final TextEditingController _addressController = TextEditingController();
  final TextEditingController _countryController = TextEditingController();
  final TextEditingController _cityController = TextEditingController();
  final TextEditingController _postcodeController = TextEditingController();
  late final RegisterLocationController _location = RegisterLocationController(
    country: _countryController,
    phoneCode: _phoneCountryCodeController,
    city: _cityController,
  );

  // Semua field register
  String username = '';
  String password = '';
  String confirmPassword = '';
  String firstName = '';
  String lastName = '';
  String callName = '';
  String email = '';
  String phoneCountryCode = '+62';
  String phone = '';
  String gender = '';
  String dateOfBirth = '';
  String address = '';
  String country = '';
  String city = '';
  String postcode = '';
  bool showPassword = false;
  bool showConfirmPassword = false;
  bool agree = false;

  @override
  void initState() {
    super.initState();
    _bindController(_usernameController, (value) => username = value);
    _bindController(_passwordController, (value) => password = value);
    _bindController(
      _confirmPasswordController,
      (value) => confirmPassword = value,
    );
    _bindController(_firstNameController, (value) => firstName = value);
    _bindController(_lastNameController, (value) => lastName = value);
    _bindController(_callNameController, (value) => callName = value);
    _bindController(_emailController, (value) => email = value);
    _bindController(
      _phoneCountryCodeController,
      (value) => phoneCountryCode = value,
    );
    _bindController(_phoneController, (value) => phone = value);
    _bindController(_addressController, (value) => address = value);
    _bindController(_countryController, (value) => country = value);
    _bindController(_cityController, (value) => city = value);
    _bindController(_postcodeController, (value) => postcode = value);

    phoneCountryCode = _phoneCountryCodeController.text;
    _location.addListener(_locationChanged);

    final google = widget.google;
    if (google != null) {
      _emailController.text = google.email;
      _firstNameController.text = google.givenName;
      _lastNameController.text = google.familyName;
      _callNameController.text = google.givenName;
    }
  }

  bool get _withGoogle => widget.google != null;

  void _locationChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  void _bindController(
    TextEditingController controller,
    ValueChanged<String> assign,
  ) {
    assign(controller.text);
    controller.addListener(() {
      assign(controller.text);
    });
  }

  void _setDateOfBirth(DateTime value) {
    dateOfBirth = _formatDateForApi(value);
    _dateOfBirthController.text = _formatDateForDisplay(value);
  }

  String _formatDateForApi(DateTime value) {
    final year = value.year.toString().padLeft(4, '0');
    final month = value.month.toString().padLeft(2, '0');
    final day = value.day.toString().padLeft(2, '0');
    return '$year-$month-$day';
  }

  String _formatDateForDisplay(DateTime value) {
    final day = value.day.toString().padLeft(2, '0');
    final month = value.month.toString().padLeft(2, '0');
    final year = value.year.toString().padLeft(4, '0');
    return '$day/$month/$year';
  }

  DateTime _initialDateOfBirth() {
    return DateTime.tryParse(dateOfBirth) ?? DateTime(2000, 1, 1);
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _firstNameController.dispose();
    _lastNameController.dispose();
    _callNameController.dispose();
    _emailController.dispose();
    _phoneCountryCodeController.dispose();
    _phoneController.dispose();
    _dateOfBirthController.dispose();
    _addressController.dispose();
    _countryController.dispose();
    _cityController.dispose();
    _location.dispose();
    _postcodeController.dispose();
    super.dispose();
  }

  // Komentar backend:
  // TODO: Ganti bagian handleRegister dengan pemanggilan API POST /register
  Future<void> handleRegister() async {
    final validationMessage = _validateForm();
    if (validationMessage != null) {
      _showSnackBar(validationMessage);
      return;
    }

    final confirmed = await _showConfirmationDialog(
      title: tr('Confirm Registration', 'Konfirmasi Pendaftaran'),
      message: tr(
        'Are you sure you want to create this account?',
        'Apakah Anda yakin ingin membuat akun ini?',
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }

    try {
      final result = await AppLoadingOverlay.of(context).run<RegisterResult>(
        () => AuthService.registerUser(_buildRegisterPayload()),
        message: tr('Creating the user account...', 'Membuat akun pengguna...'),
      );

      if (!mounted) {
        return;
      }

      // Signed up with Google: the account is active and signed in.
      if (result.login != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr(
                'Account created. Welcome!',
                'Akun berhasil dibuat. Selamat datang!',
              ),
            ),
          ),
        );
        Navigator.pushNamedAndRemoveUntil(context, '/home', (route) => false);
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
    } on AuthServiceException catch (error) {
      if (!mounted) {
        return;
      }
      await _showRegisterResultDialog(
        title: tr('Registration Failed', 'Pendaftaran Gagal'),
        message: error.message,
      );
    } catch (_) {
      if (!mounted) {
        return;
      }
      await _showRegisterResultDialog(
        title: tr('Registration Failed', 'Pendaftaran Gagal'),
        message: tr(
          'Something went wrong while creating the account. Please try again.',
          'Terjadi kesalahan saat membuat akun. Coba lagi.',
        ),
      );
    }
  }

  Map<String, dynamic> _buildRegisterPayload() {
    final google = widget.google;
    return {
      'username': username.trim(),
      if (google == null) 'password': password,
      if (google == null) 'confirm_password': confirmPassword,
      if (google != null) 'google_signup_token': google.signupToken,
      'first_name': firstName.trim(),
      'last_name': lastName.trim(),
      'call_name': callName.trim(),
      'gender': gender.toLowerCase(),
      'date_of_birth': dateOfBirth.trim(),
      'email': email.trim(),
      'phone_country_code': phoneCountryCode.trim(),
      'phone': _normalizeLocalPhoneNumber(),
      'address': address.trim(),
      'country': country.trim(),
      'city': city.trim(),
      'postcode': postcode.trim(),
      'agree_terms': agree,
    };
  }

  String _normalizeLocalPhoneNumber() {
    final rawPhone = phone.trim();
    final countryCodeDigits = phoneCountryCode.replaceAll(RegExp(r'\D'), '');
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

  String? _validateForm() {
    if (username.trim().isEmpty ||
        (!_withGoogle && (password.isEmpty || confirmPassword.isEmpty)) ||
        firstName.trim().isEmpty ||
        lastName.trim().isEmpty ||
        callName.trim().isEmpty ||
        gender.isEmpty ||
        dateOfBirth.trim().isEmpty ||
        email.trim().isEmpty ||
        phoneCountryCode.trim().isEmpty ||
        phone.trim().isEmpty ||
        address.trim().isEmpty ||
        country.trim().isEmpty ||
        city.trim().isEmpty ||
        postcode.trim().isEmpty) {
      return tr('All fields are required.', 'Semua kolom wajib diisi.');
    }

    if (!_withGoogle && !isStrongPassword(password)) {
      return passwordRuleMessage;
    }

    if (!_withGoogle && password != confirmPassword) {
      return tr('Passwords do not match!', 'Kata sandi tidak sama!');
    }

    final birthDate = DateTime.tryParse(dateOfBirth);
    if (birthDate == null || !isOldEnough(birthDate)) {
      return minimumAgeMessage;
    }

    if (!agree) {
      return tr(
        'You must agree to the Terms of Service and Privacy Policy.',
        'Anda harus menyetujui Syarat Layanan dan Kebijakan Privasi.',
      );
    }

    return null;
  }

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        color: const Color(0xFFF5F1E8),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Container(
              width: 400,
              constraints: const BoxConstraints(maxWidth: 400),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(28),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 24,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Header
                  Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        colors: [Color(0xFFF59E42), Color(0xFFFF9800)],
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                      ),
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(28),
                      ),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 18,
                    ),
                    child: Row(
                      children: [
                        IconButton(
                          icon: const Icon(
                            Icons.arrow_back,
                            color: Colors.white,
                          ),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          tr('Create Account', 'Buat Akun'),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                            fontSize: 20,
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Content
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (widget.google != null)
                          GoogleSignupBanner(signup: widget.google!),
                        // Account Credentials
                        Container(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: const Color(0xFFE5E7EB)),
                          ),
                          padding: const EdgeInsets.all(16),
                          margin: const EdgeInsets.only(bottom: 24),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                tr('Account Credentials', 'Data Akun'),
                                style: TextStyle(fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 16),
                              // Username
                              _buildTextField(
                                label: tr('Username', 'Nama pengguna'),
                                controller: _usernameController,
                                onChanged: (_) => setState(() {}),
                                icon: Icons.person_outline,
                                required: true,
                                hint: tr(
                                  'Choose a username',
                                  'Pilih nama pengguna',
                                ),
                              ),
                              // Google sign-ups have no password.
                              if (!_withGoogle) const SizedBox(height: 12),
                              // Password
                              if (!_withGoogle)
                                _buildPasswordField(
                                  label: tr('Password', 'Kata sandi'),
                                  controller: _passwordController,
                                  onChanged: (_) => setState(() {}),
                                  show: showPassword,
                                  toggleShow: () => setState(
                                    () => showPassword = !showPassword,
                                  ),
                                  required: true,
                                  hint: tr(
                                    'Enter password',
                                    'Masukkan kata sandi',
                                  ),
                                ),
                              if (!_withGoogle) const SizedBox(height: 12),
                              // Confirm Password
                              if (!_withGoogle)
                                _buildPasswordField(
                                  label: tr(
                                    'Confirm Password',
                                    'Konfirmasi Kata Sandi',
                                  ),
                                  controller: _confirmPasswordController,
                                  onChanged: (_) => setState(() {}),
                                  show: showConfirmPassword,
                                  toggleShow: () => setState(
                                    () => showConfirmPassword =
                                        !showConfirmPassword,
                                  ),
                                  required: true,
                                  hint: tr(
                                    'Re-enter password',
                                    'Ketik ulang kata sandi',
                                  ),
                                ),
                              if (password.isNotEmpty &&
                                  confirmPassword.isNotEmpty &&
                                  password != confirmPassword)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.error_outline,
                                        color: Colors.red,
                                        size: 16,
                                      ),
                                      SizedBox(width: 4),
                                      Text(
                                        tr(
                                          'Passwords do not match',
                                          'Kata sandi tidak sama',
                                        ),
                                        style: TextStyle(
                                          color: Colors.red,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              if (password.isNotEmpty &&
                                  confirmPassword.isNotEmpty &&
                                  password == confirmPassword)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.check_circle,
                                        color: Colors.green,
                                        size: 16,
                                      ),
                                      SizedBox(width: 4),
                                      Text(
                                        tr(
                                          'Passwords match',
                                          'Kata sandi cocok',
                                        ),
                                        style: TextStyle(
                                          color: Colors.green,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              const SizedBox(height: 12),
                              Container(
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFF8E1),
                                  border: Border.all(color: Color(0xFFFFECB3)),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                padding: const EdgeInsets.all(10),
                                child: Text(
                                  tr(
                                    'Password Requirements:\n• At least 8 characters long\n• Include uppercase and lowercase letters\n• Include at least one number\n• Include at least one special character',
                                    'Syarat Kata Sandi:\n• Minimal 8 karakter\n• Ada huruf besar dan huruf kecil\n• Ada minimal satu angka\n• Ada minimal satu karakter khusus',
                                  ),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFFF59E42),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),

                        // Personal Information
                        Container(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: const Color(0xFFE5E7EB)),
                          ),
                          padding: const EdgeInsets.all(16),
                          margin: const EdgeInsets.only(bottom: 24),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                tr('Personal Information', 'Data Pribadi'),
                                style: TextStyle(fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 16),
                              _buildTextField(
                                label: tr('First Name', 'Nama Depan'),
                                controller: _firstNameController,
                                onChanged: (_) => setState(() {}),
                                icon: Icons.person_outline,
                                required: true,
                                hint: tr(
                                  'Enter your first name',
                                  'Masukkan nama depan',
                                ),
                                helper: tr(
                                  'Legal name as per ID (cannot be changed later)',
                                  'Nama resmi sesuai KTP (tidak bisa diubah nanti)',
                                ),
                              ),
                              const SizedBox(height: 12),
                              _buildTextField(
                                label: tr('Last Name', 'Nama Belakang'),
                                controller: _lastNameController,
                                onChanged: (_) => setState(() {}),
                                icon: Icons.person_outline,
                                required: true,
                                hint: tr(
                                  'Enter your last name',
                                  'Masukkan nama belakang',
                                ),
                                helper: tr(
                                  'Legal name as per ID (cannot be changed later)',
                                  'Nama resmi sesuai KTP (tidak bisa diubah nanti)',
                                ),
                              ),
                              const SizedBox(height: 12),
                              _buildTextField(
                                label: tr(
                                  'Call Name (Nickname)',
                                  'Nama Panggilan',
                                ),
                                controller: _callNameController,
                                onChanged: (_) => setState(() {}),
                                icon: Icons.person_outline,
                                required: true,
                                hint: tr(
                                  'How should others call you?',
                                  'Bagaimana orang lain memanggilmu?',
                                ),
                                helper: tr(
                                  'This is how others will see your name',
                                  'Begini orang lain melihat namamu',
                                ),
                              ),
                              const SizedBox(height: 12),
                              _buildDropdownField(
                                label: tr('Gender', 'Jenis Kelamin'),
                                value: gender,
                                onChanged: (v) =>
                                    setState(() => gender = v ?? ''),
                                icon: Icons.people_outline,
                                required: true,
                                items: [
                                  tr('Male', 'Laki-laki'),
                                  tr('Female', 'Perempuan'),
                                  tr('Other', 'Lainnya'),
                                ],
                                helper: tr(
                                  'Cannot be changed later',
                                  'Tidak bisa diubah nanti',
                                ),
                              ),
                              const SizedBox(height: 12),
                              _buildTextField(
                                label: tr('Date of Birth', 'Tanggal Lahir'),
                                controller: _dateOfBirthController,
                                onChanged: (_) => setState(() {}),
                                icon: Icons.calendar_today,
                                required: true,
                                hint: tr('DD/MM/YYYY', 'HH/BB/TTTT'),
                                isDate: true,
                                helper: tr(
                                  'Minimum age is 18. Cannot be changed later',
                                  'Usia minimal 18 tahun. Tidak bisa diubah nanti',
                                ),
                              ),
                              const SizedBox(height: 12),
                              _buildTextField(
                                label: tr('Email Address', 'Alamat Email'),
                                controller: _emailController,
                                readOnly: _withGoogle,
                                onChanged: (_) => setState(() {}),
                                icon: Icons.email_outlined,
                                required: true,
                                hint: tr('Enter your email', 'Masukkan email'),
                              ),
                              const SizedBox(height: 12),
                              _buildTextField(
                                label: tr('Country', 'Negara'),
                                controller: _countryController,
                                onChanged: (_) => setState(() {}),
                                icon: Icons.public,
                                required: true,
                                hint: tr('Choose a country', 'Pilih negara'),
                                onTap: () => _location.pickCountry(context),
                              ),
                              const SizedBox(height: 12),
                              _buildTextField(
                                label: tr(
                                  'Phone Country Code',
                                  'Kode Negara Telepon',
                                ),
                                controller: _phoneCountryCodeController,
                                onChanged: (_) => setState(() {}),
                                icon: Icons.add_call,
                                required: true,
                                hint: tr('Example: +62', 'Contoh: +62'),
                                helper: tr(
                                  'Filled in automatically from the country.',
                                  'Terisi otomatis dari negara.',
                                ),
                              ),
                              const SizedBox(height: 12),
                              _buildTextField(
                                label: tr('Phone Number', 'Nomor Telepon'),
                                controller: _phoneController,
                                onChanged: (_) => setState(() {}),
                                icon: Icons.phone_outlined,
                                required: true,
                                hint: tr(
                                  'Example: 08123456789',
                                  'Contoh: 08123456789',
                                ),
                                helper: tr(
                                  'Enter the local number without the country code.',
                                  'Masukkan nomor lokal tanpa kode negara.',
                                ),
                              ),
                            ],
                          ),
                        ),

                        // Address Information
                        Container(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: const Color(0xFFE5E7EB)),
                          ),
                          padding: const EdgeInsets.all(16),
                          margin: const EdgeInsets.only(bottom: 24),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                tr('Address Information', 'Data Alamat'),
                                style: TextStyle(fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 16),
                              _buildTextField(
                                label: tr('City', 'Kota'),
                                controller: _cityController,
                                onChanged: (_) => setState(() {}),
                                icon: Icons.location_city,
                                required: true,
                                hint: _location.selectedCountry == null
                                    ? tr(
                                        'Choose a country first',
                                        'Pilih negara dulu',
                                      )
                                    : tr('Choose a city', 'Pilih kota'),
                                onTap: () => _location.pickCity(context),
                              ),
                              const SizedBox(height: 12),
                              _buildTextField(
                                label: tr('Address', 'Alamat'),
                                controller: _addressController,
                                onChanged: (_) => setState(() {}),
                                icon: Icons.home_outlined,
                                required: true,
                                hint: tr(
                                  'Enter your full address',
                                  'Masukkan alamat lengkap',
                                ),
                                isMultiline: true,
                              ),
                              const SizedBox(height: 12),
                              _buildTextField(
                                label: tr('Postcode / ZIP Code', 'Kode Pos'),
                                controller: _postcodeController,
                                onChanged: (_) => setState(() {}),
                                icon: Icons.location_on_outlined,
                                required: true,
                                hint: tr(
                                  'Enter your postcode',
                                  'Masukkan kode pos',
                                ),
                              ),
                            ],
                          ),
                        ),

                        // Terms & Privacy
                        Container(
                          decoration: BoxDecoration(
                            color: const Color(0xFFE3F2FD),
                            border: Border.all(color: const Color(0xFF90CAF9)),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          padding: const EdgeInsets.all(12),
                          margin: const EdgeInsets.only(bottom: 24),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Checkbox(
                                value: agree,
                                onChanged: (v) =>
                                    setState(() => agree = v ?? false),
                                activeColor: const Color(0xFF1976D2),
                              ),
                              Expanded(
                                child: Text(
                                  tr(
                                    'I agree to the Terms of Service and Privacy Policy. I confirm that all information provided is accurate and truthful.',
                                    'Saya setuju dengan Syarat Layanan dan Kebijakan Privasi. Saya menyatakan semua data yang diberikan benar dan jujur.',
                                  ),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFF0D47A1),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),

                        // Register Button
                        SizedBox(
                          width: double.infinity,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [Color(0xFFF59E42), Color(0xFFFF9800)],
                                begin: Alignment.centerLeft,
                                end: Alignment.centerRight,
                              ),
                              borderRadius: BorderRadius.circular(16),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.15),
                                  blurRadius: 8,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: ElevatedButton(
                              onPressed: agree ? handleRegister : null,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.transparent,
                                shadowColor: Colors.transparent,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 16,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                elevation: 0,
                              ),
                              child: Text(
                                tr('Create Account', 'Buat Akun'),
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 16,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ),

                        // Login Link
                        Padding(
                          padding: const EdgeInsets.only(top: 18),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                tr(
                                  'Already have an account? ',
                                  'Sudah punya akun? ',
                                ),
                                style: TextStyle(
                                  fontSize: 13,
                                  color: Color(0xFF6B7280),
                                ),
                              ),
                              TextButton(
                                onPressed: () {
                                  Navigator.pushReplacementNamed(
                                    context,
                                    '/login',
                                  );
                                },
                                style: TextButton.styleFrom(
                                  foregroundColor: Color(0xFFF59E42),
                                  textStyle: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                child: Text(tr('Login here', 'Masuk di sini')),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTextField({
    required String label,
    required TextEditingController controller,
    required ValueChanged<String> onChanged,
    required IconData icon,
    bool required = false,
    String? hint,
    String? helper,
    bool isMultiline = false,
    bool isDate = false,
    VoidCallback? onTap,
    bool readOnly = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(
            text: label,
            style: const TextStyle(fontSize: 14, color: Color(0xFF374151)),
            children: required
                ? [
                    const TextSpan(
                      text: ' *',
                      style: TextStyle(color: Colors.red),
                    ),
                  ]
                : [],
          ),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Icon(icon, color: const Color(0xFF9CA3AF)),
            const SizedBox(width: 8),
            Expanded(
              child: isDate
                  ? TextField(
                      controller: controller,
                      readOnly: true,
                      decoration: InputDecoration(
                        hintText: hint,
                        border: InputBorder.none,
                      ),
                      onTap: () async {
                        DateTime? picked = await showDatePicker(
                          context: context,
                          initialDate: _initialDateOfBirth(),
                          firstDate: DateTime(1900),
                          lastDate: latestAllowedBirthDate(),
                        );
                        if (picked != null) {
                          _setDateOfBirth(picked);
                          onChanged(controller.text);
                        }
                      },
                    )
                  : onTap != null
                  ? TextField(
                      controller: controller,
                      readOnly: true,
                      onTap: onTap,
                      decoration: InputDecoration(
                        hintText: hint,
                        border: InputBorder.none,
                        suffixIcon: const Icon(Icons.keyboard_arrow_down),
                      ),
                    )
                  : TextField(
                      controller: controller,
                      onChanged: onChanged,
                      readOnly: readOnly,
                      decoration: InputDecoration(
                        hintText: hint,
                        border: InputBorder.none,
                      ),
                      minLines: isMultiline ? 3 : 1,
                      maxLines: isMultiline ? 5 : 1,
                    ),
            ),
          ],
        ),
        if (helper != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              helper,
              style: const TextStyle(fontSize: 11, color: Color(0xFF6B7280)),
            ),
          ),
      ],
    );
  }

  Widget _buildPasswordField({
    required String label,
    required TextEditingController controller,
    required ValueChanged<String> onChanged,
    required bool show,
    required VoidCallback toggleShow,
    bool required = false,
    String? hint,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(
            text: label,
            style: const TextStyle(fontSize: 14, color: Color(0xFF374151)),
            children: required
                ? [
                    const TextSpan(
                      text: ' *',
                      style: TextStyle(color: Colors.red),
                    ),
                  ]
                : [],
          ),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            const Icon(Icons.lock_outline, color: Color(0xFF9CA3AF)),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: controller,
                obscureText: !show,
                onChanged: onChanged,
                decoration: InputDecoration(
                  hintText: hint,
                  border: InputBorder.none,
                ),
              ),
            ),
            IconButton(
              icon: Icon(
                show ? Icons.visibility_off : Icons.visibility,
                color: const Color(0xFF9CA3AF),
              ),
              onPressed: toggleShow,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildDropdownField({
    required String label,
    required String value,
    required ValueChanged<String?> onChanged,
    required IconData icon,
    bool required = false,
    List<String> items = const [],
    String? helper,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(
            text: label,
            style: const TextStyle(fontSize: 14, color: Color(0xFF374151)),
            children: required
                ? [
                    const TextSpan(
                      text: ' *',
                      style: TextStyle(color: Colors.red),
                    ),
                  ]
                : [],
          ),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Icon(icon, color: const Color(0xFF9CA3AF)),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButton<String>(
                value: value.isEmpty ? null : value,
                isExpanded: true,
                hint: Text(tr('Select', 'Pilih')),
                items: items
                    .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                    .toList(),
                onChanged: onChanged,
                underline: Container(),
              ),
            ),
          ],
        ),
        if (helper != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              helper,
              style: const TextStyle(fontSize: 11, color: Color(0xFF6B7280)),
            ),
          ),
      ],
    );
  }
}
