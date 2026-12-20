import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../../../core/utils/dispose_after_frame.dart';
import '../../auth/models/auth_session.dart';
import '../models/expense_claim.dart';
import '../services/api_expense_service.dart';
import '../services/expense_settlement_pdf.dart';

class ExpenseManagementScreen extends StatefulWidget {
  const ExpenseManagementScreen({
    super.key,
    required this.session,
    this.service = const ApiExpenseService(),
  });

  final AuthSession session;
  final ApiExpenseService service;

  @override
  State<ExpenseManagementScreen> createState() =>
      _ExpenseManagementScreenState();
}

class _ExpenseManagementScreenState extends State<ExpenseManagementScreen> {
  late Future<List<ExpenseClaim>> _claims;
  bool _isUpdating = false;
  late bool _canControl;

  bool _allowsControl(UserRole role, Set<String> authorities) =>
      role == UserRole.ceoSuperAdmin ||
      authorities.contains('expenseControl');

  @override
  void initState() {
    super.initState();
    _canControl = _allowsControl(
      widget.session.user.role,
      widget.session.user.authorities,
    );
    _refreshAccess();
    _claims = widget.service.fetchClaims();
  }

  Future<void> _refreshAccess() async {
    try {
      final response = await ApiClient.instance.get('/auth/me');
      final data = response['data'];
      if (data is! Map || !mounted) return;
      final raw = data['grantedAuthorities'];
      final authorities = {
        for (final item in raw is List ? raw : const [])
          if (item is String) item,
      };
      setState(() {
        _canControl =
            data['role'] == 'CEO Super Admin' ||
            authorities.contains('expenseControl');
      });
    } on ApiException {
      // Keep the permission already stored on the signed-in account.
    }
  }

  Future<void> _refresh() async {
    final next = widget.service.fetchClaims();
    setState(() => _claims = next);
    try {
      await next;
    } on ApiException catch (error) {
      if (mounted) _showError(error.message);
    }
  }

