import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import 'auth_text_field.dart';

class AuthPasswordField extends StatefulWidget {
  const AuthPasswordField({
    super.key,
    required this.controller,
    required this.label,
    required this.hint,
    required this.validator,
    this.formFieldKey,
    this.focusNode,
    this.textInputAction,
    this.onFieldSubmitted,
    this.autofillHints,
    this.visibilityLabel = 'password',
    this.autovalidateMode,
  });

  final TextEditingController controller;
  final String label;
  final String hint;
  final FormFieldValidator<String> validator;
  final Key? formFieldKey;
  final FocusNode? focusNode;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onFieldSubmitted;
  final Iterable<String>? autofillHints;
  final String visibilityLabel;
  final AutovalidateMode? autovalidateMode;

  @override
  State<AuthPasswordField> createState() => _AuthPasswordFieldState();
}

class _AuthPasswordFieldState extends State<AuthPasswordField> {
  bool _isVisible = false;

  @override
  Widget build(BuildContext context) {
    return AuthTextField(
      formFieldKey: widget.formFieldKey,
      controller: widget.controller,
      focusNode: widget.focusNode,
      label: widget.label,
      hint: widget.hint,
      prefixIcon: Icons.lock_outline_rounded,
      keyboardType: TextInputType.visiblePassword,
      textInputAction: widget.textInputAction,
      obscureText: !_isVisible,
      autofillHints: widget.autofillHints,
      autovalidateMode: widget.autovalidateMode,
      validator: widget.validator,
      onFieldSubmitted: widget.onFieldSubmitted,
      suffixIcon: IconButton(
        tooltip: _isVisible
            ? 'Hide ${widget.visibilityLabel}'
            : 'Show ${widget.visibilityLabel}',
        onPressed: () => setState(() => _isVisible = !_isVisible),
        icon: Icon(
          _isVisible ? Icons.visibility_off : Icons.visibility,
          color: AppColors.white.withValues(alpha: 0.65),
        ),
      ),
    );
  }
}
