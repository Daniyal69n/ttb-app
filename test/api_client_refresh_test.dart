import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:opsdesk/core/network/api_client.dart';

class _MemoryTokenStore implements ApiTokenStore {
  final Map<String, String> values = {
    'ttb_access_token': 'access-old',
    'ttb_refresh_token': 'refresh-old',
  };

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}

Future<void> _respond(
  HttpRequest request,
  int statusCode,
  Map<String, Object?> body,
) async {
  request.response
    ..statusCode = statusCode
    ..headers.contentType = ContentType.json
    ..write(jsonEncode(body));
  await request.response.close();
}

Future<HttpServer> _server(
  Future<void> Function(HttpRequest request) handle,
) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  unawaited(server.forEach(handle));
  return server;
}

void main() {
  test('a transient refresh failure preserves the saved session', () async {
    final server = await _server((request) async {
      if (request.uri.path == '/api/protected') {
        await _respond(request, 401, {
          'success': false,
          'error': {'message': 'Access token expired', 'code': 'UNAUTHORIZED'},
        });
        return;
      }
      await _respond(request, 503, {
        'success': false,
        'error': {'message': 'Temporarily unavailable', 'code': 'UNAVAILABLE'},
      });
    });
    addTearDown(() => server.close(force: true));
    final tokens = _MemoryTokenStore();
    final client = ApiClient(
      baseUrl: 'http://${server.address.address}:${server.port}',
      tokenStore: tokens,
      onSessionExpired: () {},
    );

    await expectLater(
      client.get('/protected'),
      throwsA(
        isA<ApiException>().having(
          (error) => error.statusCode,
          'statusCode',
          503,
        ),
      ),
    );
    expect(tokens.values['ttb_access_token'], 'access-old');
    expect(tokens.values['ttb_refresh_token'], 'refresh-old');
  });

  test('concurrent expired requests share one rotating refresh', () async {
    var refreshRequests = 0;
    final server = await _server((request) async {
      if (request.uri.path == '/api/protected') {
        if (request.headers.value(HttpHeaders.authorizationHeader) ==
            'Bearer access-new') {
          await _respond(request, 200, {
            'success': true,
            'data': {'ok': true},
          });
        } else {
          await _respond(request, 401, {
            'success': false,
            'error': {
              'message': 'Access token expired',
              'code': 'UNAUTHORIZED',
            },
          });
        }
        return;
      }
      refreshRequests++;
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await _respond(request, 200, {
        'success': true,
        'data': {'accessToken': 'access-new', 'refreshToken': 'refresh-new'},
      });
    });
    addTearDown(() => server.close(force: true));
    final tokens = _MemoryTokenStore();
    final client = ApiClient(
      baseUrl: 'http://${server.address.address}:${server.port}',
      tokenStore: tokens,
      onSessionExpired: () {},
    );

    final responses = await Future.wait([
      client.get('/protected'),
      client.get('/protected'),
    ]);

    expect(refreshRequests, 1);
    expect(responses, hasLength(2));
    expect(tokens.values['ttb_access_token'], 'access-new');
    expect(tokens.values['ttb_refresh_token'], 'refresh-new');
  });

  test('a rejected refresh clears the session tokens', () async {
    final server = await _server((request) async {
      if (request.uri.path == '/api/protected') {
        await _respond(request, 401, {
          'success': false,
          'error': {'message': 'Access token expired', 'code': 'UNAUTHORIZED'},
        });
        return;
      }
      await _respond(request, 401, {
        'success': false,
        'error': {
          'message': 'Refresh token revoked',
          'code': 'SESSION_REVOKED',
        },
      });
    });
    addTearDown(() => server.close(force: true));
    final tokens = _MemoryTokenStore();
    final client = ApiClient(
      baseUrl: 'http://${server.address.address}:${server.port}',
      tokenStore: tokens,
      onSessionExpired: () {},
    );

    await expectLater(client.get('/protected'), throwsA(isA<ApiException>()));
    expect(tokens.values, isEmpty);
  });
}
