import 'package:flutter/material.dart';

import '../constants/app_colors.dart';

class AppFooter extends StatelessWidget {
  const AppFooter({super.key});

  @override
  Widget build(BuildContext context) {
    final sloganStyle = TextStyle(
      color: AppColors.white.withValues(alpha: 0.52),
      fontSize: 9,
      fontWeight: FontWeight.w600,
      letterSpacing: 1.1,
    );
    final detailStyle = TextStyle(
      color: AppColors.white.withValues(alpha: 0.42),
      fontSize: 9,
      fontWeight: FontWeight.w500,
      letterSpacing: 0.8,
    );

    return Column(
      children: [
        Text(
          'INTEGRITY  |  QUALITY  |  COMMITMENT',
          textAlign: TextAlign.center,
          style: sloganStyle,
        ),
        const SizedBox(height: 8),
        Text(
          'POWERED BY DK TECHNOLOGIES',
          textAlign: TextAlign.center,
          style: detailStyle,
        ),
        const SizedBox(height: 6),
        Text(
          'VERSION 1.0.0',
          textAlign: TextAlign.center,
          style: detailStyle,
        ),
      ],
    );
  }
}
