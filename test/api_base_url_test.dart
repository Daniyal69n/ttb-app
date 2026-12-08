import 'package:flutter_test/flutter_test.dart';
import 'package:opsdesk/core/network/api_client.dart';

void main() {
  test('release builds use the Railway HTTPS API', () {
    final url = resolveApiBaseUrl(fromEnvironment: '', isRelease: true);

    expect(url, productionApiBaseUrl);
    expect(url, startsWith('https://'));
    expect(apiHostIsDeviceLocal(url), isFalse);
  });

  test('release builds ignore emulator and localhost overrides', () {
    for (final override in [
      'http://10.0.2.2:5000',
      'http://localhost:5000',
      'http://127.0.0.1:5000',
    ]) {
      final url = resolveApiBaseUrl(fromEnvironment: override, isRelease: true);
      expect(url, productionApiBaseUrl, reason: override);
    }
  });

  test('debug builds keep the emulator host unless given a real API', () {
    expect(
      resolveApiBaseUrl(fromEnvironment: '', isRelease: false, isWeb: false),
      emulatorApiBaseUrl,
    );
    expect(
      resolveApiBaseUrl(
        fromEnvironment: 'http://192.168.1.20:5000',
        isRelease: false,
        isWeb: false,
      ),
      'http://192.168.1.20:5000',
    );
  });

  test('an explicit public API still overrides a release build', () {
    const staging = 'https://staging.example.test';
    expect(
      resolveApiBaseUrl(fromEnvironment: staging, isRelease: true),
      staging,
    );
  });
}
