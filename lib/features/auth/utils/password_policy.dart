class PasswordRequirements {
  const PasswordRequirements({
    required this.minimumLength,
    required this.maximumLength,
    required this.uppercase,
    required this.lowercase,
    required this.numeric,
    required this.specialCharacter,
  });

  final bool minimumLength;
  final bool maximumLength;
  final bool uppercase;
  final bool lowercase;
  final bool numeric;
  final bool specialCharacter;

  bool get allSatisfied =>
      minimumLength &&
      maximumLength &&
      uppercase &&
      lowercase &&
      numeric &&
      specialCharacter;
}

abstract final class PasswordPolicy {
  static const minimumLength = 8;
  static const maximumLength = 30;

  static final _uppercasePattern = RegExp(r'[A-Z]');
  static final _lowercasePattern = RegExp(r'[a-z]');
  static final _numericPattern = RegExp(r'[0-9]');
  static final _specialCharacterPattern = RegExp(r'[!@#$%^&*]');

  static PasswordRequirements evaluate(String password) {
    return PasswordRequirements(
      minimumLength: password.length >= minimumLength,
      maximumLength: password.length <= maximumLength,
      uppercase: _uppercasePattern.hasMatch(password),
      lowercase: _lowercasePattern.hasMatch(password),
      numeric: _numericPattern.hasMatch(password),
      specialCharacter: _specialCharacterPattern.hasMatch(password),
    );
  }

  static String? validateRegistration(String? password) {
    if (password == null || password.isEmpty) {
      return 'Create a password.';
    }
    if (!evaluate(password).allSatisfied) {
      return 'Password must be 8–30 characters and meet all requirements below.';
    }
    return null;
  }
}
