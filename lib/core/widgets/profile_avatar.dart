import 'package:flutter/material.dart';

import '../constants/app_colors.dart';

class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({super.key, this.photoUrl, this.radius = 25});

  final String? photoUrl;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final url = photoUrl?.trim();
    final hasPhoto =
        url != null &&
        (url.startsWith('http://') || url.startsWith('https://'));
    return CircleAvatar(
      radius: radius,
      backgroundColor: AppColors.primaryPurple,
      foregroundColor: AppColors.white,
      child: hasPhoto
          ? ClipOval(
              child: Image.network(
                url,
                width: radius * 2,
                height: radius * 2,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) =>
                    Icon(Icons.person_outline_rounded, size: radius),
              ),
            )
          : Icon(Icons.person_outline_rounded, size: radius),
    );
  }
}
