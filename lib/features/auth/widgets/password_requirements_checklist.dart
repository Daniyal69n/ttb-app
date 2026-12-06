import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../utils/password_policy.dart';

class PasswordRequirementsChecklist extends StatelessWidget {
  const PasswordRequirementsChecklist({super.key, required this.password});

  final String password;

  @override
  Widget build(BuildContext context) {
    final requirements = PasswordPolicy.evaluate(password);
    final checks = [
      (
        id: 'length',
        label: '8–30 characters',
        satisfied: requirements.minimumLength && requirements.maximumLength,
      ),
      (
        id: 'uppercase',
        label: 'One uppercase letter (A–Z)',
        satisfied: requirements.uppercase,
      ),
      (
        id: 'lowercase',
        label: 'One lowercase letter (a–z)',
        satisfied: requirements.lowercase,
      ),
      (
        id: 'numeric',
        label: 'One number (0–9)',
        satisfied: requirements.numeric,
      ),
      (
        id: 'special-character',
        label: r'One special character (!@#$%^&*)',
        satisfied: requirements.specialCharacter,
      ),
    ];

    return Padding(
      padding: const EdgeInsets.only(left: 4, top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final check in checks)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 1),
              child: Row(
                children: [
                  Icon(
                    key: ValueKey('password-requirement-${check.id}'),
                    check.satisfied
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 14,
                    color: check.satisfied
                        ? const Color(0xFF8FE3A0)
                        : AppColors.white.withValues(alpha: 0.52),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      check.label,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: check.satisfied
                            ? AppColors.white.withValues(alpha: 0.88)
                            : AppColors.white.withValues(alpha: 0.58),
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
