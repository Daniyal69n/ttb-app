import 'dart:convert';
import 'dart:js_interop';

@JS('window.opsdeskWebAuthn.getBrowserDeviceId')
external JSString _getBrowserDeviceId();

@JS('window.opsdeskWebAuthn.getCredentialId')
external JSString? _getCredentialId();

@JS('window.opsdeskWebAuthn.createCredential')
external JSPromise<JSString> _createCredential(JSString options);

@JS('window.opsdeskWebAuthn.getAssertion')
external JSPromise<JSString> _getAssertion(JSString options);

@JS('window.opsdeskWebAuthn.saveCredentialId')
external void _saveCredentialId(JSString credentialId);

@JS('window.opsdeskWebAuthn.clearCredentialId')
external void _clearCredentialId();

Future<String> browserDeviceId() async => _getBrowserDeviceId().toDart;

Future<String?> storedCredentialId() async => _getCredentialId()?.toDart;

Future<String> createCredential(Map<String, dynamic> options) async =>
    (await _createCredential(jsonEncode(options).toJS).toDart).toDart;

Future<String> getAssertion(Map<String, dynamic> options) async =>
    (await _getAssertion(jsonEncode(options).toJS).toDart).toDart;

Future<void> saveCredentialId(String credentialId) async =>
    _saveCredentialId(credentialId.toJS);

Future<void> clearCredentialId() async => _clearCredentialId();
