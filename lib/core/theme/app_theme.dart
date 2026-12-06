import 'package:flutter/material.dart';

import '../constants/app_colors.dart';

abstract final class AppTheme {
  static final dark = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: AppColors.black,
    colorScheme: ColorScheme.fromSeed(
      seedColor: AppColors.primaryPurple,
      brightness: Brightness.dark,
    ).copyWith(
      primary: AppColors.primaryPurple,
      secondary: AppColors.deepPurple,
      surface: AppColors.darkSurface,
    ),
  );
}
