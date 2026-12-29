import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/constants/app_colors.dart';
import '../../auth/models/auth_session.dart';
import '../services/api_employee_profile_service.dart';
import '../services/employee_profile_service.dart';

class EmployeeProfileTab extends StatefulWidget {
  const EmployeeProfileTab({
    super.key,
    required this.session,
    this.service = const ApiEmployeeProfileService(),
    this.onSignOut,
  });

  final AuthSession session;
  final EmployeeProfileService service;
  final VoidCallback? onSignOut;

  @override
  State<EmployeeProfileTab> createState() => _EmployeeProfileTabState();
}

class _EmployeeProfileTabState extends State<EmployeeProfileTab> {
  late _ProfileDraft _profile;

  @override
  void initState() {
    super.initState();
    final user = widget.session.user;
    _profile = _ProfileDraft(
      fullName: user.displayName?.trim() ?? '',
      email: user.email,
      employeeId: user.employeeId ?? '',
      phoneNumber: user.profile.phoneNumber ?? '',
      department: user.profile.department ?? '',
      jobTitle: user.profile.jobTitle ?? '',
      supervisorName: user.profile.supervisorName ?? '',
      dateOfBirth: user.profile.dateOfBirth,
      address: user.profile.address ?? '',
      emergencyContactName: user.profile.emergencyContactName ?? '',
      emergencyContactPhone: user.profile.emergencyContactPhone ?? '',
      photoUrl: user.profile.photoUrl,
    );
    _loadPhoto();
  }

  Future<void> _loadPhoto() async {
    try {
      final url = await widget.service.currentPhotoUrl();
      if (!mounted || url == null || url.isEmpty) return;
      setState(() => _profile = _profile.withPhoto(url));
    } on EmployeeProfileServiceException {
      // Keep the picture already stored on this signed-in account.
    }
  }

