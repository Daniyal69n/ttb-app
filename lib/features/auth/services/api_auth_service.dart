import '../../../core/network/api_client.dart';
import '../models/auth_session.dart';
import 'auth_service.dart';

class ApiAuthService implements AuthService {
  const ApiAuthService();

  static UserRole _role(String role) => switch (role) {
    'Employee' => UserRole.employee,
    'GM Admin' => UserRole.gmAdministrator,
    'Tentative Sheet Admin' => UserRole.administrator,
    'Store Keeper' => UserRole.storeKeeper,
    'CEO Super Admin' => UserRole.ceoSuperAdmin,
    _ => UserRole.employee,
  };

  @override
  Future<AuthSession?> getCurrentSession() async {
    try {
      final response = await ApiClient.instance.get('/auth/me');
      final data = response['data'] as Map<String, dynamic>;
      return AuthSession(
        user: AuthUser(
          id: data['_id'] as String,
          email: data['email'] as String,
          displayName: data['fullName'] as String?,
          role: _role(data['role'] as String),
        ),
      );
    } on ApiException {
      return null;
    }
  }

  @override
  Future<AuthSession> signIn({
    required String identifier,
    required String password,
    required bool rememberMe,
  }) async {
    final deviceId = await ApiClient.instance.deviceIdentifier();
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
      final response = await ApiClient.instance.post('/auth/login', {
        'identifier': identifier,
        'password': password,
        'publicKey': deviceId,
        'deviceModel': ApiClient.instance.deviceModel,
        'platform': ApiClient.instance.platform,
      });
      final data = response['data'] as Map<String, dynamic>;
      if (data['deviceEnrollmentRequired'] == true) {
        if (data['status'] == 'Approved' && attempt == 0) continue;
        throw const AuthException('Device enrollment request submitted. Awaiting approval.');
      }
      await ApiClient.instance.saveTokens(
        data['accessToken'] as String,
        data['refreshToken'] as String,
      );
      final user = data['user'] as Map<String, dynamic>;
      return AuthSession(
        user: AuthUser(
          id: user['id'] as String,
          email: user['email'] as String? ?? '',
          displayName: user['name'] as String?,
          role: _role(user['role'] as String),
        ),
      );
      } on ApiException catch (error) {
        throw AuthException(error.message);
      }
    }
    throw const AuthException('Could not complete device enrollment.');
  }

  @override
  Future<void> sendPasswordResetEmail({required String email}) async {
    throw const AuthException('Password reset must be requested through the configured backend workflow.');
  }

  @override
  Future<void> signOut() async {
    try {
      await ApiClient.instance.post('/auth/logout', {}, authenticated: true);
    } on ApiException {
      // Local sign-out must still succeed when the session is already invalid.
    }
    await ApiClient.instance.clearTokens();
  }
}
