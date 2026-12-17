import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';

class AdminAccountCreationScreen extends StatefulWidget {
  const AdminAccountCreationScreen({super.key});

  @override
  State<AdminAccountCreationScreen> createState() =>
      _AdminAccountCreationScreenState();
}

class _AdminAccountCreationScreenState extends State<AdminAccountCreationScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _cnic = TextEditingController();
  final _password = TextEditingController();
  String _role = 'GM Admin';
  Uint8List? _photoBytes;
  String? _photoName;
  bool _saving = false;
  String? _message;
  bool _success = false;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    _cnic.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (!_formKey.currentState!.validate()) return;
    if (_photoBytes == null || _photoName == null) {
      setState(() {
        _success = false;
        _message = 'A profile photo is required.';
      });
      return;
    }
    setState(() {
      _saving = true;
      _message = null;
    });
    final phone = _phone.text.replaceAll(RegExp(r'[\s()-]'), '');
    final normalizedPhone = phone.startsWith('03')
        ? '+92${phone.substring(1)}'
        : phone;
    try {
      await ApiClient.instance.post(
        '/auth/users/admins',
        {
          'fullName': _name.text.trim(),
          'email': _email.text.trim(),
          'phone': normalizedPhone,
          'cnic': _cnic.text.replaceAll(RegExp(r'\D'), ''),
          'password': _password.text,
          'role': _role,
          'photo': {
            'fileName': _photoName,
            'contentType': _photoName!.toLowerCase().endsWith('.png')
                ? 'image/png'
                : 'image/jpeg',
            'dataBase64': base64Encode(_photoBytes!),
          },
        },
        authenticated: true,
      );
      if (!mounted) return;
      setState(() {
        _success = true;
        _message =
            '${_role == 'GM Admin' ? 'Level 3' : 'Level 2'} account created. Its first device needs Level 4 approval.';
        _name.clear();
        _email.clear();
        _phone.clear();
        _cnic.clear();
        _password.clear();
        _photoBytes = null;
        _photoName = null;
      });
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _success = false;
          _message = error.message;
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.black,
    appBar: AppBar(
      title: const Text('Create Operations Account'),
      backgroundColor: AppColors.darkSurface,
    ),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'Create a Level 3 or Level 2 account. A profile photo is required for every person.',
            style: TextStyle(color: AppColors.white),
          ),
          const SizedBox(height: 18),
          DropdownButtonFormField<String>(
            initialValue: _role,
            decoration: const InputDecoration(labelText: 'Role'),
            items: const [
              DropdownMenuItem(value: 'GM Admin', child: Text('Level 3')),
              DropdownMenuItem(
                value: 'Tentative Sheet Admin',
                child: Text('Level 2 · Tentative'),
              ),
              DropdownMenuItem(
                value: 'Store Keeper',
                child: Text('Level 2 · Store'),
              ),
            ],
            onChanged: _saving ? null : (value) => setState(() => _role = value!),
          ),
          const SizedBox(height: 14),
          Form(
            key: _formKey,
            child: Column(
              children: [
                _field(_name, 'Full name', validator: (value) => (value?.trim().length ?? 0) < 2 ? 'Enter a name.' : null),
                _field(_email, 'Email', keyboardType: TextInputType.emailAddress, validator: (value) => value != null && value.contains('@') ? null : 'Enter a valid email.'),
                _field(_phone, 'Pakistani mobile number', keyboardType: TextInputType.phone, validator: (value) => value != null && RegExp(r'^(03\d{9}|\+?923\d{9})$').hasMatch(value.replaceAll(RegExp(r'[\s()-]'), '')) ? null : 'Enter a valid mobile number.'),
                _field(_cnic, 'CNIC', keyboardType: TextInputType.number, validator: (value) => value != null && value.replaceAll(RegExp(r'\D'), '').length == 13 ? null : 'Enter 13 CNIC digits.'),
                _field(_password, 'Temporary password (12+ characters)', obscure: true, validator: (value) => (value?.length ?? 0) >= 12 ? null : 'Use at least 12 characters.'),
                const SizedBox(height: 4),
                FormField<Uint8List>(
                  validator: (_) => _photoBytes == null ? 'A profile photo is required.' : null,
                  builder: (state) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_photoBytes != null)
                        Align(
                          child: CircleAvatar(
                            radius: 36,
                            backgroundImage: MemoryImage(_photoBytes!),
                          ),
                        ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: _saving ? null : _pickPhoto,
                        icon: const Icon(Icons.photo_camera_outlined),
                        label: Text(_photoName ?? 'Add profile photo (required)'),
                      ),
                      if (state.hasError)
                        Padding(
                          padding: const EdgeInsets.only(top: 6, left: 12),
                          child: Text(
                            state.errorText!,
                            style: const TextStyle(color: Colors.redAccent, fontSize: 12),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (_message != null) ...[
            const SizedBox(height: 14),
            Text(
              _message!,
              style: TextStyle(color: _success ? Colors.greenAccent : Colors.redAccent),
            ),
          ],
          const SizedBox(height: 18),
          FilledButton(
            onPressed: _saving ? null : _create,
            child: _saving
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Create account'),
          ),
        ],
      ),
    ),
  );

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
      _message = null;
    });
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    TextInputType? keyboardType,
    bool obscure = false,
    String? Function(String?)? validator,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      controller: controller,
      keyboardType: keyboardType,
      obscureText: obscure,
      validator: validator,
      decoration: InputDecoration(labelText: label),
    ),
  );
}
