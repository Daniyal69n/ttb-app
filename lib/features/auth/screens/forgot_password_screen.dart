import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/widgets/ttb_logo.dart';
import '../services/auth_service.dart';
import '../services/unconfigured_auth_service.dart';
import '../widgets/auth_submit_button.dart';
import '../widgets/auth_text_field.dart';

class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({
    super.key,
    this.authService = const UnconfiguredAuthService(),
  });

  final AuthService authService;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  static final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();

  bool _isLoading = false;
  String? _message;
  bool _hasError = false;

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  String? _validateEmail(String? value) {
    final email = value?.trim() ?? '';
    if (email.isEmpty) {
      return 'Enter your email address.';
    }
    if (!_emailPattern.hasMatch(email)) {
      return 'Enter a valid email address.';
    }
    return null;
  }

  Future<void> _sendResetEmail() async {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isLoading = true;
      _message = null;
    });

    try {
      await widget.authService.sendPasswordResetEmail(
        email: _emailController.text.trim(),
      );
      if (mounted) {
        setState(() {
          _hasError = false;
          _message =
              'If an account exists for this email, reset instructions will be sent.';
        });
      }
    } on AuthException catch (error) {
      if (mounted) {
        setState(() {
          _hasError = true;
          _message = error.message;
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: true,
      body: DecoratedBox(
        decoration: const BoxDecoration(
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
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              return CustomScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 22,
                    ),
                    sliver: SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 440),
                          child: SizedBox(
                            width: double.infinity,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Align(
                                      alignment: Alignment.centerLeft,
                                      child: IconButton(
                                        tooltip: 'Back to sign in',
                                        onPressed: () =>
                                            Navigator.of(context).maybePop(),
                                        icon: const Icon(Icons.arrow_back),
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    const Center(child: TtbLogo(height: 76)),
                                    const SizedBox(height: 28),
                                    const Text(
                                      'Reset your password',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: AppColors.white,
                                        fontSize: 26,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 9),
                                    Text(
                                      'Enter your company email address to request password recovery.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: AppColors.white.withValues(
                                          alpha: 0.68,
                                        ),
                                        fontSize: 14,
                                        height: 1.45,
                                      ),
                                    ),
                                    const SizedBox(height: 28),
                                    Form(
                                      key: _formKey,
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          AuthTextField(
                                            controller: _emailController,
                                            label: 'Email Address',
                                            hint: 'Enter your company email',
                                            prefixIcon: Icons.email_outlined,
                                            keyboardType:
                                                TextInputType.emailAddress,
                                            textInputAction:
                                                TextInputAction.done,
                                            validator: _validateEmail,
                                            onFieldSubmitted: (_) =>
                                                _sendResetEmail(),
                                          ),
                                          const SizedBox(height: 20),
                                          AuthSubmitButton(
                                            label: 'Send Reset Link',
                                            isLoading: _isLoading,
                                            onPressed: _sendResetEmail,
                                          ),
                                          if (_message != null) ...[
                                            const SizedBox(height: 16),
                                            Text(
                                              _message!,
                                              textAlign: TextAlign.center,
                                              style: TextStyle(
                                                color: _hasError
                                                    ? Colors.redAccent
                                                    : AppColors.white
                                                          .withValues(
                                                            alpha: 0.8,
                                                          ),
                                                fontSize: 13,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                Padding(
                                  padding: const EdgeInsets.only(top: 28),
                                  child: Text(
                                    'POWERED BY T&T BROTHERS  ·  VERSION 1.0.0',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: AppColors.white.withValues(
                                        alpha: 0.42,
                                      ),
                                      fontSize: 9,
                                      fontWeight: FontWeight.w500,
                                      letterSpacing: 0.8,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