  Future<void> _decide(ExpenseClaim claim, bool approve) async {
    final reasonController = TextEditingController();
    final reason = approve
        ? ''
        : await showDialog<String>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('Reject expense claim'),
              content: TextField(
                controller: reasonController,
                autofocus: true,
                maxLength: 500,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Reason for rejection',
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => closeDialog(context),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () {
                    final value = reasonController.text.trim();
                    if (value.isNotEmpty) closeDialog(context, value);
                  },
                  child: const Text('Reject'),
                ),
              ],
            ),
          );
    disposeAfterFrame([reasonController]);
    if (!mounted || (!approve && (reason == null || reason.trim().isEmpty))) {
      return;
    }
    setState(() => _isUpdating = true);
    try {
      await widget.service.decide(
        claimId: claim.id,
        approve: approve,
        reason: reason,
      );
      if (!mounted) return;
      await _refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              approve ? 'Expense approved.' : 'Expense rejected.',
            ),
          ),
        );
      }
    } on ApiException catch (error) {
      if (mounted) _showError(error.message);
    } finally {
      if (mounted) setState(() => _isUpdating = false);
    }
  }

  Future<void> _markPaid(ExpenseClaim claim) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Mark expense paid'),
        content: Text(
          'Confirm that PKR ${claim.payableAmount.toStringAsFixed(2)} '
          'for ${claim.employeeName} has been paid.',
        ),
        actions: [
          TextButton(
            onPressed: () => closeDialog(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => closeDialog(context, true),
            child: const Text('Mark paid'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() => _isUpdating = true);
    try {
      await widget.service.markPaid(claimId: claim.id);
      if (!mounted) return;
      await _refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Expense marked paid.')),
        );
      }
    } on ApiException catch (error) {
      if (mounted) _showError(error.message);
    } finally {
      if (mounted) setState(() => _isUpdating = false);
    }
  }

  Future<void> _printSettlement(ExpenseClaim claim) async {
    final document = await const ExpenseSettlementPdf().build(claim);
    await Printing.layoutPdf(onLayout: (_) => document.save());
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _showReceipt(ExpenseClaim claim) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Receipt · ${claim.category}'),
      content: Image.network(
        claim.receiptUrl,
        errorBuilder: (_, _, _) => const Text('Receipt preview is unavailable.'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.black,
    appBar: AppBar(
      title: const Text('Expense Claims'),
      backgroundColor: AppColors.darkSurface,
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: _isUpdating ? null : _refresh,
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
    ),
    body: FutureBuilder<List<ExpenseClaim>>(
      future: _claims,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Could not load expense claims: ${snapshot.error}',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: _refresh,
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Center(
            child: CircularProgressIndicator(color: AppColors.primaryPurple),
          );
        }
        final claims = snapshot.data!;
        if (claims.isEmpty) {
          return const Center(child: Text('No expense claims yet.'));
        }
        return RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              for (final claim in claims)
                Card(
                  color: AppColors.darkSurface,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${claim.expenseType} · ${claim.category}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Text(
                              _statusLabel(claim.status),
                              style: TextStyle(
                                color: _paymentColor(claim.status),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        if (_canControl ||
                            widget.session.user.role == UserRole.gmAdministrator)
                          Text(claim.employeeName),
                        Text('Shared: ${_dateTime(claim.submittedAt)}'),
                        if (claim.status == ExpenseClaimStatus.approved ||
                            claim.status == ExpenseClaimStatus.paid)
                          Text(
                            'Approved: ${claim.decidedAt == null ? 'time not recorded' : _dateTime(claim.decidedAt!)}',
                          ),
                        if (claim.status == ExpenseClaimStatus.rejected)
                          Text(
                            'Rejected: ${claim.decidedAt == null ? 'time not recorded' : _dateTime(claim.decidedAt!)}',
                          ),
                        Text(
                          claim.status == ExpenseClaimStatus.paid
                              ? 'Paid: ${claim.paidAt == null ? 'time not recorded' : _dateTime(claim.paidAt!)}'
                              : claim.status == ExpenseClaimStatus.approved
                              ? 'Paid: Not yet'
                              : 'Paid: —',
                          style: TextStyle(
                            color: _paymentColor(claim.status),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'PKR ${claim.amount.toStringAsFixed(2)} · '
                          '${_date(claim.expenseDate)}',
                        ),
                        if (claim.advanceApplied > 0)
                          Text(
                            'Advance PKR ${claim.advanceApplied.toStringAsFixed(2)}'
                            ' · payable PKR ${claim.payableAmount.toStringAsFixed(2)}',
                          ),
                        if (claim.description?.isNotEmpty == true)
                          Text(claim.description!),
                        if (claim.decisionReason?.isNotEmpty == true)
                          Text('Decision note: ${claim.decisionReason}'),
                        Wrap(
                          spacing: 8,
                          children: [
                            TextButton.icon(
                              onPressed: () => _showReceipt(claim),
                              icon: const Icon(Icons.receipt_long_outlined),
                              label: const Text('View receipt'),
                            ),
                            TextButton.icon(
                              onPressed: () => _printSettlement(claim),
                              icon: const Icon(Icons.picture_as_pdf_outlined),
                              label: const Text('Download form'),
                            ),
                            if (_canControl &&
                                claim.status == ExpenseClaimStatus.pending) ...[
                              TextButton(
                                onPressed: _isUpdating
                                    ? null
                                    : () => _decide(claim, false),
                                child: const Text('Reject'),
                              ),
                              FilledButton(
                                onPressed: _isUpdating
                                    ? null
                                    : () => _decide(claim, true),
                                child: const Text('Approve'),
                              ),
                            ],
                            if (_canControl &&
                                claim.status == ExpenseClaimStatus.approved)
                              FilledButton(
                                onPressed: _isUpdating
                                    ? null
                                    : () => _markPaid(claim),
                                child: const Text('Mark paid'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    ),
  );

  String _statusLabel(ExpenseClaimStatus status) => switch (status) {
    ExpenseClaimStatus.pending => 'PENDING',
    ExpenseClaimStatus.approved => 'UNPAID',
    ExpenseClaimStatus.rejected => 'REJECTED',
    ExpenseClaimStatus.paid => 'PAID',
  };

  String _dateTime(DateTime value) => '${_date(value)} ${_time(value)}';

  Color _paymentColor(ExpenseClaimStatus status) => switch (status) {
    ExpenseClaimStatus.paid => const Color(0xFF31C982),
    ExpenseClaimStatus.approved => const Color(0xFFFFB454),
    ExpenseClaimStatus.rejected => const Color(0xFFE47777),
    ExpenseClaimStatus.pending => AppColors.white,
  };

  String _time(DateTime value) =>
      '${value.hour.toString().padLeft(2, '0')}:'
      '${value.minute.toString().padLeft(2, '0')}';

  String _date(DateTime value) =>
      '${value.day.toString().padLeft(2, '0')}/'
      '${value.month.toString().padLeft(2, '0')}/${value.year}';
}
