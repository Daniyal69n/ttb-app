import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opsdesk/core/network/api_client.dart';
import 'package:opsdesk/features/auth/services/android_device_identity_service.dart';
import 'package:opsdesk/features/auth/services/device_identity_factory.dart';
import 'package:opsdesk/features/auth/services/ios_device_identity_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.ttb.opsdesk/device_identity');

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test(
    'iOS identity delegates key export and signing to its native channel',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final challenge = List.filled(64, 'a').join();
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return switch (call.method) {
              'publicKey' => 'ios-public-key',
              'signChallenge' => 'ios-signature',
              _ => null,
            };
          });

      const service = IosDeviceIdentityService();
      expect(service.platform, 'ios');
      expect(await service.publicKey(), 'ios-public-key');
      expect(await service.signChallenge(challenge), 'ios-signature');
      expect(calls.map((call) => call.method), ['publicKey', 'signChallenge']);
      expect(calls.last.arguments, {'challenge': challenge});
    },
  );

  test(
    'Android identity keeps using the existing native channel contract',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            return switch (call.method) {
              'publicKey' => 'android-public-key',
              'signChallenge' => 'android-signature',
              _ => null,
            };
          });

      const service = AndroidDeviceIdentityService();
      expect(service.platform, 'android');
      expect(await service.publicKey(), 'android-public-key');
      expect(
        await service.signChallenge(List.filled(64, 'b').join()),
        'android-signature',
      );
    },
  );

  test('unsupported platforms fail closed with an explicit error', () async {
    final service = createPlatformDeviceIdentityService(
      platform: TargetPlatform.windows,
    );

    expect(service.platform, 'unsupported');
    await expectLater(service.publicKey(), throwsA(isA<ApiException>()));
  });
}
