import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../../core/network/api_client.dart';
import 'device_identity_service.dart';

class IosDeviceIdentityService implements DeviceIdentityService {
  const IosDeviceIdentityService();

  static const _channel = MethodChannel('com.ttb.opsdesk/device_identity');

  @override
  String get platform => 'ios';

  @override
  Future<String> publicKey() async {
    _requireIOS();
    try {
      final key = await _channel.invokeMethod<String>('publicKey');
      if (key == null || key.isEmpty) {
        throw const ApiException('iOS did not return a device public key.');
      }
      return key;
    } on PlatformException catch (error) {
      throw ApiException(
        'Could not access the Secure Enclave device key: '
        '${error.message ?? error.code}',
      );
    } on MissingPluginException {
      throw const ApiException('iOS secure device identity is unavailable.');
    }
  }

  @override
  Future<String> signChallenge(String challenge) async {
    _requireIOS();
    try {
      final signature = await _channel.invokeMethod<String>('signChallenge', {
        'challenge': challenge,
      });
      if (signature == null || signature.isEmpty) {
        throw const ApiException('iOS did not sign the device challenge.');
      }
      return signature;
    } on PlatformException catch (error) {
      throw ApiException(
        'Could not sign the secure device challenge: '
        '${error.message ?? error.code}',
      );
    } on MissingPluginException {
      throw const ApiException('iOS secure device signing is unavailable.');
    }
  }

  void _requireIOS() {
    if (defaultTargetPlatform != TargetPlatform.iOS) {
      throw const ApiException(
        'Secure device binding is currently supported on iOS only.',
      );
    }
  }
}
