import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/network/api_client.dart';
import '../models/app_notification.dart';
import '../services/api_notification_service.dart';

class NotificationPopupHost extends StatefulWidget {
  const NotificationPopupHost({
    super.key,
    required this.child,
    this.service = const ApiNotificationService(),
  });

  final Widget child;
  final ApiNotificationService service;

  @override
  State<NotificationPopupHost> createState() => _NotificationPopupHostState();
}

class _NotificationPopupHostState extends State<NotificationPopupHost> {
  final Set<String> _shown = {};
  Timer? _timer;
  bool _dialogOpen = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _poll());
    WidgetsBinding.instance.addPostFrameCallback((_) => _poll());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _poll() async {
    if (!mounted || _dialogOpen) return;
    try {
      final notifications = await widget.service.fetchNotifications();
      final unread = notifications
          .where((item) => !item.isRead && _shown.add(item.id))
          .toList();
      if (unread.isEmpty || !mounted) return;
      await _show(unread.first);
    } on ApiException {
      // A missed poll should not interrupt the screen the employee is using.
    }
  }

  Future<void> _show(AppNotification notification) async {
    _dialogOpen = true;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(notification.title),
        content: Text(notification.message),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    _dialogOpen = false;
    try {
      await widget.service.markRead(notification.id);
    } on ApiException {
      // The inbox still shows the message if marking it read fails.
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
