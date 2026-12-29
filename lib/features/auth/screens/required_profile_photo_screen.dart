import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/widgets/profile_avatar.dart';
import '../../dashboard/services/api_employee_profile_service.dart';
import '../../dashboard/services/employee_profile_service.dart';
import '../models/auth_session.dart';
import '../services/api_auth_service.dart';
import '../services/auth_service.dart';

class RequiredProfilePhotoScreen extends StatefulWidget {
  const RequiredProfilePhotoScreen({
    super.key,
    required this.session,
    this.authService = const ApiAuthService(),
    this.profileService = const ApiEmployeeProfileService(),
  });

  final AuthSession session;
  final AuthService authService;
  final EmployeeProfileService profileService;

  @override
  State<RequiredProfilePhotoScreen> createState() =>
      _RequiredProfilePhotoScreenState();
}

class _RequiredProfilePhotoScreenState
    extends State<RequiredProfilePhotoScreen> {
  Uint8List? _photoBytes;
  String? _photoName;
  bool _saving = false;
  String? _error;

  Future<void> _pickPhoto() async {
    final image = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      imageQuality: 70,
    );
    if (!mounted || image == null) return;
    final bytes = await image.readAsBytes();
    setState(() {
      _photoBytes = bytes;
      _photoName = image.name;
      _error = null;
    });
  }

  Future<void> _save() async {
    if (_photoBytes == null || _photoName == null) {
      setState(() => _error = 'A profile photo is required.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final response = await ApiClient.instance.get('/auth/me');
      final data = response['data'];
      if (data is! Map) {
        throw const EmployeeProfileServiceException(
          'The account details could not be loaded.',
        );
      }
      final profile = data['profile'] is Map
          ? Map<String, dynamic>.from(data['profile'] as Map)
          : const <String, dynamic>{};
      final dateOfBirth = profile['dateOfBirth'];
      final savedUrl = await widget.profileService.saveProfile(
        fullName:
            '${data['fullName'] ?? widget.session.user.displayName ?? ''}',
        email: '${data['email'] ?? widget.session.user.email}',
        employeeId:
            '${data['employeeId'] ?? widget.session.user.employeeId ?? ''}',
        phoneNumber:
            '${data['phone'] ?? widget.session.user.profile.phoneNumber ?? ''}',
        department: '${profile['department'] ?? ''}',
        jobTitle: '${profile['jobTitle'] ?? ''}',
        supervisorName: '${profile['supervisorName'] ?? ''}',
        dateOfBirth: dateOfBirth is String
            ? DateTime.tryParse(dateOfBirth)
            : null,
        address: '${profile['address'] ?? ''}',
        emergencyContactName: '${profile['emergencyContactName'] ?? ''}',
        emergencyContactPhone: '${profile['emergencyContactPhone'] ?? ''}',
        photoBytes: _photoBytes,
        photoName: _photoName,
        photoContentType: _photoName!.toLowerCase().endsWith('.png')
            ? 'image/png'
            : 'image/jpeg',
      );
      final refreshed = await widget.authService.getCurrentSession();
      if (!mounted) return;
      final session = refreshed?.user.hasProfilePhoto == true
          ? refreshed!
          : widget.session.copyWith(
              user: widget.session.user.copyWith(
                profile: widget.session.user.profile.copyWith(
                  photoUrl: savedUrl,
                ),
              ),
            );
      Navigator.of(context).pushReplacementNamed(
        AppRoutes.dashboardForRole(session.user.role),
        arguments: session,
      );
    } on EmployeeProfileServiceException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: AppColors.black,
        appBar: AppBar(
          title: const Text('Profile photo'),
          backgroundColor: AppColors.darkSurface,
        ),
        body: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const SizedBox(height: 24),
              if (_photoBytes != null)
                CircleAvatar(
                  radius: 56,
                  backgroundImage: MemoryImage(_photoBytes!),
                )
              else
                const ProfileAvatar(radius: 56),
              const SizedBox(height: 20),
              const Text(
                'A profile photo is required for every person.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppColors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Add your photo to continue. It will appear at the top after you sign in.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppColors.white.withValues(alpha: 0.68),
                ),
              ),
              const SizedBox(height: 24),
              OutlinedButton.icon(
                onPressed: _saving ? null : _pickPhoto,
                icon: const Icon(Icons.photo_camera_outlined),
                label: Text(_photoName ?? 'Choose profile photo'),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: const TextStyle(color: Color(0xFFE47777))),
              ],
              const Spacer(),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _saving ? null : _save,
                  child: Text(_saving ? 'Saving…' : 'Save photo and continue'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
