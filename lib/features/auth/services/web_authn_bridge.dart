import 'web_authn_bridge_stub.dart'
    if (dart.library.js_interop) 'web_authn_bridge_web.dart' as bridge;

Future<String> browserDeviceId() => bridge.browserDeviceId();

Future<String?> storedCredentialId() => bridge.storedCredentialId();

Future<String> createCredential(Map<String, dynamic> options) =>
    bridge.createCredential(options);

Future<String> getAssertion(Map<String, dynamic> options) =>
    bridge.getAssertion(options);

Future<void> saveCredentialId(String credentialId) =>
    bridge.saveCredentialId(credentialId);

Future<void> clearCredentialId() => bridge.clearCredentialId();
