import '../../../core/network/api_client.dart';

Future<String> browserDeviceId() => _unsupported();

Future<String?> storedCredentialId() async => null;

Future<String> createCredential(Map<String, dynamic> options) =>
    _unsupported();

Future<String> getAssertion(Map<String, dynamic> options) => _unsupported();

Future<void> saveCredentialId(String credentialId) => _unsupported();

Future<void> clearCredentialId() => _unsupported();

Future<T> _unsupported<T>() => Future<T>.error(
  const ApiException('Browser passkeys are available only in the web app.'),
);
