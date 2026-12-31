import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../../auth/models/auth_session.dart';
import '../../auth/services/api_auth_service.dart';
import '../services/api_employee_profile_service.dart';
import '../services/employee_profile_service.dart';

class DirectorProfileScreen extends StatefulWidget {
  const DirectorProfileScreen({
    super.key,
    required this.session,
    this.profileService = const ApiEmployeeProfileService(),
    this.authService = const ApiAuthService(),
  });

  final AuthSession session;
  final EmployeeProfileService profileService;
  final ApiAuthService authService;

  @override
  State<DirectorProfileScreen> createState() => _DirectorProfileScreenState();
}

class _DirectorProfileScreenState extends State<DirectorProfileScreen> {
  final _profileFormKey = GlobalKey<FormState>();
  final _passwordFormKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _employeeIdController = TextEditingController();
  final _phoneController = TextEditingController();
  final _departmentController = TextEditingController();
  final _jobTitleController = TextEditingController();
  final _supervisorController = TextEditingController();
  final _addressController = TextEditingController();
  final _emergencyNameController = TextEditingController();
  final _emergencyPhoneController = TextEditingController();
  final _currentPasswordController = TextEditingController();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  DateTime? _dateOfBirth;
  String? _photoUrl;
  Uint8List? _photoBytes;
  String? _photoName;
  bool _loading = true;
  bool _savingProfile = false;
  bool _savingPassword = false;
  String? _error;
  String? _passwordError;
  AuthSession? _updatedSession;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _employeeIdController.dispose();
    _phoneController.dispose();
    _departmentController.dispose();
    _jobTitleController.dispose();
    _supervisorController.dispose();
    _addressController.dispose();
    _emergencyNameController.dispose();
    _emergencyPhoneController.dispose();
    _currentPasswordController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final response = await ApiClient.instance.get('/auth/me');
      final data = response['data'];
      if (data is! Map) {
        throw const EmployeeProfileServiceException(
          'The Director profile could not be loaded.',
        );
      }
      final profile = data['profile'] is Map
          ? Map<String, dynamic>.from(data['profile'] as Map)
          : const <String, dynamic>{};
      final photo = profile['photo'];
      final dateOfBirth = profile['dateOfBirth'];
      if (!mounted) return;
      setState(() {
        _nameController.text = '${data['fullName'] ?? ''}';
        _emailController.text = '${data['email'] ?? ''}';
        _employeeIdController.text = '${data['employeeId'] ?? ''}';
        _phoneController.text = '${data['phone'] ?? ''}';
        _departmentController.text = '${profile['department'] ?? ''}';
        _jobTitleController.text = '${profile['jobTitle'] ?? ''}';
        _supervisorController.text = '${profile['supervisorName'] ?? ''}';
        _addressController.text = '${profile['address'] ?? ''}';
        _emergencyNameController.text =
            '${profile['emergencyContactName'] ?? ''}';
        _emergencyPhoneController.text =
            '${profile['emergencyContactPhone'] ?? ''}';
        _dateOfBirth = dateOfBirth is String
            ? DateTime.tryParse(dateOfBirth)
            : null;
        _photoUrl = photo is Map && photo['secureUrl'] is String
            ? photo['secureUrl'] as String
            : widget.session.user.profile.photoUrl;
        _loading = false;
      });
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _loading = false;
        });
      }
    } on EmployeeProfileServiceException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _loading = false;
        });
      }
    }
  }

  Future<void> _pickPhoto() async {
    final image = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      imageQuality: 70,
    );
    if (!mounted || image == null) return;
    final bytes = await image.readAsBytes();
    if (!mounted) return;
    setState(() {
      _photoBytes = bytes;
      _photoName = image.name;
      _error = null;
    });
  }

  Future<void> _selectDateOfBirth() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final initialDate = _dateOfBirth ?? today;
    final selected = await showDatePicker(
      context: context,
      initialDate: initialDate.isAfter(today) ? today : initialDate,
      firstDate: DateTime(1900),
      lastDate: today,
      currentDate: today,
      helpText: 'SELECT DATE OF BIRTH',
    );
    if (selected != null && mounted) {
      setState(() => _dateOfBirth = selected);
    }
  }

  Future<void> _saveProfile() async {
    if (!_profileFormKey.currentState!.validate()) return;
    final existingPhoto = _photoUrl?.trim();
    if (_photoBytes == null &&
        (existingPhoto == null || existingPhoto.isEmpty)) {
      setState(() => _error = 'A profile photo is required.');
      return;
    }
    setState(() {
      _savingProfile = true;
      _error = null;
    });
    try {
      final photoUrl = await widget.profileService.saveProfile(
        fullName: _nameController.text.trim(),
        email: _emailController.text.trim(),
        employeeId: _employeeIdController.text.trim(),
        phoneNumber: _phoneController.text.trim(),
        department: _departmentController.text.trim(),
        jobTitle: _jobTitleController.text.trim(),
        supervisorName: _supervisorController.text.trim(),
        dateOfBirth: _dateOfBirth,
        address: _addressController.text.trim(),
        emergencyContactName: _emergencyNameController.text.trim(),
        emergencyContactPhone: _emergencyPhoneController.text.trim(),
        photoBytes: _photoBytes,
        photoName: _photoName,
        photoContentType: _photoName == null
            ? null
            : (_photoName!.toLowerCase().endsWith('.png')
                  ? 'image/png'
                  : 'image/jpeg'),
      );
      final refreshed = await widget.authService.getCurrentSession();
      if (!mounted) return;
      setState(() {
        _photoUrl = photoUrl ?? _photoUrl;
        _photoBytes = null;
        _photoName = null;
        _updatedSession = refreshed ?? widget.session;
        _savingProfile = false;
      });
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Director profile saved.')),
        );
    } on EmployeeProfileServiceException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _savingProfile = false;
        });
      }
    }
  }

  Future<void> _savePassword() async {
    if (!_passwordFormKey.currentState!.validate()) return;
    setState(() {
      _savingPassword = true;
      _passwordError = null;
    });
    try {
      final response = await ApiClient.instance.patch('/auth/password', {
        'currentPassword': _currentPasswordController.text,
        'newPassword': _newPasswordController.text,
        'confirmPassword': _confirmPasswordController.text,
      }, authenticated: true);
      final data = response['data'];
      if (data is! Map ||
          data['accessToken'] is! String ||
          data['refreshToken'] is! String) {
        throw const ApiException('The password change response was invalid.');
      }
      await ApiClient.instance.saveTokens(
        data['accessToken'] as String,
        data['refreshToken'] as String,
      );
      if (!mounted) return;
      _currentPasswordController.clear();
      _newPasswordController.clear();
      _confirmPasswordController.clear();
      setState(() => _savingPassword = false);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Password changed.')));
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _passwordError = error.message;
          _savingPassword = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        Navigator.of(context).pop(_updatedSession);
      },
      child: Scaffold(
        backgroundColor: AppColors.black,
        appBar: AppBar(
          title: const Text('Director Profile'),
          backgroundColor: AppColors.darkSurface,
          leading: IconButton(
            tooltip: 'Back',
            onPressed: () => Navigator.of(context).pop(_updatedSession),
            icon: const Icon(Icons.arrow_back),
          ),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : Form(
                key: _profileFormKey,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
                  children: [
                    Center(
                      child: Column(
                        children: [
                          _DirectorPhoto(
                            photoUrl: _photoBytes == null ? _photoUrl : null,
                            photoBytes: _photoBytes,
                          ),
                          const SizedBox(height: 8),
                          TextButton.icon(
                            key: const ValueKey('director-change-picture'),
                            onPressed: _savingProfile ? null : _pickPhoto,
                            icon: const Icon(Icons.photo_camera_outlined),
                            label: const Text('Change picture'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    _DirectorTextField(
                      key: const ValueKey('director-name-field'),
                      controller: _nameController,
                      label: 'Full Name',
                      icon: Icons.person_outline_rounded,
                      textCapitalization: TextCapitalization.words,
                      validator: (value) =>
                          value == null || value.trim().length < 2
                          ? 'Enter the Director name.'
                          : null,
                    ),
                    _DirectorTextField(
                      key: const ValueKey('director-email-field'),
                      controller: _emailController,
                      label: 'Email Address',
                      icon: Icons.email_outlined,
                      keyboardType: TextInputType.emailAddress,
                      validator: (value) =>
                          value != null &&
                              value.contains('@') &&
                              value.contains('.')
                          ? null
                          : 'Enter a valid email address.',
                    ),
                    _DirectorTextField(
                      controller: _employeeIdController,
                      label: 'Employee ID',
                      icon: Icons.badge_outlined,
                      validator: (value) {
                        final id = value?.trim() ?? '';
                        if (id.isEmpty) return null;
                        return RegExp(r'^[A-Za-z0-9-]{2,40}$').hasMatch(id)
                            ? null
                            : 'Use 2–40 letters, numbers, or hyphens.';
                      },
                    ),
                    _DirectorTextField(
                      key: const ValueKey('director-phone-field'),
                      controller: _phoneController,
                      label: 'Contact Number',
                      icon: Icons.phone_outlined,
                      keyboardType: TextInputType.phone,
                      validator: (value) {
                        final phone = value?.trim() ?? '';
                        return RegExp(r'^(\+92|0)?3\d{9}$').hasMatch(phone)
                            ? null
                            : 'Enter a valid Pakistani mobile number.';
                      },
                    ),
                    _DirectorTextField(
                      controller: _departmentController,
                      label: 'Department',
                      icon: Icons.apartment_outlined,
                      textCapitalization: TextCapitalization.words,
                    ),
                    _DirectorTextField(
                      controller: _jobTitleController,
                      label: 'Position',
                      icon: Icons.work_outline_rounded,
                      textCapitalization: TextCapitalization.words,
                    ),
                    _DirectorTextField(
                      controller: _supervisorController,
                      label: 'Supervisor',
                      icon: Icons.supervisor_account_outlined,
                      textCapitalization: TextCapitalization.words,
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(
                        Icons.calendar_month_outlined,
                        color: AppColors.primaryPurple,
                      ),
                      title: const Text(
                        'Date of Birth',
                        style: TextStyle(color: AppColors.white, fontSize: 13),
                      ),
                      subtitle: Text(
                        _formatDate(_dateOfBirth),
                        style: TextStyle(
                          color: AppColors.white.withValues(alpha: 0.58),
                          fontSize: 12,
                        ),
                      ),
                      trailing: const Icon(
                        Icons.chevron_right_rounded,
                        color: AppColors.white,
                      ),
                      onTap: _selectDateOfBirth,
                    ),
                    _DirectorTextField(
                      controller: _addressController,
                      label: 'Home Address',
                      icon: Icons.location_on_outlined,
                      textCapitalization: TextCapitalization.sentences,
                      maxLines: 2,
                    ),
                    _DirectorTextField(
                      controller: _emergencyNameController,
                      label: 'Emergency Contact Name',
                      icon: Icons.contact_emergency_outlined,
                      textCapitalization: TextCapitalization.words,
                    ),
                    _DirectorTextField(
                      controller: _emergencyPhoneController,
                      label: 'Emergency Contact Number',
                      icon: Icons.phone_in_talk_outlined,
                      keyboardType: TextInputType.phone,
                    ),
                    if (_error != null) ...[
                      Text(
                        _error!,
                        style: const TextStyle(
                          color: Color(0xFFFF7777),
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    FilledButton.icon(
                      key: const ValueKey('director-save-profile'),
                      onPressed: _savingProfile ? null : _saveProfile,
                      icon: _savingProfile
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.save_outlined),
                      label: Text(
                        _savingProfile ? 'Saving Profile' : 'Save Profile',
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primaryPurple,
                        foregroundColor: AppColors.white,
                        minimumSize: const Size.fromHeight(48),
                      ),
                    ),
                    const SizedBox(height: 28),
                    const Text(
                      'Change Password',
                      style: TextStyle(
                        color: AppColors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Enter the current password, then choose a new password of at least 12 characters.',
                      style: TextStyle(
                        color: AppColors.white.withValues(alpha: 0.58),
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Form(
                      key: _passwordFormKey,
                      child: Column(
                        children: [
                          _DirectorTextField(
                            key: const ValueKey('director-current-password'),
                            controller: _currentPasswordController,
                            label: 'Current Password',
                            icon: Icons.lock_outline_rounded,
                            obscureText: true,
                            validator: (value) =>
                                value == null || value.isEmpty
                                ? 'Enter the current password.'
                                : null,
                          ),
                          _DirectorTextField(
                            key: const ValueKey('director-new-password'),
                            controller: _newPasswordController,
                            label: 'New Password',
                            icon: Icons.lock_reset_rounded,
                            obscureText: true,
                            validator: (value) =>
                                value == null || value.length < 12
                                ? 'Use at least 12 characters.'
                                : null,
                          ),
                          _DirectorTextField(
                            key: const ValueKey('director-confirm-password'),
                            controller: _confirmPasswordController,
                            label: 'Confirm New Password',
                            icon: Icons.lock_person_outlined,
                            obscureText: true,
                            validator: (value) =>
                                value != _newPasswordController.text
                                ? 'Passwords do not match.'
                                : null,
                          ),
                        ],
                      ),
                    ),
                    if (_passwordError != null) ...[
                      Text(
                        _passwordError!,
                        style: const TextStyle(
                          color: Color(0xFFFF7777),
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    FilledButton.icon(
                      key: const ValueKey('director-save-password'),
                      onPressed: _savingPassword ? null : _savePassword,
                      icon: _savingPassword
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.password_rounded),
                      label: Text(
                        _savingPassword ? 'Changing Password' : 'Change Password',
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primaryPurple,
                        foregroundColor: AppColors.white,
                        minimumSize: const Size.fromHeight(48),
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

class _DirectorTextField extends StatelessWidget {
  const _DirectorTextField({
    super.key,
    required this.controller,
    required this.label,
    required this.icon,
    this.keyboardType,
    this.textCapitalization = TextCapitalization.none,
    this.maxLines = 1,
    this.obscureText = false,
    this.validator,
  });

  final TextEditingController controller;
  final String label;
  final IconData icon;
  final TextInputType? keyboardType;
  final TextCapitalization textCapitalization;
  final int maxLines;
  final bool obscureText;
  final FormFieldValidator<String>? validator;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      controller: controller,
      keyboardType: keyboardType,
      textCapitalization: textCapitalization,
      maxLines: obscureText ? 1 : maxLines,
      obscureText: obscureText,
      validator: validator,
      style: const TextStyle(color: AppColors.white, fontSize: 14),
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, color: AppColors.primaryPurple, size: 19),
        filled: true,
        fillColor: AppColors.black.withValues(alpha: 0.3),
        labelStyle: TextStyle(
          color: AppColors.white.withValues(alpha: 0.62),
          fontSize: 13,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(color: AppColors.white.withValues(alpha: 0.1)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: const BorderSide(color: AppColors.primaryPurple),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: const BorderSide(color: Color(0xFFFF7777)),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: const BorderSide(color: Color(0xFFFF7777)),
        ),
      ),
    ),
  );
}

class _DirectorPhoto extends StatelessWidget {
  const _DirectorPhoto({this.photoUrl, this.photoBytes});

  final String? photoUrl;
  final Uint8List? photoBytes;

  @override
  Widget build(BuildContext context) {
    final ImageProvider<Object>? image = photoBytes != null
        ? MemoryImage(photoBytes!)
        : (photoUrl != null &&
                  (photoUrl!.startsWith('http://') ||
                      photoUrl!.startsWith('https://'))
              ? NetworkImage(photoUrl!)
              : null);
    return CircleAvatar(
      radius: 46,
      backgroundColor: AppColors.primaryPurple,
      backgroundImage: image,
      child: image == null
          ? const Icon(Icons.person_outline_rounded, color: AppColors.white)
          : null,
    );
  }
}

String _formatDate(DateTime? date) {
  if (date == null) return 'Not provided';
  const months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  return '${date.day} ${months[date.month - 1]} ${date.year}';
}
