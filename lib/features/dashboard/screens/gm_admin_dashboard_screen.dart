import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/routes/app_routes.dart';
import '../../auth/models/auth_session.dart';
import 'my_issued_items_screen.dart';
import '../widgets/notification_popup_host.dart';
import '../widgets/extra_duties_card.dart';
import '../widgets/open_session_location_keeper.dart';

class GmAdminDashboardScreen extends StatelessWidget {
  const GmAdminDashboardScreen({
    super.key,
    required this.session,
  });

  final AuthSession session;

  @override
  Widget build(BuildContext context) {
    if (session.user.role != UserRole.gmAdministrator) {
      return const Scaffold(
        backgroundColor: AppColors.black,
        body: Center(
          child: Text(
            'GM access is required.',
            style: TextStyle(color: AppColors.white),
          ),
        ),
      );
    }

    return OpenSessionLocationKeeper(
      child: NotificationPopupHost(
      child: Scaffold(
      backgroundColor: AppColors.black,
      appBar: AppBar(
        title: const Text('Duties'),
        backgroundColor: AppColors.darkSurface,
        actions: [
          NotificationBellButton(
            onPressed: () => Navigator.of(
              context,
            ).pushNamed(AppRoutes.notifications, arguments: session),
          ),
          IconButton(
            tooltip: 'Sign out',
            onPressed: () => Navigator.of(
              context,
            ).pushNamedAndRemoveUntil('/login', (_) => false),
            icon: const Icon(Icons.logout_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Text(
            'Welcome, ${session.user.displayName ?? 'GM'}',
            style: const TextStyle(
              color: AppColors.white,
              fontSize: 22,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Duties appear here only after the CEO turns them on.',
            style: TextStyle(color: AppColors.white.withValues(alpha: 0.62)),
          ),
          const SizedBox(height: 20),
          ExtraDutiesCard(session: session),
          _GmFeatureCard(
            icon: Icons.inventory_2_outlined,
            title: 'My issued items',
            subtitle: 'Items issued to your account',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const MyIssuedItemsScreen(),
              ),
            ),
          ),
          const SizedBox(height: 12),
          _GmFeatureCard(
            icon: Icons.assignment_outlined,
            title: 'Daily Work Reports',
            subtitle: 'Submit your own daily work report',
            onTap: () => Navigator.of(
              context,
            ).pushNamed(AppRoutes.dailyWorkReports, arguments: session),
          ),
          const SizedBox(height: 12),
          _GmFeatureCard(
            icon: Icons.notifications_none_rounded,
            title: 'Notifications',
            subtitle: 'Review account, leave, and device updates',
            onTap: () => Navigator.of(
              context,
            ).pushNamed(AppRoutes.notifications, arguments: session),
          ),
          const SizedBox(height: 12),
          _GmFeatureCard(
            icon: Icons.fingerprint_rounded,
            title: 'My Staff Attendance',
            subtitle: 'GPS check-in/out, monthly calendar, and history',
            onTap: () => Navigator.of(
              context,
            ).pushNamed(AppRoutes.staffAttendance, arguments: session),
          ),
          const SizedBox(height: 18),
          const _GmBackendNotice(),
        ],
      ),
    ),
    ),
    );
  }

}

class _GmFeatureCard extends StatelessWidget {
  const _GmFeatureCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
    color: AppColors.darkSurface,
    child: ListTile(
      leading: CircleAvatar(
        backgroundColor: AppColors.primaryPurple.withValues(alpha: 0.2),
        child: Icon(icon, color: AppColors.primaryPurple),
      ),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: onTap,
    ),
  );
}

class _GmBackendNotice extends StatelessWidget {
  const _GmBackendNotice();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: const Color(0x22FFB454),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: const Color(0x66FFB454)),
    ),
    child: const Text(
      'Attendance and leave records are loaded from the server. GPS is '
      'captured only when staff check in or out.',
      style: TextStyle(color: Color(0xFFFFD18B), fontSize: 12),
    ),
  );
}
