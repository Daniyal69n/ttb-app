import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../../core/network/api_client.dart';
import 'device_identity_service.dart';

export 'device_identity_service.dart';

class AndroidDeviceIdentityService implements DeviceIdentityService {
  const AndroidDeviceIdentityService();

  static const _channel = MethodChannel('com.ttb.opsdesk/device_identity');

  @override
  String get platform => 'android';

  @override
  Future<String> publicKey() async {
    _requireAndroid();
    try {
      final key = await _channel.invokeMethod<String>('publicKey');
      if (key == null || key.isEmpty) {
        throw const ApiException('Android did not return a device public key.');
      }
      return key;
    } on PlatformException catch (error) {
      throw ApiException(
        'Could not access the secure device key: ${error.message ?? error.code}',
      );
    } on MissingPluginException {
      throw const ApiException(
        'Android secure device identity is unavailable.',
      );
    }
  }

  @override
  Future<String> signChallenge(String challenge) async {
    _requireAndroid();
    try {
      final signature = await _channel.invokeMethod<String>('signChallenge', {
        'challenge': challenge,
      });
      if (signature == null || signature.isEmpty) {
        throw const ApiException('Android did not sign the device challenge.');
      }
      return signature;
    } on PlatformException catch (error) {
      throw ApiException(
        'Could not sign the secure device challenge: '
        '${error.message ?? error.code}',
      );
    } on MissingPluginException {
      throw const ApiException('Android secure device signing is unavailable.');
    }
  }

  void _requireAndroid() {
    if (defaultTargetPlatform != TargetPlatform.android) {
      throw const ApiException(
        'Secure device binding is currently supported on Android only.',
      );
    }
  }
}
