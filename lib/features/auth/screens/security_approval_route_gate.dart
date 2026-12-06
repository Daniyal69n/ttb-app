import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/routes/app_routes.dart';
import '../models/auth_session.dart';
import '../models/security_approval.dart';
import '../services/security_approval_service.dart';
import 'security_access_status_screen.dart';

class SecurityApprovalRouteGate extends StatefulWidget {
  const SecurityApprovalRouteGate({
    super.key,
    required this.session,
    required this.targetRoute,
    required this.child,
    required this.securityService,
    required this.deviceIdentityProvider,
  });

  final AuthSession session;
  final String targetRoute;
  final Widget child;
  final SecurityApprovalService securityService;
  final DeviceIdentityProvider deviceIdentityProvider;

  @override
  State<SecurityApprovalRouteGate> createState() =>
      _SecurityApprovalRouteGateState();
}

class _SecurityApprovalRouteGateState extends State<SecurityApprovalRouteGate> {
  late Future<SecurityGateResult> _verification;

  @override
  void initState() {
    super.initState();
    _verification = _verify();
  }

  Future<SecurityGateResult> _verify() async {
    final device = await widget.deviceIdentityProvider.currentDeviceIdentity();
    return widget.securityService.verifyAccess(
      user: widget.session.user,
      deviceRegistrationId: device.registrationId,
    );
  }

  void _retry() {
    setState(() => _verification = _verify());
  }

  void _openTarget() {
    Navigator.of(
      context,
    ).pushReplacementNamed(widget.targetRoute, arguments: widget.session);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<SecurityGateResult>(
    future: _verification,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return _SecurityCheckError(
          message: snapshot.error.toString(),
          onRetry: _retry,
          onSignIn: () => Navigator.of(
            context,
          ).pushNamedAndRemoveUntil(AppRoutes.login, (_) => false),
        );
      }
      if (!snapshot.hasData) {
        return const Scaffold(
          backgroundColor: AppColors.black,
          body: Center(child: CircularProgressIndicator()),
        );
      }
      final result = snapshot.data!;
      if (result.status == SecurityGateStatus.approved) return widget.child;
      return SecurityAccessStatusScreen(
        session: widget.session,
        result: result,
        securityService: widget.securityService,
        deviceIdentityProvider: widget.deviceIdentityProvider,
        onAccessGranted: _openTarget,
      );
    },
  );
}

class _SecurityCheckError extends StatelessWidget {
  const _SecurityCheckError({
    required this.message,
    required this.onRetry,
    required this.onSignIn,
  });

  final String message;
  final VoidCallback onRetry;
  final VoidCallback onSignIn;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.black,
    appBar: AppBar(
      title: const Text('Security Check Unavailable'),
      backgroundColor: AppColors.darkSurface,
      automaticallyImplyLeading: false,
    ),
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Access blocked because account/device approval could not be verified.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.white),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFFFF8B8B), fontSize: 12),
            ),
            const SizedBox(height: 16),
            OutlinedButton(onPressed: onRetry, child: const Text('Retry')),
            TextButton(
              onPressed: onSignIn,
              child: const Text('Back to Sign In'),
            ),
          ],
        ),
      ),
    ),
  );
}
