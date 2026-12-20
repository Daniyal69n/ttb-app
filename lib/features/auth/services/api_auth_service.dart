import 'package:flutter/foundation.dart';

import '../../../core/network/api_client.dart';
import '../models/auth_session.dart';
import 'auth_service.dart';
import 'device_identity_factory.dart';
import 'device_identity_service.dart';
import 'web_device_identity_service.dart';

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
    final photo = profile['photo'];
    final photoUrl = photo is Map && photo['secureUrl'] is String
        ? photo['secureUrl'] as String
        : null;
    return AuthUser(
      id: (data['_id'] ?? data['id']) as String,
      employeeId: data['employeeId'] as String?,
      email: data['email'] as String,
      displayName: (data['fullName'] ?? data['name']) as String?,
      role: _role(data['role'] as String),
      authorities: {
        for (final item in data['grantedAuthorities'] is List
            ? data['grantedAuthorities'] as List
            : const [])
          if (item is String) item,
      },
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
        photoUrl: photoUrl,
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
      if (kIsWeb && apiHostIsDeviceLocal(ApiClient.instance.baseUrl)) {
        final response = await ApiClient.instance.post('/auth/dev-login', {
          'identifier': identifier,
          'password': password,
        });
        return _completeSignIn(response);
      }
      final identityService = deviceIdentityService;
      final webIdentity = identityService is WebDeviceIdentityService
          ? identityService
          : kIsWeb
          ? const WebDeviceIdentityService()
          : null;
      if (webIdentity != null) {
        return await _signInWithPasskey(
          webIdentity,
          identifier: identifier,
          password: password,
        );
      }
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
      return _completeSignIn(response);
    } on ApiException catch (error) {
      throw AuthException(error.message);
    }
  }

  Future<AuthSession> _signInWithPasskey(
    WebDeviceIdentityService identityService, {
    required String identifier,
    required String password,
  }) async {
    final credentialId = await identityService.storedCredentialId();
    if (credentialId != null) {
      try {
        final optionsResponse = await ApiClient.instance.post(
          '/auth/webauthn/login/options',
          {
            'identifier': identifier,
            'password': password,
            'credentialId': credentialId,
          },
        );
        final optionsData = _responseData(optionsResponse);
        if (optionsData['deviceEnrollmentRequired'] == true) {
          throw const AuthException(
            'This browser device is awaiting approval.',
          );
        }
        final options = _responseMap(optionsData['options']);
        final challengeId = optionsData['challengeId'];
        if (challengeId is! String) {
          throw const ApiException('The passkey challenge response was invalid.');
        }
        final assertion = await identityService.getPasskeyAssertion(options);
        final response = await ApiClient.instance.post(
          '/auth/webauthn/login/verify',
          {
            'identifier': identifier,
            'password': password,
            'challengeId': challengeId,
            'credential': assertion,
          },
        );
        return _completeSignIn(response);
      } on ApiException catch (error) {
        if (error.code != 'WEBAUTHN_CREDENTIAL_NOT_FOUND') rethrow;
        await identityService.clearCredentialId();
      }
    }

    final optionsResponse = await ApiClient.instance.post(
      '/auth/webauthn/register/options',
      {'identifier': identifier, 'password': password},
    );
    final optionsData = _responseData(optionsResponse);
    final challengeId = optionsData['challengeId'];
    if (challengeId is! String) {
      throw const ApiException('The passkey enrollment response was invalid.');
    }
    final options = _responseMap(optionsData['options']);
    final credential = await identityService.createPasskey(options);
    final newCredentialId = credential['id'];
    if (newCredentialId is! String || newCredentialId.isEmpty) {
      throw const ApiException('The browser did not return a passkey ID.');
    }
    await identityService.saveCredentialId(newCredentialId);
    final response = await ApiClient.instance.post(
      '/auth/webauthn/register/verify',
      {
        'identifier': identifier,
        'password': password,
        'challengeId': challengeId,
        'deviceModel': ApiClient.instance.deviceModel,
        'credential': credential,
      },
    );
    return _completeSignIn(response);
  }

  Future<AuthSession> _completeSignIn(
    Map<String, dynamic> response,
  ) async {
    final data = _responseData(response);
    if (data['deviceEnrollmentRequired'] == true) {
      throw const AuthException(
        'Device enrollment request submitted. Awaiting approval.',
      );
    }
    final accessToken = data['accessToken'];
    final refreshToken = data['refreshToken'];
    final userData = data['user'];
    if (accessToken is! String ||
        refreshToken is! String ||
        userData is! Map) {
      throw const ApiException('The sign-in response was invalid.');
    }
    await ApiClient.instance.saveTokens(accessToken, refreshToken);
    return AuthSession(
      user: _user(Map<String, dynamic>.from(userData)),
    );
  }

  Map<String, dynamic> _responseData(Map<String, dynamic> response) {
    final data = response['data'];
    if (data is! Map) {
      throw const ApiException('The authentication response was invalid.');
    }
    return Map<String, dynamic>.from(data);
  }

  Map<String, dynamic> _responseMap(Object? value) {
    if (value is! Map) {
      throw const ApiException('The passkey options were invalid.');
    }
    return Map<String, dynamic>.from(value);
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
