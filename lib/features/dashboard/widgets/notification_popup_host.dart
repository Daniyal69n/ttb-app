import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/network/api_client.dart';
import '../services/api_notification_service.dart';
import '../services/push_notification_service.dart';

class NotificationScope extends InheritedWidget {
  const NotificationScope({
    super.key,
    required this.unread,
    required super.child,
  });

  final int unread;

  static int unreadOf(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<NotificationScope>();
    return scope?.unread ?? 0;
  }

  @override
  bool updateShouldNotify(NotificationScope oldWidget) => unread != oldWidget.unread;
}

class NotificationBellButton extends StatelessWidget {
  const NotificationBellButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final unread = NotificationScope.unreadOf(context);
    return IconButton(
      tooltip: 'Notifications',
      onPressed: onPressed,
      icon: Badge(
        isLabelVisible: unread > 0,
        label: Text('$unread'),
        child: const Icon(Icons.notifications_none_rounded),
      ),
    );
  }
}

class NotificationPopupHost extends StatefulWidget {
  const NotificationPopupHost({
    super.key,
    required this.child,
    this.service = const ApiNotificationService(),
    this.pushService = const PushNotificationService(),
  });

  final Widget child;
  final ApiNotificationService service;
  final PushNotificationService pushService;

  @override
  State<NotificationPopupHost> createState() => _NotificationPopupHostState();
}

class _NotificationPopupHostState extends State<NotificationPopupHost>
    with WidgetsBindingObserver {
  Timer? _timer;
  int _unread = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _refresh());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.pushService.registerDevice();
      _refresh();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    try {
      final notifications = await widget.service.fetchNotifications();
      final unread = notifications.where((item) => !item.isRead).length;
      if (mounted && unread != _unread) setState(() => _unread = unread);
    } on ApiException {
      // The bell stays quiet when the notification list cannot be loaded.
    }
  }

  @override
  Widget build(BuildContext context) {
    return NotificationScope(unread: _unread, child: widget.child);
  }
}
