import '../models/auth_session.dart';
import 'auth_service.dart';

class UnconfiguredAuthService implements AuthService {
  const UnconfiguredAuthService();

  @override
  Future<AuthSession?> getCurrentSession() {
    throw const AuthNotConfiguredException();
  }

  @override
  Future<AuthSession> signIn({
    required String identifier,
    required String password,
    required bool rememberMe,
  }) {
    throw const AuthNotConfiguredException();
  }

  @override
  Future<void> sendPasswordResetEmail({required String email}) {
    throw const PasswordRecoveryNotConfiguredException();
  }

  @override
  Future<void> signOut() {
    throw const AuthNotConfiguredException();
  }
}
