import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../../../core/utils/dispose_after_frame.dart';
import '../../auth/models/auth_session.dart';

class LateCheckInApprovalsScreen extends StatefulWidget {
  const LateCheckInApprovalsScreen({super.key, required this.session});

  final AuthSession session;

  @override
  State<LateCheckInApprovalsScreen> createState() =>
      _LateCheckInApprovalsScreenState();
}

class _LateCheckInApprovalsScreenState extends State<LateCheckInApprovalsScreen> {
  late Future<List<_LateCheckIn>> _items;
  String? _busyId;

  @override
  void initState() {
    super.initState();
    _items = _load();
  }

  Future<List<_LateCheckIn>> _load() async {
    final response = await ApiClient.instance.get('/attendance/late-approvals');
    final data = response['data'];
    if (data is! List) {
      throw const ApiException('The late check-in list was invalid.');
    }
    return [
      for (final item in data)
        if (item is Map) _LateCheckIn.fromJson(Map<String, dynamic>.from(item)),
    ];
  }

  Future<void> _refresh() async {
    final next = _load();
    setState(() => _items = next);
    try {
      await next;
    } on ApiException catch (error) {
      if (mounted) _message(error.message);
    }
  }

  Future<void> _decide(_LateCheckIn item, String decision) async {
    String? reason;
    if (decision == 'Rejected') {
      final controller = TextEditingController();
      reason = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Reject late check-in'),
          content: TextField(
            controller: controller,
            autofocus: true,
            maxLength: 500,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Reason (optional)'),
          ),
          actions: [
            TextButton(
              onPressed: () => closeDialog(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => closeDialog(context, controller.text.trim()),
              child: const Text('Reject'),
            ),
          ],
        ),
      );
      disposeAfterFrame([controller]);
      if (reason == null || !mounted) return;
    }
    setState(() => _busyId = item.id);
    try {
      await ApiClient.instance.post(
        '/attendance/sessions/${item.id}/late-decision',
        {
          'decision': decision,
          if (reason != null && reason.isNotEmpty) 'reason': reason,
        },
        authenticated: true,
      );
      if (mounted) _message('Late check-in $decision.');
      await _refresh();
    } on ApiException catch (error) {
      if (mounted) _message(error.message);
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  void _message(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final canReview = widget.session.user.role == UserRole.gmAdministrator ||
        widget.session.user.role == UserRole.ceoSuperAdmin;
    if (!canReview) {
      return const Scaffold(
        backgroundColor: AppColors.black,
        body: Center(
          child: Text(
            'Level 3 or Level 4 access is required.',
            style: TextStyle(color: AppColors.white),
          ),
        ),
      );
    }
    return Scaffold(
      backgroundColor: AppColors.black,
      appBar: AppBar(
        title: const Text('Late Check-in Approvals'),
        backgroundColor: AppColors.darkSurface,
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _busyId == null ? _refresh : null,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: FutureBuilder<List<_LateCheckIn>>(
        future: _items,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Could not load late check-ins.\n${snapshot.error}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: AppColors.white),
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
          final items = snapshot.data!;
          if (items.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'No late check-ins are waiting for approval.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.white),
                ),
              ),
            );
          }
          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'Level 3 and Level 4 can approve these. Check-in after 11:00 AM.',
                  style: TextStyle(
                    color: AppColors.white.withValues(alpha: 0.62),
                  ),
                ),
                const SizedBox(height: 12),
                for (final item in items)
                  Card(
                    color: AppColors.darkSurface,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.name,
                            style: const TextStyle(
                              color: AppColors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: 16,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            [
                              if (item.employeeId != null) item.employeeId!,
                              if (item.role != null) item.role!,
                            ].join(' · '),
                            style: TextStyle(
                              color: AppColors.white.withValues(alpha: 0.7),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Checked in ${_when(item.checkInAt)}',
                            style: const TextStyle(color: AppColors.white),
                          ),
                          if (item.address != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              item.address!,
                              style: TextStyle(
                                color: AppColors.white.withValues(alpha: 0.7),
                              ),
                            ),
                          ],
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              FilledButton(
                                onPressed: _busyId == null
                                    ? () => _decide(item, 'Approved')
                                    : null,
                                child: const Text('Approve'),
                              ),
                              const SizedBox(width: 8),
                              OutlinedButton(
                                onPressed: _busyId == null
                                    ? () => _decide(item, 'Rejected')
                                    : null,
                                child: const Text('Reject'),
                              ),
                              if (_busyId == item.id) ...[
                                const SizedBox(width: 12),
                                const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                              ],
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
  }
}

String _when(String raw) {
  final parsed = DateTime.tryParse(raw);
  if (parsed == null) return raw;
  final local = parsed.toLocal();
  final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final minute = local.minute.toString().padLeft(2, '0');
  final suffix = local.hour >= 12 ? 'PM' : 'AM';
  return '${local.day}/${local.month}/${local.year} $hour:$minute $suffix';
}

class _LateCheckIn {
  const _LateCheckIn({
    required this.id,
    required this.name,
    required this.checkInAt,
    this.employeeId,
    this.role,
    this.address,
  });

  final String id;
  final String name;
  final String checkInAt;
  final String? employeeId;
  final String? role;
  final String? address;

  factory _LateCheckIn.fromJson(Map<String, dynamic> json) {
    final user = json['user'];
    final userMap = user is Map ? Map<String, dynamic>.from(user) : null;
    final location = json['checkInLocation'];
    final locationMap = location is Map
        ? Map<String, dynamic>.from(location)
        : null;
    final id = json['_id'] ?? json['id'];
    return _LateCheckIn(
      id: '$id',
      name: '${userMap?['fullName'] ?? 'Employee'}',
      employeeId: userMap?['employeeId'] as String?,
      role: userMap?['role'] as String?,
      checkInAt: '${json['checkInAt'] ?? ''}',
      address: locationMap?['address'] as String?,
    );
  }
}
