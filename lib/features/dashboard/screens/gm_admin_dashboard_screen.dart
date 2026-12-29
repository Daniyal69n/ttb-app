import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/widgets/profile_avatar.dart';
import '../../auth/models/auth_session.dart';
import 'my_issued_items_screen.dart';
import '../widgets/notification_popup_host.dart';
import '../widgets/extra_duties_card.dart';
import '../widgets/open_session_location_keeper.dart';

class GmAdminDashboardScreen extends StatelessWidget {
  const GmAdminDashboardScreen({super.key, required this.session});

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
              Row(
                children: [
                  ProfileAvatar(photoUrl: session.user.profile.photoUrl),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      'Welcome, ${session.user.displayName ?? 'GM'}',
                      style: const TextStyle(
                        color: AppColors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Duties appear here only after the Director turns them on.',
                style: TextStyle(
                  color: AppColors.white.withValues(alpha: 0.62),
                ),
              ),
              const SizedBox(height: 20),
              ExtraDutiesCard(session: session),
              GridView.count(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: 3,
                mainAxisSpacing: 10,
                crossAxisSpacing: 8,
                childAspectRatio: 0.82,
                children: [
                  _GmAppTile(
                    icon: Icons.inventory_2_outlined,
                    title: 'My issued items',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const MyIssuedItemsScreen(),
                      ),
                    ),
                  ),
                  _GmAppTile(
                    icon: Icons.assignment_outlined,
                    title: 'Daily Work Reports',
                    onTap: () => Navigator.of(context).pushNamed(
                      AppRoutes.dailyWorkReports,
                      arguments: session,
                    ),
                  ),
                  _GmAppTile(
                    icon: Icons.notifications_none_rounded,
                    title: 'Notifications',
                    onTap: () => Navigator.of(context).pushNamed(
                      AppRoutes.notifications,
                      arguments: session,
                    ),
                  ),
                  _GmAppTile(
                    icon: Icons.fingerprint_rounded,
                    title: 'My Staff Attendance',
                    onTap: () => Navigator.of(context).pushNamed(
                      AppRoutes.staffAttendance,
                      arguments: session,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GmAppTile extends StatelessWidget {
  const _GmAppTile({
    required this.icon,
    required this.title,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(16),
    child: Column(
      children: [
        Container(
          width: 58,
          height: 58,
          decoration: BoxDecoration(
            color: AppColors.primaryPurple.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Icon(icon, color: AppColors.primaryPurple, size: 28),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: Text(
            title,
            textAlign: TextAlign.center,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppColors.white,
              fontSize: 12,
              height: 1.2,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}
