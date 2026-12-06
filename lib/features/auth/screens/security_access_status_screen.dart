import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/routes/app_routes.dart';
import '../models/auth_session.dart';
import '../models/security_approval.dart';
import '../services/security_approval_service.dart';

class SecurityAccessStatusScreen extends StatefulWidget {
  const SecurityAccessStatusScreen({
    super.key,
    required this.session,
    required this.result,
    required this.securityService,
    required this.deviceIdentityProvider,
    required this.onAccessGranted,
  });

  final AuthSession session;
  final SecurityGateResult result;
  final SecurityApprovalService securityService;
  final DeviceIdentityProvider deviceIdentityProvider;
  final VoidCallback onAccessGranted;

  @override
  State<SecurityAccessStatusScreen> createState() =>
      _SecurityAccessStatusScreenState();
}

class _SecurityAccessStatusScreenState
    extends State<SecurityAccessStatusScreen> {
  late SecurityGateResult _result;
  Timer? _elapsedTimer;
  bool _isRefreshing = false;
  bool _isSubmittingDevice = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _result = widget.result;
    _elapsedTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _elapsedTimer?.cancel();
    super.dispose();
  }

  Future<void> _refreshStatus() async {
    if (_isRefreshing) return;
    setState(() {
      _isRefreshing = true;
      _errorMessage = null;
    });
    try {
      final identity = await widget.deviceIdentityProvider
          .currentDeviceIdentity();
      final result = await widget.securityService.verifyAccess(
        user: widget.session.user,
        deviceRegistrationId: identity.registrationId,
      );
      if (!mounted) return;
      if (result.status == SecurityGateStatus.approved) {
        widget.onAccessGranted();
        return;
      }
      setState(() => _result = result);
    } on SecurityApprovalException catch (error) {
      if (mounted) setState(() => _errorMessage = error.message);
    } finally {
      if (mounted) setState(() => _isRefreshing = false);
    }
  }

  Future<void> _submitDeviceRequest() async {
    if (_isSubmittingDevice) return;
    setState(() {
      _isSubmittingDevice = true;
      _errorMessage = null;
    });
    try {
      final device = await widget.deviceIdentityProvider
          .currentDeviceIdentity();
      final request = await widget.securityService.submitDeviceBinding(
        user: widget.session.user,
        device: device,
      );
      if (!mounted) return;
      setState(
        () => _result = SecurityGateResult(
          status: SecurityGateStatus.devicePending,
          accountRequest: _result.accountRequest,
          deviceRequest: request,
        ),
      );
    } on SecurityApprovalException catch (error) {
      if (mounted) setState(() => _errorMessage = error.message);
    } finally {
      if (mounted) setState(() => _isSubmittingDevice = false);
    }
  }

  String get _title => switch (_result.status) {
    SecurityGateStatus.devicePending => 'Device Binding Pending',
    SecurityGateStatus.accountPending => 'Account Approval Pending',
    SecurityGateStatus.accountRejected => 'Account Approval Rejected',
    SecurityGateStatus.accountInactive => 'Account Inactive',
    SecurityGateStatus.deviceUnregistered => 'Device Registration Required',
    SecurityGateStatus.deviceRejected =>
      'Device Binding Rejected – Contact Admin',
    SecurityGateStatus.deviceRevoked => 'Device Revoked – Contact Admin',
    SecurityGateStatus.approved => 'Access Approved',
  };

  String get _status => switch (_result.status) {
    SecurityGateStatus.devicePending ||
    SecurityGateStatus.accountPending => 'Awaiting Approval',
    SecurityGateStatus.accountRejected ||
    SecurityGateStatus.deviceRejected => 'Rejected',
    SecurityGateStatus.accountInactive => 'Inactive',
    SecurityGateStatus.deviceUnregistered => 'Not Registered',
    SecurityGateStatus.deviceRevoked => 'Revoked',
    SecurityGateStatus.approved => 'Approved',
  };

  String get _message => switch (_result.status) {
    SecurityGateStatus.devicePending =>
      'Your device registration request has been submitted. Please wait while the CEO or GM Admin reviews your request.',
    SecurityGateStatus.accountPending =>
      'Your account request is awaiting approval. Dashboard access remains blocked until an authorized approver decides.',
    SecurityGateStatus.accountRejected =>
      'This account request was rejected. Contact an authorized administrator for assistance.',
    SecurityGateStatus.accountInactive =>
      'This account is inactive and cannot access protected application screens.',
    SecurityGateStatus.deviceUnregistered =>
      'Your account is approved, but this device is not registered. Submit a device binding request for approval before continuing.',
    SecurityGateStatus.deviceRejected =>
      'This device request was rejected. Contact an administrator before requesting another device.',
    SecurityGateStatus.deviceRevoked =>
      'This device has been revoked and cannot access protected application screens.',
    SecurityGateStatus.approved =>
      'Access has been approved for this account and device.',
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.black,
    appBar: AppBar(
      title: Text(_title),
      backgroundColor: AppColors.darkSurface,
      automaticallyImplyLeading: false,
      actions: [
        IconButton(
          tooltip: 'Back to sign in',
          onPressed: () => Navigator.of(
            context,
          ).pushNamedAndRemoveUntil(AppRoutes.login, (_) => false),
          icon: const Icon(Icons.logout_rounded),
        ),
      ],
    ),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          const _PreviewSecurityNotice(),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: AppColors.darkSurface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: _result.status == SecurityGateStatus.approved
                    ? const Color(0xFF63D69A)
                    : AppColors.primaryPurple.withValues(alpha: 0.5),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.verified_user_outlined,
                      color: AppColors.primaryPurple,
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        _status,
                        style: const TextStyle(
                          color: AppColors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    _StatusBadge(label: _status),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  _message,
                  style: TextStyle(
                    color: AppColors.white.withValues(alpha: 0.74),
                    height: 1.4,
                  ),
                ),
                if (_result.status == SecurityGateStatus.devicePending)
                  _pendingDeviceDetails(_result.deviceRequest),
                if (_result.status == SecurityGateStatus.accountPending)
                  _pendingAccountDetails(_result.accountRequest),
                if (_errorMessage != null) ...[
                  const SizedBox(height: 14),
                  Text(
                    _errorMessage!,
                    style: const TextStyle(color: Color(0xFFFF8B8B)),
                  ),
                ],
                const SizedBox(height: 18),
                if (_result.status == SecurityGateStatus.deviceUnregistered)
                  FilledButton.icon(
                    onPressed: _isSubmittingDevice
                        ? null
                        : _submitDeviceRequest,
                    icon: _isSubmittingDevice
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.phonelink_lock_outlined),
                    label: Text(
                      _isSubmittingDevice
                          ? 'Preparing request…'
                          : 'Register This Device',
                    ),
                  ),
                if (_result.status != SecurityGateStatus.approved)
                  OutlinedButton.icon(
                    onPressed: _isRefreshing ? null : _refreshStatus,
                    icon: _isRefreshing
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh_rounded),
                    label: const Text('Refresh Status'),
                  ),
                if (_result.status == SecurityGateStatus.devicePending)
                  const Padding(
                    padding: EdgeInsets.only(top: 14),
                    child: Text(
                      'Device Binding Pending – Contact Admin',
                      style: TextStyle(
                        color: Color(0xFFFFD18B),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          const _SecurityBoundaryNotice(),
        ],
      ),
    ),
  );

  Widget _pendingDeviceDetails(DeviceBindingRequest? request) {
    if (request == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _DetailRow(label: 'Employee name', value: request.fullName),
          _DetailRow(label: 'Employee ID', value: request.employeeId),
          _DetailRow(label: 'Device model', value: request.device.model),
          _DetailRow(
            label: 'Request date and time',
            value: _dateTime(request.requestedAt),
          ),
          _DetailRow(
            label: 'Waiting duration',
            value: _elapsed(request.requestedAt),
          ),
        ],
      ),
    );
  }

  Widget _pendingAccountDetails(AccountApprovalRequest? request) {
    if (request == null) {
      return Padding(
        padding: const EdgeInsets.only(top: 14),
        child: _DetailRow(
          label: 'Account',
          value: widget.session.user.displayName ?? widget.session.user.id,
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _DetailRow(label: 'Name', value: request.fullName),
          _DetailRow(label: 'Employee ID', value: request.employeeId),
          _DetailRow(
            label: 'Request date and time',
            value: _dateTime(request.requestedAt),
          ),
          _DetailRow(
            label: 'Waiting duration',
            value: _elapsed(request.requestedAt),
          ),
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 145,
          child: Text(
            label,
            style: TextStyle(
              color: AppColors.white.withValues(alpha: 0.5),
              fontSize: 11,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(color: AppColors.white, fontSize: 11),
          ),
        ),
      ],
    ),
  );
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
      color: const Color(0x33FFB454),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      label,
      style: const TextStyle(
        color: Color(0xFFFFD18B),
        fontSize: 9,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

class _PreviewSecurityNotice extends StatelessWidget {
  const _PreviewSecurityNotice();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(11),
    decoration: BoxDecoration(
      color: const Color(0xFF30213C),
      borderRadius: BorderRadius.circular(10),
    ),
    child: const Text(
      'Preview only · backend account checks, Android Keystore keys and server-side device enforcement are not connected.',
      style: TextStyle(color: AppColors.white, fontSize: 11),
    ),
  );
}

class _SecurityBoundaryNotice extends StatelessWidget {
  const _SecurityBoundaryNotice();

  @override
  Widget build(BuildContext context) => Text(
    'Dashboard access stays blocked in this preview until the displayed account/device state is approved. Production access control must be enforced by the backend on every protected API request.',
    style: TextStyle(
      color: AppColors.white.withValues(alpha: 0.52),
      fontSize: 11,
      height: 1.4,
    ),
  );
}

String _dateTime(DateTime value) =>
    '${value.day.toString().padLeft(2, '0')}/${value.month.toString().padLeft(2, '0')}/${value.year} ${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';

String _elapsed(DateTime requestedAt) {
  final duration = DateTime.now().difference(requestedAt);
  if (duration.isNegative) return '0 minutes';
  if (duration.inDays > 0) {
    return '${duration.inDays} days ${duration.inHours.remainder(24)} hours';
  }
  if (duration.inHours > 0) {
    return '${duration.inHours} hours ${duration.inMinutes.remainder(60)} minutes';
  }
  return '${duration.inMinutes} minutes';
}
