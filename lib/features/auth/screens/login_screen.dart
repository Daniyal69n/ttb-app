import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/routes/app_routes.dart';
import '../models/auth_session.dart';
import '../services/auth_service.dart';
import '../services/security_approval_service.dart';
import '../services/unconfigured_auth_service.dart';
import '../widgets/auth_password_field.dart';
import '../widgets/auth_submit_button.dart';
import '../widgets/auth_text_field.dart';
import '../widgets/login_header.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    this.authService = const UnconfiguredAuthService(),
    this.securityService,
  });

  final AuthService authService;
  final SecurityApprovalService? securityService;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  static final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  final _formKey = GlobalKey<FormState>();
  final _identifierController = TextEditingController();
  final _passwordController = TextEditingController();
  final _passwordFocusNode = FocusNode();

  bool _rememberMe = false;
  bool _isLoading = false;
  String? _errorMessage;

  @override
  void dispose() {
    _identifierController.dispose();
    _passwordController.dispose();
    _passwordFocusNode.dispose();
    super.dispose();
  }

  String? _validateIdentifier(String? value) {
    final identifier = value?.trim() ?? '';
    if (identifier.isEmpty) {
      return 'Enter your employee ID or email.';
    }
    if (identifier.contains('@') && !_emailPattern.hasMatch(identifier)) {
      return 'Enter a valid email address.';
    }
    return null;
  }

  String? _validatePassword(String? value) {
    if (value == null || value.isEmpty) {
      return 'Enter your password.';
    }
    return null;
  }

  Future<void> _signIn() async {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) {
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final session = await widget.authService.signIn(
        identifier: _identifierController.text.trim(),
        password: _passwordController.text,
        rememberMe: _rememberMe,
      );
      if (!mounted) return;

      final destination = switch (session.user.role) {
        UserRole.employee || UserRole.manager => AppRoutes.employeeDashboard,
        UserRole.administrator => AppRoutes.adminDashboard,
        UserRole.gmAdministrator => AppRoutes.gmAdminDashboard,
        UserRole.ceoSuperAdmin => AppRoutes.ceoDashboard,
        UserRole.storeKeeper => AppRoutes.storeManagement,
      };
      Navigator.of(
        context,
      ).pushReplacementNamed(destination, arguments: session);
    } on AuthException catch (error) {
      var message = error.message;
      final securityService = widget.securityService;
      if (securityService != null) {
        try {
          await securityService.recordFailedLogin(
            identifier: _identifierController.text,
            reason: 'Authentication rejected.',
          );
        } on SecurityApprovalException catch (auditError) {
          message =
              '$message Security audit unavailable: ${auditError.message}';
        }
      }
      if (mounted) {
        setState(() => _errorMessage = message);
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
          const _LoginGlow(),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final contentHeight = constraints.maxHeight > 44
                    ? constraints.maxHeight - 44
                    : 0.0;
                return CustomScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 22,
                      ),
                      sliver: SliverToBoxAdapter(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(minHeight: contentHeight),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 440),
                              child: SizedBox(
                                width: double.infinity,
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        const LoginHeader(),
                                        const SizedBox(height: 28),
                                        Form(
                                          key: _formKey,
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            children: [
                                              AuthTextField(
                                                controller:
                                                    _identifierController,
                                                label:
                                                    'Employee ID or Email Address',
                                                hint:
                                                    'Enter your employee ID or email',
                                                prefixIcon: Icons
                                                    .person_outline_rounded,
                                                keyboardType:
                                                    TextInputType.emailAddress,
                                                textInputAction:
                                                    TextInputAction.next,
                                                validator: _validateIdentifier,
                                                onFieldSubmitted: (_) =>
                                                    _passwordFocusNode
                                                        .requestFocus(),
                                              ),
                                              const SizedBox(height: 17),
                                              AuthPasswordField(
                                                controller: _passwordController,
                                                focusNode: _passwordFocusNode,
                                                label: 'Password',
                                                hint: 'Enter your password',
                                                textInputAction:
                                                    TextInputAction.done,
                                                autofillHints: const [
                                                  AutofillHints.password,
                                                ],
                                                validator: _validatePassword,
                                                onFieldSubmitted: (_) =>
                                                    _signIn(),
                                              ),
                                              const SizedBox(height: 8),
                                              Row(
                                                children: [
                                                  Expanded(
                                                    child: InkWell(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            8,
                                                          ),
                                                      onTap: () => setState(
                                                        () => _rememberMe =
                                                            !_rememberMe,
                                                      ),
                                                      child: Row(
                                                        children: [
                                                          Checkbox(
                                                            value: _rememberMe,
                                                            onChanged:
                                                                (
                                                                  value,
                                                                ) => setState(
                                                                  () => _rememberMe =
                                                                      value ??
                                                                      false,
                                                                ),
                                                            activeColor: AppColors
                                                                .primaryPurple,
                                                            checkColor:
                                                                AppColors.white,
                                                          ),
                                                          Flexible(
                                                            child: Text(
                                                              'Remember Me',
                                                              style: TextStyle(
                                                                color: AppColors
                                                                    .white
                                                                    .withValues(
                                                                      alpha:
                                                                          0.78,
                                                                    ),
                                                                fontSize: 13,
                                                              ),
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  ),
                                                  TextButton(
                                                    onPressed: () =>
                                                        Navigator.of(
                                                          context,
                                                        ).pushNamed(
                                                          AppRoutes
                                                              .forgotPassword,
                                                        ),
                                                    style: TextButton.styleFrom(
                                                      foregroundColor: AppColors
                                                          .primaryPurple,
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                            horizontal: 4,
                                                          ),
                                                      minimumSize: const Size(
                                                        48,
                                                        48,
                                                      ),
                                                    ),
                                                    child: const Text(
                                                      'Forgot Password?',
                                                      style: TextStyle(
                                                        fontWeight:
                                                            FontWeight.w600,
                                                        fontSize: 12,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              const SizedBox(height: 12),
                                              AuthSubmitButton(
                                                label: 'Sign In',
                                                isLoading: _isLoading,
                                                onPressed: _signIn,
                                              ),
                                              if (_errorMessage != null) ...[
                                                const SizedBox(height: 14),
                                                Text(
                                                  _errorMessage!,
                                                  textAlign: TextAlign.center,
                                                  style: const TextStyle(
                                                    color: Colors.redAccent,
                                                    fontSize: 13,
                                                  ),
                                                ),
                                              ],
                                              const SizedBox(height: 8),
                                              Row(
                                                mainAxisAlignment:
                                                    MainAxisAlignment.center,
                                                children: [
                                                  Flexible(
                                                    child: Text(
                                                      "Don't have an account?",
                                                      textAlign: TextAlign.end,
                                                      style: TextStyle(
                                                        color: AppColors.white
                                                            .withValues(
                                                              alpha: 0.72,
                                                            ),
                                                        fontSize: 13,
                                                      ),
                                                    ),
                                                  ),
                                                  TextButton(
                                                    onPressed: () =>
                                                        Navigator.of(
                                                          context,
                                                        ).pushNamed(
                                                          AppRoutes.register,
                                                        ),
                                                    style: TextButton.styleFrom(
                                                      foregroundColor: AppColors
                                                          .primaryPurple,
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                            horizontal: 8,
                                                          ),
                                                      minimumSize: const Size(
                                                        48,
                                                        40,
                                                      ),
                                                    ),
                                                    child: const Text(
                                                      'Create Account',
                                                      style: TextStyle(
                                                        fontWeight:
                                                            FontWeight.w600,
                                                        fontSize: 13,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                    const _AuthFooter(),
                                  ],
                                ),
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
        ],
      ),
    );
  }
}

class _AuthFooter extends StatelessWidget {
  const _AuthFooter();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 28),
      child: Column(
        children: [
          Text(
            'INTEGRITY  |  QUALITY  |  COMMITMENT',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppColors.white.withValues(alpha: 0.52),
              fontSize: 9,
              fontWeight: FontWeight.w600,
              letterSpacing: 1.1,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'POWERED BY T&T BROTHERS  ·  VERSION 1.0.0',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppColors.white.withValues(alpha: 0.42),
              fontSize: 9,
              fontWeight: FontWeight.w500,
              letterSpacing: 0.8,
            ),
          ),
        ],
      ),
    );
  }
}

class _LoginGlow extends StatelessWidget {
  const _LoginGlow();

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
