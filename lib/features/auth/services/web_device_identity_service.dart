import 'dart:convert';

import '../../../core/network/api_client.dart';
import 'device_identity_service.dart';
import 'web_authn_bridge.dart' as browser;

class WebDeviceIdentityService implements DeviceIdentityService {
  const WebDeviceIdentityService();

  @override
  String get platform => 'web';

  Future<String?> storedCredentialId() => browser.storedCredentialId();

  Future<Map<String, dynamic>> createPasskey(
    Map<String, dynamic> options,
  ) async => _decode(await browser.createCredential(options));

  Future<Map<String, dynamic>> getPasskeyAssertion(
    Map<String, dynamic> options,
  ) async => _decode(await browser.getAssertion(options));

  Future<void> saveCredentialId(String credentialId) =>
      browser.saveCredentialId(credentialId);

  Future<void> clearCredentialId() => browser.clearCredentialId();

  @override
  Future<String> publicKey() => _unsupported();

  @override
  Future<String> signChallenge(String challenge) => _unsupported();

  Map<String, dynamic> _decode(String response) {
    final decoded = jsonDecode(response);
    if (decoded is! Map) {
      throw const ApiException('The browser returned an invalid passkey response.');
    }
    final result = Map<String, dynamic>.from(decoded);
    if (result['ok'] != true) {
      final name = result['name'];
      final message = switch (name) {
        'NotAllowedError' => 'The passkey prompt was cancelled or timed out.',
        'NotSupportedError' => 'This browser does not support local passkeys.',
        'SecurityError' => 'Browser passkeys require a secure HTTPS website.',
        _ => 'The browser could not complete passkey authentication.',
      };
      throw ApiException(message, code: 'PASSKEY_PROMPT_FAILED');
    }
    final credential = result['credential'];
    if (credential is! Map) {
      throw const ApiException('The browser returned an invalid passkey response.');
    }
    return Map<String, dynamic>.from(credential);
  }

  Future<String> _unsupported() => Future<String>.error(
    const ApiException('Browser sign-in uses a WebAuthn passkey.'),
  );
}
