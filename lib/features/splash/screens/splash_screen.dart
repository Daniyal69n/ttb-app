import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/widgets/ttb_logo.dart';
import '../../auth/models/auth_session.dart';
import '../../auth/services/api_auth_service.dart';
import '../../auth/services/auth_service.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, this.authService = const ApiAuthService()});

  final AuthService authService;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  static const _minimumSplashDuration = Duration(seconds: 4);

  late final AnimationController _controller;
  late final Animation<double> _fadeAnimation;
  late final Animation<double> _scaleAnimation;
  late final Stopwatch _startupStopwatch;
  Timer? _minimumDurationTimer;
  Completer<void>? _minimumDurationCompleter;
  bool _hasNavigated = false;

  @override
  void initState() {
    super.initState();
    _startupStopwatch = Stopwatch()..start();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
    _fadeAnimation = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOut,
    );
    _scaleAnimation = Tween<double>(
      begin: 0.88,
      end: 1,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));
    _controller.forward();
    unawaited(_restoreSessionAndNavigate());
  }

  Future<void> _restoreSessionAndNavigate() async {
    AuthSession? session;
    try {
      session = await widget.authService.getCurrentSession();
    } on AuthException {
      session = null;
    }

    final remaining = _minimumSplashDuration - _startupStopwatch.elapsed;
    if (remaining > Duration.zero) {
      final completer = Completer<void>();
      _minimumDurationCompleter = completer;
      _minimumDurationTimer = Timer(remaining, completer.complete);
      await completer.future;
    }
    if (!mounted || _hasNavigated) return;
    _hasNavigated = true;
    if (session == null) {
      Navigator.of(context).pushReplacementNamed(AppRoutes.login);
    } else {
      Navigator.of(context).pushReplacementNamed(
        AppRoutes.dashboardForRole(session.user.role),
        arguments: session,
      );
    }
  }

  @override
  void dispose() {
    _startupStopwatch.stop();
    _minimumDurationTimer?.cancel();
    final minimumDurationCompleter = _minimumDurationCompleter;
    if (minimumDurationCompleter != null &&
        !minimumDurationCompleter.isCompleted) {
      minimumDurationCompleter.complete();
    }
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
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
        child: Stack(
          children: [
            const _AmbientGlow(
              alignment: Alignment(-1.15, -0.75),
              size: 300,
              opacity: 0.19,
            ),
            const _AmbientGlow(
              alignment: Alignment(1.2, 0.48),
              size: 360,
              opacity: 0.15,
            ),
            SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final logoHeight = (constraints.maxHeight * 0.23).clamp(
                    112.0,
                    170.0,
                  );

                  return SizedBox(
                    width: constraints.maxWidth,
                    child: SingleChildScrollView(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: constraints.maxHeight,
                        ),
                        child: SizedBox(
                          width: double.infinity,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 22),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const SizedBox(height: 12),
                                FadeTransition(
                                  opacity: _fadeAnimation,
                                  child: ScaleTransition(
                                    scale: _scaleAnimation,
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.center,
                                      children: [
                                        TtbLogo(height: logoHeight),
                                        const SizedBox(height: 34),
                                        const Text(
                                          'TTB OpsDesk',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            color: AppColors.white,
                                            fontSize: 32,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: 0.2,
                                          ),
                                        ),
                                        const SizedBox(height: 9),
                                        Text(
                                          'Employee & Operations Management',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            color: AppColors.white.withValues(
                                              alpha: 0.72,
                                            ),
                                            fontSize: 14,
                                            letterSpacing: 0.25,
                                          ),
                                        ),
                                        const SizedBox(height: 24),
                                        Text(
                                          'INTEGRITY  |  QUALITY  |  COMMITMENT',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            color: AppColors.white.withValues(
                                              alpha: 0.58,
                                            ),
                                            fontSize: 10,
                                            fontWeight: FontWeight.w600,
                                            letterSpacing: 1.35,
                                          ),
                                        ),
                                        const SizedBox(height: 38),
                                        const SizedBox(
                                          width: 23,
                                          height: 23,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2.2,
                                            valueColor:
                                                AlwaysStoppedAnimation<Color>(
                                                  AppColors.primaryPurple,
                                                ),
                                            backgroundColor: Color(0x337F5A91),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.only(top: 28),
                                  child: Align(
                                    alignment: Alignment.center,
                                    child: Text(
                                      'POWERED BY T&T BROTHERS',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: AppColors.white.withValues(
                                          alpha: 0.48,
                                        ),
                                        fontSize: 9,
                                        fontWeight: FontWeight.w600,
                                        letterSpacing: 1.6,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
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
      ),
    );
  }
}

class _AmbientGlow extends StatelessWidget {
  const _AmbientGlow({
    required this.alignment,
    required this.size,
    required this.opacity,
  });

  final Alignment alignment;
  final double size;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: alignment,
      child: IgnorePointer(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: AppColors.primaryPurple.withValues(alpha: opacity),
                blurRadius: 110,
                spreadRadius: 34,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
