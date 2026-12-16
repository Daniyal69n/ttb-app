import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/widgets/ttb_logo.dart';
import '../models/auth_session.dart';
import '../models/employee_registration_profile.dart';
import '../services/registration_service.dart';
import '../services/unconfigured_registration_service.dart';
import '../utils/password_policy.dart';
import '../widgets/auth_password_field.dart';
import '../widgets/auth_submit_button.dart';
import '../widgets/auth_text_field.dart';
import '../widgets/pakistani_cnic_input_formatter.dart';
import '../widgets/password_requirements_checklist.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({
    super.key,
    this.registrationService = const UnconfiguredRegistrationService(),
  });

  final RegistrationService registrationService;

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  static final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
  static final _pakistaniMobilePattern = RegExp(
    r'^(?:03\d{9}|\+?923\d{9}|00923\d{9})$',
  );
  static final _cnicNonDigits = RegExp(r'[^0-9]');

  final _formKey = GlobalKey<FormState>();
  final _fullNameController = TextEditingController();
  final _emailController = TextEditingController();
  final _phoneController = TextEditingController();
  final _cnicController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _confirmPasswordFieldKey = GlobalKey<FormFieldState<String>>();
  final _fullNameFocusNode = FocusNode();
  final _emailFocusNode = FocusNode();
  final _phoneFocusNode = FocusNode();
  final _cnicFocusNode = FocusNode();
  final _passwordFocusNode = FocusNode();
  final _confirmPasswordFocusNode = FocusNode();

  bool _isLoading = false;
  String? _feedbackMessage;
  bool _feedbackIsSuccess = false;
  Uint8List? _photoBytes;
  String? _photoName;

  @override
  void initState() {
    super.initState();
    _passwordController.addListener(_onPasswordChanged);
  }

  @override
  void dispose() {
    _passwordController.removeListener(_onPasswordChanged);
    _fullNameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _cnicController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _fullNameFocusNode.dispose();
    _emailFocusNode.dispose();
    _phoneFocusNode.dispose();
    _cnicFocusNode.dispose();
    _passwordFocusNode.dispose();
    _confirmPasswordFocusNode.dispose();
    super.dispose();
  }

  String? _validateFullName(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Enter your full name.';
    }
    return null;
  }

  String? _validateEmail(String? value) {
    final email = value?.trim() ?? '';
    if (email.isEmpty) return 'Enter your email address.';
    if (!_emailPattern.hasMatch(email)) {
      return 'Enter a valid email address.';
    }
    return null;
  }

  String? _validatePhone(String? value) {
    final phone = (value ?? '').replaceAll(RegExp(r'[\s()-]'), '');
    if (phone.isEmpty) return 'Enter your phone number.';
    if (!_pakistaniMobilePattern.hasMatch(phone)) {
      return 'Enter a valid Pakistani mobile number.';
    }
    return null;
  }

  String? _validateCnic(String? value) {
    final digits = (value ?? '').replaceAll(_cnicNonDigits, '');
    if (digits.isEmpty) return 'Enter your CNIC number.';
    if (digits.length != 13) {
      return 'CNIC must contain exactly 13 digits.';
    }
    return null;
  }

  String? _validatePassword(String? value) {
    return PasswordPolicy.validateRegistration(value);
  }

  String? _validateConfirmPassword(String? value) {
    if (value == null || value.isEmpty) {
      return 'Confirm your password.';
    }
    if (value != _passwordController.text) {
      return 'Passwords do not match.';
    }
    return null;
  }

  void _onPasswordChanged() {
    if (!mounted) return;
    setState(() {});
    if (_confirmPasswordController.text.isNotEmpty && !_isLoading) {
      _confirmPasswordFieldKey.currentState?.validate();
    }
  }

  String _normalizePhoneNumber(String phone) {
    final compact = phone.replaceAll(RegExp(r'[\s()-]'), '');
    if (compact.startsWith('0092')) {
      return '+92${compact.substring(4)}';
    }
    if (compact.startsWith('+92')) return compact;
    if (compact.startsWith('92')) return '+$compact';
    return '+92${compact.substring(1)}';
  }

  String _registrationErrorMessage(RegistrationException error) {
    return switch (error.code) {
      RegistrationErrorCode.notConfigured => error.message,
      RegistrationErrorCode.emailAlreadyRegistered =>
        'An account with this email address is already registered.',
      RegistrationErrorCode.phoneAlreadyRegistered =>
        'An account with this phone number is already registered.',
      RegistrationErrorCode.cnicAlreadyRegistered =>
        'An account with this CNIC is already registered.',
      RegistrationErrorCode.unknown =>
        error.message.trim().isNotEmpty
            ? error.message
            : 'Registration could not be completed. Please try again.',
    };
  }

  Future<void> _register() async {
    if (_isLoading) return;
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) return;
    if (_photoBytes == null) {
      setState(() {
        _feedbackIsSuccess = false;
        _feedbackMessage = 'Add a profile photo before creating the account.';
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _feedbackMessage = null;
      _feedbackIsSuccess = false;
    });

    try {
      final result = await widget.registrationService.registerEmployee(
        profile: EmployeeRegistrationProfile(
          fullName: _fullNameController.text.trim(),
          email: _emailController.text.trim(),
          phoneNumber: _normalizePhoneNumber(_phoneController.text),
          cnicDigits: _cnicController.text.replaceAll(_cnicNonDigits, ''),
          role: UserRole.employee,
        ),
        password: _passwordController.text,
        photoBytes: _photoBytes,
        photoName: _photoName,
        photoContentType: _photoName?.toLowerCase().endsWith('.png') == true
            ? 'image/png'
            : 'image/jpeg',
      );
      if (!mounted) return;

      setState(() {
        _feedbackIsSuccess = true;
        _feedbackMessage = result.approvalRequestId == null
            ? result.emailVerificationRequired
                  ? 'Registration submitted. Check your email to verify your account.'
                  : 'Registration submitted and pending approval.'
            : 'Account registration submitted and awaiting approval. Request ID: '
                  '${result.approvalRequestId}.';
      });
      _passwordController.clear();
      _confirmPasswordController.clear();
    } on RegistrationException catch (error) {
      if (mounted) {
        setState(() {
          _feedbackMessage = _registrationErrorMessage(error);
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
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
    setState(() {
      _photoBytes = bytes;
      _photoName = image.name;
      _feedbackMessage = null;
    });
  }

  void _returnToLogin() {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    } else {
      navigator.pushReplacementNamed(AppRoutes.login);
    }
  }

  @override
  Widget build(BuildContext context) {
    final password = _passwordController.text;
    final showPasswordRequirements =
        password.isNotEmpty && !PasswordPolicy.evaluate(password).allSatisfied;

    return Scaffold(
      resizeToAvoidBottomInset: true,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  AppColors.black,
                  Color(0xFF100B15),
                  Color(0xFF21102D),
                  AppColors.deepPurple,
                ],
                stops: [0, 0.43, 0.78, 1],
              ),
            ),
          ),
          const _RegistrationGlow(),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final contentHeight = constraints.maxHeight > 44
                    ? constraints.maxHeight - 44
                    : 0.0;
                return SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 22,
                    ),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: contentHeight),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 440),
                          child: SizedBox(
                            width: double.infinity,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                const _RegistrationHeader(),
                                const SizedBox(height: 28),
                                const _RegistrationApprovalNotice(),
                                const SizedBox(height: 18),
                                AutofillGroup(
                                  child: Form(
                                    key: _formKey,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        AuthTextField(
                                          key: const ValueKey(
                                            'registration-full-name',
                                          ),
                                          controller: _fullNameController,
                                          focusNode: _fullNameFocusNode,
                                          label: 'Full Name',
                                          hint: 'Enter your full name',
                                          prefixIcon:
                                              Icons.person_outline_rounded,
                                          keyboardType: TextInputType.name,
                                          textCapitalization:
                                              TextCapitalization.words,
                                          textInputAction: TextInputAction.next,
                                          autofillHints: const [
                                            AutofillHints.name,
                                          ],
                                          validator: _validateFullName,
                                          onFieldSubmitted: (_) =>
                                              _emailFocusNode.requestFocus(),
                                        ),
                                        const SizedBox(height: 15),
                                        AuthTextField(
                                          key: const ValueKey(
                                            'registration-email',
                                          ),
                                          controller: _emailController,
                                          focusNode: _emailFocusNode,
                                          label: 'Email Address',
                                          hint: 'Enter your email address',
                                          prefixIcon: Icons.email_outlined,
                                          keyboardType:
                                              TextInputType.emailAddress,
                                          textInputAction: TextInputAction.next,
                                          autofillHints: const [
                                            AutofillHints.email,
                                          ],
                                          validator: _validateEmail,
                                          onFieldSubmitted: (_) =>
                                              _phoneFocusNode.requestFocus(),
                                        ),
                                        const SizedBox(height: 15),
                                        AuthTextField(
                                          key: const ValueKey(
                                            'registration-phone',
                                          ),
                                          controller: _phoneController,
                                          focusNode: _phoneFocusNode,
                                          label: 'Phone Number',
                                          hint: '03XX XXXXXXX',
                                          prefixIcon: Icons.phone_rounded,
                                          keyboardType: TextInputType.phone,
                                          textInputAction: TextInputAction.next,
                                          autofillHints: const [
                                            AutofillHints.telephoneNumber,
                                          ],
                                          inputFormatters: [
                                            FilteringTextInputFormatter.allow(
                                              RegExp(r'[0-9+\s-]'),
                                            ),
                                          ],
                                          validator: _validatePhone,
                                          onFieldSubmitted: (_) =>
                                              _cnicFocusNode.requestFocus(),
                                        ),
                                        const SizedBox(height: 15),
                                        AuthTextField(
                                          key: const ValueKey(
                                            'registration-cnic',
                                          ),
                                          controller: _cnicController,
                                          focusNode: _cnicFocusNode,
                                          label: 'CNIC Number',
                                          hint: 'XXXXX-XXXXXXX-X',
                                          prefixIcon: Icons.badge_outlined,
                                          keyboardType: TextInputType.number,
                                          textInputAction: TextInputAction.next,
                                          inputFormatters: [
                                            PakistaniCnicInputFormatter(),
                                          ],
                                          validator: _validateCnic,
                                          onFieldSubmitted: (_) =>
                                              _passwordFocusNode.requestFocus(),
                                        ),
                                        const SizedBox(height: 15),
                                        FormField<Uint8List>(
                                          validator: (_) => _photoBytes == null
                                              ? 'A profile photo is required.'
                                              : null,
                                          builder: (state) => Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            children: [
                                              if (_photoBytes != null)
                                                Align(
                                                  child: CircleAvatar(
                                                    radius: 42,
                                                    backgroundImage: MemoryImage(
                                                      _photoBytes!,
                                                    ),
                                                  ),
                                                ),
                                              const SizedBox(height: 10),
                                              OutlinedButton.icon(
                                                onPressed: _isLoading
                                                    ? null
                                                    : _pickPhoto,
                                                icon: const Icon(
                                                  Icons.photo_camera_outlined,
                                                ),
                                                label: Text(
                                                  _photoName ??
                                                      'Add profile photo (required)',
                                                ),
                                              ),
                                              if (state.hasError)
                                                Padding(
                                                  padding: const EdgeInsets.only(
                                                    top: 6,
                                                    left: 12,
                                                  ),
                                                  child: Text(
                                                    state.errorText!,
                                                    style: const TextStyle(
                                                      color: Color(0xFFFF8A80),
                                                      fontSize: 12,
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(height: 15),
                                        AuthPasswordField(
                                          key: const ValueKey(
                                            'registration-password',
                                          ),
                                          controller: _passwordController,
                                          focusNode: _passwordFocusNode,
                                          label: 'Create Password',
                                          hint: 'Create a secure password',
                                          textInputAction: TextInputAction.next,
                                          autofillHints: const [
                                            AutofillHints.newPassword,
                                          ],
                                          validator: _validatePassword,
                                          onFieldSubmitted: (_) =>
                                              _confirmPasswordFocusNode
                                                  .requestFocus(),
                                        ),
                                        AnimatedSwitcher(
                                          duration: const Duration(
                                            milliseconds: 180,
                                          ),
                                          switchInCurve: Curves.easeOut,
                                          switchOutCurve: Curves.easeIn,
                                          transitionBuilder:
                                              (child, animation) =>
                                                  SizeTransition(
                                                    sizeFactor: animation,
                                                    alignment:
                                                        Alignment.topCenter,
                                                    child: FadeTransition(
                                                      opacity: animation,
                                                      child: child,
                                                    ),
                                                  ),
                                          child: showPasswordRequirements
                                              ? PasswordRequirementsChecklist(
                                                  key: const ValueKey(
                                                    'password-rules-visible',
                                                  ),
                                                  password: password,
                                                )
                                              : const SizedBox.shrink(
                                                  key: ValueKey(
                                                    'password-rules-hidden',
                                                  ),
                                                ),
                                        ),
                                        const SizedBox(height: 15),
                                        AuthPasswordField(
                                          key: const ValueKey(
                                            'registration-confirm-password',
                                          ),
                                          formFieldKey:
                                              _confirmPasswordFieldKey,
                                          controller:
                                              _confirmPasswordController,
                                          focusNode: _confirmPasswordFocusNode,
                                          label: 'Confirm Password',
                                          hint: 'Re-enter your password',
                                          textInputAction: TextInputAction.done,
                                          autovalidateMode: AutovalidateMode
                                              .onUserInteraction,
                                          autofillHints: const [
                                            AutofillHints.newPassword,
                                          ],
                                          validator: _validateConfirmPassword,
                                          onFieldSubmitted: (_) => _register(),
                                          visibilityLabel: 'confirm password',
                                        ),
                                        const SizedBox(height: 20),
                                        AuthSubmitButton(
                                          label: 'Create Account',
                                          isLoading: _isLoading,
                                          onPressed: _register,
                                        ),
                                        if (_feedbackMessage != null) ...[
                                          const SizedBox(height: 14),
                                          Text(
                                            _feedbackMessage!,
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              color: _feedbackIsSuccess
                                                  ? const Color(0xFF8FE3A0)
                                                  : Colors.redAccent,
                                              fontSize: 13,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 18),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        'Already have an account?',
                                        textAlign: TextAlign.end,
                                        style: TextStyle(
                                          color: AppColors.white.withValues(
                                            alpha: 0.72,
                                          ),
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                    TextButton(
                                      onPressed: _returnToLogin,
                                      style: TextButton.styleFrom(
                                        foregroundColor:
                                            AppColors.primaryPurple,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                        ),
                                        minimumSize: const Size(48, 40),
                                      ),
                                      child: const Text(
                                        'Sign In',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _RegistrationApprovalNotice extends StatelessWidget {
  const _RegistrationApprovalNotice();

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: const Color(0xFF30213C),
      borderRadius: BorderRadius.circular(10),
    ),
    child: const Text(
      'Employee accounts are reviewed before access. Operations administrator accounts are created by the CEO.',
      style: TextStyle(color: AppColors.white, fontSize: 11),
    ),
  );
}

class _RegistrationHeader extends StatelessWidget {
  const _RegistrationHeader();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const TtbLogo(height: 76),
        const SizedBox(height: 14),
        const Text(
          'TTB OpsDesk',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: AppColors.white,
            fontSize: 21,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.2,
          ),
        ),
        const SizedBox(height: 20),
        const Text(
          'Create Your Account',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: AppColors.white,
            fontSize: 27,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.1,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Register to access your employee workspace.',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: AppColors.white.withValues(alpha: 0.68),
            fontSize: 14,
            height: 1.45,
          ),
        ),
      ],
    );
  }
}

class _RegistrationGlow extends StatelessWidget {
  const _RegistrationGlow();

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: const Alignment(1.1, -0.75),
      child: IgnorePointer(
        child: Container(
          width: 230,
          height: 230,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: AppColors.primaryPurple.withValues(alpha: 0.12),
                blurRadius: 100,
                spreadRadius: 24,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