  Future<void> _editProfile() async {
    final updated = await showModalBottomSheet<_ProfileDraft>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _ProfileEditorSheet(
        initialProfile: _profile,
        onSave: (updated) => widget.service.saveProfile(
          fullName: updated.fullName,
          email: updated.email,
          employeeId: updated.employeeId,
          phoneNumber: updated.phoneNumber,
          department: updated.department,
          jobTitle: updated.jobTitle,
          supervisorName: updated.supervisorName,
          dateOfBirth: updated.dateOfBirth,
          address: updated.address,
          emergencyContactName: updated.emergencyContactName,
          emergencyContactPhone: updated.emergencyContactPhone,
          photoBytes: updated.photoBytes,
          photoName: updated.photoName,
          photoContentType: updated.photoContentType,
        ),
      ),
    );
    if (!mounted || updated == null) return;
    setState(() => _profile = updated);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Text('Profile saved to your company account.')),
      );
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.session.user;
    final name = _profile.fullName.trim().isEmpty
        ? 'Name not provided'
        : _profile.fullName.trim();
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Profile',
                      style: TextStyle(
                        color: AppColors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  OutlinedButton.icon(
                    key: const ValueKey('profile-edit'),
                    onPressed: _editProfile,
                    icon: const Icon(Icons.edit_outlined, size: 17),
                    label: const Text('Edit Profile'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.white,
                      side: BorderSide(
                        color: AppColors.primaryPurple.withValues(alpha: 0.7),
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(13),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _ProfileCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        _ProfileAvatar(
                          photoUrl: _profile.photoUrl,
                          photoBytes: _profile.photoBytes,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name,
                                style: const TextStyle(
                                  color: AppColors.white,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Employee profile',
                                style: TextStyle(
                                  color: AppColors.white.withValues(
                                    alpha: 0.58,
                                  ),
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Divider(color: AppColors.white.withValues(alpha: 0.1)),
                    _ProfileInfoRow(
                      label: 'Employee ID',
                      value: _profile.employeeId.trim().isEmpty
                          ? (user.employeeId ?? user.id)
                          : _profile.employeeId,
                      icon: Icons.badge_outlined,
                    ),
                    _ProfileInfoRow(
                      label: 'Department',
                      value: _profile.department,
                      icon: Icons.apartment_outlined,
                    ),
                    _ProfileInfoRow(
                      label: 'Position',
                      value: _profile.jobTitle,
                      icon: Icons.work_outline_rounded,
                    ),
                    _ProfileInfoRow(
                      label: 'Contact',
                      value: _profile.phoneNumber,
                      icon: Icons.phone_outlined,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              _ProfileCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const _ProfileSectionTitle(
                      title: 'Personal Details',
                      icon: Icons.person_pin_circle_outlined,
                    ),
                    _ProfileInfoRow(
                      label: 'Date of Birth',
                      value: _formatDate(_profile.dateOfBirth),
                      icon: Icons.calendar_month_outlined,
                    ),
                    _ProfileInfoRow(
                      label: 'Age',
                      value: _ageLabel(_profile.dateOfBirth),
                      icon: Icons.cake_outlined,
                    ),
                    _ProfileInfoRow(
                      label: 'Address',
                      value: _profile.address,
                      icon: Icons.location_on_outlined,
                    ),
                    _ProfileInfoRow(
                      label: 'Emergency Contact',
                      value: _profile.emergencyContactName,
                      icon: Icons.contact_emergency_outlined,
                    ),
                    _ProfileInfoRow(
                      label: 'Emergency Phone',
                      value: _profile.emergencyContactPhone,
                      icon: Icons.phone_in_talk_outlined,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              _ProfileCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const _ProfileSectionTitle(
                      title: 'Account Details',
                      icon: Icons.manage_accounts_outlined,
                    ),
                    _ProfileInfoRow(
                      label: 'Email Address',
                      value: _profile.email,
                      icon: Icons.email_outlined,
                    ),
                    _ProfileInfoRow(
                      label: 'Access Role',
                      value: _roleLabel(user.role),
                      icon: Icons.verified_user_outlined,
                    ),
                    _ProfileInfoRow(
                      label: 'Supervisor',
                      value: _profile.supervisorName,
                      icon: Icons.supervisor_account_outlined,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (widget.onSignOut != null) ...[
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  key: const ValueKey('employee-profile-sign-out'),
                  onPressed: widget.onSignOut,
                  icon: const Icon(Icons.logout_rounded),
                  label: const Text('Sign out'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFFF8D8D),
                    side: const BorderSide(color: Color(0xFFFF8D8D)),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
              ],
              Text(
                'Name, employee ID, email, department, position, and contact details '
                'are saved to your account. Your access is managed by the Director.',
                style: TextStyle(
                  color: AppColors.white.withValues(alpha: 0.5),
                  fontSize: 11,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileEditorSheet extends StatefulWidget {
  const _ProfileEditorSheet({
    required this.initialProfile,
    required this.onSave,
  });

  final _ProfileDraft initialProfile;
  final Future<String?> Function(_ProfileDraft profile) onSave;

  @override
  State<_ProfileEditorSheet> createState() => _ProfileEditorSheetState();
}

class _ProfileEditorSheetState extends State<_ProfileEditorSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _emailController;
  late final TextEditingController _employeeIdController;
  late final TextEditingController _phoneController;
  late final TextEditingController _departmentController;
  late final TextEditingController _jobTitleController;
  late final TextEditingController _supervisorController;
  late final TextEditingController _addressController;
  late final TextEditingController _emergencyNameController;
  late final TextEditingController _emergencyPhoneController;
  late DateTime? _dateOfBirth;
  Uint8List? _photoBytes;
  String? _photoName;
  String? _error;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final profile = widget.initialProfile;
    _nameController = TextEditingController(text: profile.fullName);
    _emailController = TextEditingController(text: profile.email);
    _employeeIdController = TextEditingController(text: profile.employeeId);
    _phoneController = TextEditingController(text: profile.phoneNumber);
    _departmentController = TextEditingController(text: profile.department);
    _jobTitleController = TextEditingController(text: profile.jobTitle);
    _supervisorController = TextEditingController(text: profile.supervisorName);
    _addressController = TextEditingController(text: profile.address);
    _emergencyNameController = TextEditingController(
      text: profile.emergencyContactName,
    );
    _emergencyPhoneController = TextEditingController(
      text: profile.emergencyContactPhone,
    );
    _dateOfBirth = profile.dateOfBirth;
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
    super.dispose();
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

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final existingPhoto = widget.initialProfile.photoUrl?.trim();
    if (_photoBytes == null &&
        (existingPhoto == null || existingPhoto.isEmpty)) {
      setState(() => _error = 'A profile photo is required.');
      return;
    }
    final updated = _ProfileDraft(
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
      photoUrl: widget.initialProfile.photoUrl,
      photoBytes: _photoBytes,
      photoName: _photoName,
      photoContentType: _photoName?.toLowerCase().endsWith('.png') == true
          ? 'image/png'
          : 'image/jpeg',
    );
    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      final photoUrl = await widget.onSave(updated);
      if (mounted) {
        Navigator.of(context).pop(
          _ProfileDraft(
            fullName: updated.fullName,
            email: updated.email,
            employeeId: updated.employeeId,
            phoneNumber: updated.phoneNumber,
            department: updated.department,
            jobTitle: updated.jobTitle,
            supervisorName: updated.supervisorName,
            dateOfBirth: updated.dateOfBirth,
            address: updated.address,
            emergencyContactName: updated.emergencyContactName,
            emergencyContactPhone: updated.emergencyContactPhone,
            photoUrl: photoUrl ?? updated.photoUrl,
          ),
        );
      }
    } on EmployeeProfileServiceException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Container(
          height: MediaQuery.sizeOf(context).height * 0.9,
          decoration: const BoxDecoration(
            color: AppColors.darkSurface,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Form(
            key: _formKey,
            child: Column(
              children: [
                Expanded(
                  child: ListView(
                    key: const ValueKey('profile-editor-list'),
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
                    children: [
                      Center(
                        child: Container(
                          width: 38,
                          height: 4,
                          decoration: BoxDecoration(
                            color: Colors.white24,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Edit Profile',
                        style: TextStyle(
                          color: AppColors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        'Update your employee details, contact information, and emergency contact.',
                        style: TextStyle(
                          color: AppColors.white.withValues(alpha: 0.58),
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Center(
                        child: Column(
                          children: [
                            _ProfileAvatar(
                              photoUrl: _photoBytes == null
                                  ? widget.initialProfile.photoUrl
                                  : null,
                              photoBytes: _photoBytes,
                              size: 84,
                            ),
                            const SizedBox(height: 8),
                            TextButton.icon(
                              onPressed: _isSaving ? null : _pickPhoto,
                              icon: const Icon(Icons.photo_camera_outlined),
                              label: const Text('Change picture'),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      _ProfileTextField(
                        key: const ValueKey('profile-name-field'),
                        controller: _nameController,
                        label: 'Employee Name',
                        icon: Icons.person_outline_rounded,
                        textCapitalization: TextCapitalization.words,
                        validator: (value) =>
                            value == null || value.trim().isEmpty
                            ? 'Enter your name.'
                            : null,
                      ),
                      _ProfileTextField(
                        key: const ValueKey('profile-email-field'),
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
                      _ProfileTextField(
                        key: const ValueKey('profile-employee-id-field'),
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
                      _ProfileTextField(
                        key: const ValueKey('profile-department-field'),
                        controller: _departmentController,
                        label: 'Department',
                        icon: Icons.apartment_outlined,
                        textCapitalization: TextCapitalization.words,
                      ),
                      _ProfileTextField(
                        key: const ValueKey('profile-position-field'),
                        controller: _jobTitleController,
                        label: 'Position',
                        icon: Icons.work_outline_rounded,
                        textCapitalization: TextCapitalization.words,
                      ),
                      _ProfileTextField(
                        controller: _supervisorController,
                        label: 'Supervisor',
                        icon: Icons.supervisor_account_outlined,
                        textCapitalization: TextCapitalization.words,
                      ),
                      _ProfileTextField(
                        key: const ValueKey('profile-phone-field'),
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
                      const SizedBox(height: 4),
                      Material(
                        color: Colors.transparent,
                        child: ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(
                            Icons.calendar_month_outlined,
                            color: AppColors.primaryPurple,
                          ),
                          title: const Text(
                            'Date of Birth',
                            style: TextStyle(
                              color: AppColors.white,
                              fontSize: 13,
                            ),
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
                      ),
                      _ProfileTextField(
                        key: const ValueKey('profile-address-field'),
                        controller: _addressController,
                        label: 'Home Address',
                        icon: Icons.location_on_outlined,
                        textCapitalization: TextCapitalization.sentences,
                        maxLines: 2,
                      ),
                      _ProfileTextField(
                        key: const ValueKey('profile-emergency-name-field'),
                        controller: _emergencyNameController,
                        label: 'Emergency Contact Name',
                        icon: Icons.contact_emergency_outlined,
                        textCapitalization: TextCapitalization.words,
                      ),
                      _ProfileTextField(
                        key: const ValueKey('profile-emergency-phone-field'),
                        controller: _emergencyPhoneController,
                        label: 'Emergency Contact Number',
                        icon: Icons.phone_in_talk_outlined,
                        keyboardType: TextInputType.phone,
                      ),
                      const SizedBox(height: 12),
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
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                  child: FilledButton.icon(
                    key: const ValueKey('profile-save'),
                    onPressed: _isSaving ? null : _save,
                    icon: _isSaving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.save_outlined),
                    label: Text(_isSaving ? 'Saving Profile' : 'Save Profile'),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primaryPurple,
                      foregroundColor: AppColors.white,
                      minimumSize: const Size.fromHeight(48),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(13),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProfileTextField extends StatelessWidget {
  const _ProfileTextField({
    super.key,
    required this.controller,
    required this.label,
    required this.icon,
    this.keyboardType,
    this.textCapitalization = TextCapitalization.none,
    this.maxLines = 1,
    this.validator,
  });

  final TextEditingController controller;
  final String label;
  final IconData icon;
  final TextInputType? keyboardType;
  final TextCapitalization textCapitalization;
  final int maxLines;
  final FormFieldValidator<String>? validator;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      controller: controller,
      keyboardType: keyboardType,
      textCapitalization: textCapitalization,
      maxLines: maxLines,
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

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(17),
    decoration: BoxDecoration(
      color: AppColors.darkSurface.withValues(alpha: 0.96),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: AppColors.white.withValues(alpha: 0.09)),
      boxShadow: [
        BoxShadow(
          color: AppColors.black.withValues(alpha: 0.16),
          blurRadius: 16,
          offset: const Offset(0, 7),
        ),
      ],
    ),
    child: child,
  );
}

class _ProfileSectionTitle extends StatelessWidget {
  const _ProfileSectionTitle({required this.title, required this.icon});

  final String title;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      children: [
        Icon(icon, color: AppColors.primaryPurple, size: 19),
        const SizedBox(width: 9),
        Text(
          title,
          style: const TextStyle(
            color: AppColors.white,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    ),
  );
}

class _ProfileInfoRow extends StatelessWidget {
  const _ProfileInfoRow({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String? value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final text = value?.trim().isNotEmpty == true
        ? value!.trim()
        : 'Not provided';
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: AppColors.primaryPurple),
          const SizedBox(width: 9),
          SizedBox(
            width: 118,
            child: Text(
              label,
              style: TextStyle(
                color: AppColors.white.withValues(alpha: 0.56),
                fontSize: 11,
              ),
            ),
          ),
          Expanded(
            child: Text(
              text,
              textAlign: TextAlign.end,
              style: const TextStyle(
                color: AppColors.white,
                fontSize: 12,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfileAvatar extends StatelessWidget {
  const _ProfileAvatar({this.photoUrl, this.photoBytes, this.size = 58});

  final String? photoUrl;
  final Uint8List? photoBytes;
  final double size;

  @override
  Widget build(BuildContext context) {
    final ImageProvider<Object>? image = photoBytes != null
        ? MemoryImage(photoBytes!)
        : (photoUrl != null &&
                  (photoUrl!.startsWith('http://') ||
                      photoUrl!.startsWith('https://'))
              ? NetworkImage(photoUrl!)
              : null);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppColors.primaryPurple.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(size * 0.31),
        image: image == null
            ? null
            : DecorationImage(image: image, fit: BoxFit.cover),
      ),
      clipBehavior: Clip.antiAlias,
      child: image == null
          ? Icon(
              Icons.person_outline_rounded,
              color: AppColors.primaryPurple,
              size: size * 0.55,
            )
          : null,
    );
  }
}

class _ProfileDraft {
  const _ProfileDraft({
    required this.fullName,
    required this.email,
    required this.employeeId,
    required this.phoneNumber,
    required this.department,
    required this.jobTitle,
    required this.supervisorName,
    required this.dateOfBirth,
    required this.address,
    required this.emergencyContactName,
    required this.emergencyContactPhone,
    this.photoUrl,
    this.photoBytes,
    this.photoName,
    this.photoContentType,
  });

  final String fullName;
  final String email;
  final String employeeId;
  final String phoneNumber;
  final String department;
  final String jobTitle;
  final String supervisorName;
  final DateTime? dateOfBirth;
  final String address;
  final String emergencyContactName;
  final String emergencyContactPhone;
  final String? photoUrl;
  final Uint8List? photoBytes;
  final String? photoName;
  final String? photoContentType;

  _ProfileDraft withPhoto(String? photoUrl) => _ProfileDraft(
    fullName: fullName,
    email: email,
    employeeId: employeeId,
    phoneNumber: phoneNumber,
    department: department,
    jobTitle: jobTitle,
    supervisorName: supervisorName,
    dateOfBirth: dateOfBirth,
    address: address,
    emergencyContactName: emergencyContactName,
    emergencyContactPhone: emergencyContactPhone,
    photoUrl: photoUrl,
    photoBytes: photoBytes,
    photoName: photoName,
    photoContentType: photoContentType,
  );
}

String _roleLabel(UserRole role) => role.roleLabel;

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

String _ageLabel(DateTime? date) {
  if (date == null) return 'Not provided';
  final now = DateTime.now();
  var years = now.year - date.year;
  if (now.month < date.month ||
      (now.month == date.month && now.day < date.day)) {
    years--;
  }
  return '$years years';
}
