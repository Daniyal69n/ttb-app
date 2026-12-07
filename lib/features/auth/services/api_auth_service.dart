import '../../../core/network/api_client.dart';
import '../models/auth_session.dart';
import 'auth_service.dart';
import 'device_identity_factory.dart';
import 'device_identity_service.dart';

class ApiAuthService implements AuthService {
  const ApiAuthService({
    this.deviceIdentityService = const PlatformDeviceIdentityService(),
  });

  final DeviceIdentityService deviceIdentityService;

  static UserRole _role(String role) => switch (role) {
    'Employee' => UserRole.employee,
    'GM Admin' => UserRole.gmAdministrator,
    'Tentative Sheet Admin' => UserRole.administrator,
    'Store Keeper' => UserRole.storeKeeper,
    'CEO Super Admin' => UserRole.ceoSuperAdmin,
    _ => UserRole.employee,
  };

  static AuthUser _user(Map<String, dynamic> data) {
    final rawProfile = data['profile'];
    final profile = rawProfile is Map
        ? Map<String, dynamic>.from(rawProfile)
        : const <String, dynamic>{};
    final dateOfBirth = profile['dateOfBirth'];
    final parsedDateOfBirth = dateOfBirth is String
        ? DateTime.tryParse(dateOfBirth)
        : null;
    return AuthUser(
      id: (data['_id'] ?? data['id']) as String,
      employeeId: data['employeeId'] as String?,
      email: data['email'] as String,
      displayName: (data['fullName'] ?? data['name']) as String?,
      role: _role(data['role'] as String),
      profile: EmployeeProfile(
        phoneNumber: data['phone'] as String?,
        department: profile['department'] as String?,
        jobTitle: profile['jobTitle'] as String?,
        supervisorName: profile['supervisorName'] as String?,
        dateOfBirth: parsedDateOfBirth == null
            ? null
            : DateTime(
                parsedDateOfBirth.year,
                parsedDateOfBirth.month,
                parsedDateOfBirth.day,
              ),
        address: profile['address'] as String?,
        emergencyContactName: profile['emergencyContactName'] as String?,
        emergencyContactPhone: profile['emergencyContactPhone'] as String?,
      ),
    );
  }

  @override
  Future<AuthSession?> getCurrentSession() async {
    try {
      final response = await ApiClient.instance.get('/auth/me');
      final data = response['data'] as Map<String, dynamic>;
      return AuthSession(user: _user(data));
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
    try {
      final identityService = deviceIdentityService;
      final publicKey = await identityService.publicKey();
      final challengeResponse = await ApiClient.instance.post(
        '/auth/device/challenge',
        {'publicKey': publicKey, 'platform': identityService.platform},
      );
      final challengeData = challengeResponse['data'];
      if (challengeData is! Map ||
          challengeData['challengeId'] is! String ||
          challengeData['challenge'] is! String) {
        throw const ApiException('The device challenge response was invalid.');
      }
      final challengeId = challengeData['challengeId'] as String;
      final challenge = challengeData['challenge'] as String;
      final signature = await identityService.signChallenge(challenge);
      final response = await ApiClient.instance.post('/auth/login', {
        'identifier': identifier,
        'password': password,
        'publicKey': publicKey,
        'challengeId': challengeId,
        'signature': signature,
        'deviceModel': ApiClient.instance.deviceModel,
        'platform': identityService.platform,
      });
      final data = response['data'] as Map<String, dynamic>;
      if (data['deviceEnrollmentRequired'] == true) {
        throw const AuthException(
          'Device enrollment request submitted. Awaiting approval.',
        );
      }
      await ApiClient.instance.saveTokens(
        data['accessToken'] as String,
        data['refreshToken'] as String,
      );
      final user = data['user'] as Map<String, dynamic>;
      return AuthSession(user: _user(user));
    } on ApiException catch (error) {
      throw AuthException(error.message);
    }
  }

  @override
  Future<void> sendPasswordResetEmail({required String email}) async {
    throw const AuthException(
      'Password reset must be requested through the configured backend workflow.',
    );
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
