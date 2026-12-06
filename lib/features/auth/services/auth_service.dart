import '../models/auth_session.dart';

abstract interface class AuthService {
  Future<AuthSession?> getCurrentSession();

  Future<AuthSession> signIn({
    required String identifier,
    required String password,
    required bool rememberMe,
  });

  Future<void> sendPasswordResetEmail({required String email});

  Future<void> signOut();
}

class AuthException implements Exception {
  const AuthException(this.message);

  final String message;

  @override
  String toString() => message;
}

class AuthNotConfiguredException extends AuthException {
  const AuthNotConfiguredException()
    : super('Authentication is not configured yet.');
}

class PasswordRecoveryNotConfiguredException extends AuthException {
  const PasswordRecoveryNotConfiguredException()
    : super('Password recovery is not configured yet.');
}
