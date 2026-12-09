import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/api_client.dart';
import '../models/app_notification.dart';
import '../services/api_notification_service.dart';

class NotificationInboxScreen extends StatefulWidget {
  const NotificationInboxScreen({
    super.key,
    this.service = const ApiNotificationService(),
  });

  final ApiNotificationService service;

  @override
  State<NotificationInboxScreen> createState() =>
      _NotificationInboxScreenState();
}

class _NotificationInboxScreenState extends State<NotificationInboxScreen> {
  late Future<List<AppNotification>> _notifications;
  final Set<String> _updating = {};

  @override
  void initState() {
    super.initState();
    _notifications = widget.service.fetchNotifications();
  }

  Future<void> _refresh() async {
    final future = widget.service.fetchNotifications();
    setState(() => _notifications = future);
    try {
      await future;
    } on ApiException catch (error) {
      if (mounted) _showMessage(error.message);
    }
  }

  Future<void> _markRead(AppNotification notification) async {
    if (notification.isRead || _updating.contains(notification.id)) return;
    setState(() => _updating.add(notification.id));
    try {
      await widget.service.markRead(notification.id);
      if (mounted) await _refresh();
    } on ApiException catch (error) {
      if (mounted) _showMessage(error.message);
    } finally {
      if (mounted) setState(() => _updating.remove(notification.id));
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.black,
    appBar: AppBar(
      title: const Text('Notifications'),
      backgroundColor: AppColors.darkSurface,
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: _refresh,
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
    ),
    body: FutureBuilder<List<AppNotification>>(
      future: _notifications,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Could not load notifications: ${snapshot.error}',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: _refresh, child: const Text('Retry')),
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
        final unread = items.where((item) => !item.isRead).length;
        if (items.isEmpty) return const Center(child: Text('You are all caught up.'));
        return RefreshIndicator(
          onRefresh: _refresh,
          child: ListView.builder(
            padding: const EdgeInsets.all(14),
            itemCount: items.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                  child: Text(
                    unread == 0 ? 'All caught up' : '$unread unread',
                    style: TextStyle(
                      color: AppColors.white.withValues(alpha: 0.7),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                );
              }
              final item = items[index - 1];
              return Card(
                color: AppColors.darkSurface,
                child: ListTile(
                  leading: Icon(
                    item.isRead
                        ? Icons.notifications_none_rounded
                        : Icons.notifications_active_outlined,
                    color: item.isRead
                        ? AppColors.white.withValues(alpha: 0.55)
                        : AppColors.primaryPurple,
                  ),
                  title: Text(item.title),
                  subtitle: Text(
                    '${item.message}\n${_dateTime(item.createdAt)}',
                  ),
                  isThreeLine: true,
                  trailing: item.isRead
                      ? const Icon(Icons.done_rounded, size: 18)
                      : TextButton(
                          onPressed: _updating.contains(item.id)
                              ? null
                              : () => _markRead(item),
                          child: const Text('Mark read'),
                        ),
                  onTap: item.isRead ? null : () => _markRead(item),
                ),
              );
            },
          ),
        );
      },
    ),
  );

  String _dateTime(DateTime value) =>
      '${value.day.toString().padLeft(2, '0')}/'
      '${value.month.toString().padLeft(2, '0')}/${value.year} · '
      '${value.hour.toString().padLeft(2, '0')}:'
      '${value.minute.toString().padLeft(2, '0')}';
}
