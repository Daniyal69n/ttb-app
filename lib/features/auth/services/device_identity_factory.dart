import 'package:flutter/foundation.dart';

import '../../../core/network/api_client.dart';
import 'android_device_identity_service.dart';
import 'ios_device_identity_service.dart';
import 'web_device_identity_service.dart';

DeviceIdentityService createPlatformDeviceIdentityService({
  TargetPlatform? platform,
}) {
  if (kIsWeb) return const WebDeviceIdentityService();
  return switch (platform ?? defaultTargetPlatform) {
    TargetPlatform.android => const AndroidDeviceIdentityService(),
    TargetPlatform.iOS => const IosDeviceIdentityService(),
    _ => const UnsupportedDeviceIdentityService(),
  };
}

class PlatformDeviceIdentityService implements DeviceIdentityService {
  const PlatformDeviceIdentityService();

  DeviceIdentityService get _delegate => createPlatformDeviceIdentityService();

  @override
  String get platform => _delegate.platform;

  @override
  Future<String> publicKey() => _delegate.publicKey();

  @override
  Future<String> signChallenge(String challenge) =>
      _delegate.signChallenge(challenge);
}

class UnsupportedDeviceIdentityService implements DeviceIdentityService {
  const UnsupportedDeviceIdentityService();

  @override
  String get platform => 'unsupported';

  @override
  Future<String> publicKey() => _unsupported();

  @override
  Future<String> signChallenge(String challenge) => _unsupported();

  Future<String> _unsupported() async {
    throw const ApiException(
      'Secure device binding is not supported on this platform.',
    );
  }
}
