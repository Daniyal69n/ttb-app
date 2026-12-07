import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../navigation/app_navigator.dart';

class ApiException implements Exception {
  const ApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

abstract interface class ApiTokenStore {
  Future<String?> read(String key);

  Future<void> write(String key, String value);

  Future<void> delete(String key);
}

class _SecureApiTokenStore implements ApiTokenStore {
  const _SecureApiTokenStore();

  static const _storage = FlutterSecureStorage();

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

class ApiClient {
  ApiClient({
    String? baseUrl,
    ApiTokenStore? tokenStore,
    void Function()? onSessionExpired,
  }) : _tokenStore = tokenStore ?? const _SecureApiTokenStore(),
       _onSessionExpired = onSessionExpired ?? returnToLogin,
       baseUrl =
           baseUrl ??
           const String.fromEnvironment(
             'API_BASE_URL',
             defaultValue: 'http://10.0.2.2:5000',
           );

  static final ApiClient instance = ApiClient();
  final ApiTokenStore _tokenStore;
  final void Function() _onSessionExpired;
  final String baseUrl;
  Future<void>? _refreshFuture;

  String get platform => switch (defaultTargetPlatform) {
    TargetPlatform.android => 'android',
    TargetPlatform.iOS => 'ios',
    _ => 'web',
  };

  String get deviceModel => 'TTB OpsDesk ${defaultTargetPlatform.name}';

  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> body, {
    bool authenticated = false,
    bool retrying = false,
  }) async {
    final uri = Uri.parse('$baseUrl/api$path');
    final client = HttpClient();
    try {
      final request = await client.postUrl(uri);
      request.headers.contentType = ContentType.json;
      if (authenticated) {
        final token = await _readToken('ttb_access_token');
        if (token == null) {
          throw const ApiException(
            'Session expired. Sign in again.',
            statusCode: 401,
          );
        }
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      }
      request.write(jsonEncode(body));
      final response = await request.close();
      final text = await response.transform(utf8.decoder).join();
      final decoded = text.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(text) as Map<String, dynamic>;
      if (response.statusCode == 401 && authenticated && !retrying) {
        await _refreshSession();
        return post(path, body, authenticated: true, retrying: true);
      }
      if (authenticated && _mustEndSession(response.statusCode, decoded)) {
        await _endSession();
        throw const ApiException(
          'Account access changed. Sign in again.',
          statusCode: 401,
        );
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final error = decoded['error'];
        throw ApiException(
          error is Map
              ? (error['message'] as String? ?? 'Request failed')
              : 'Request failed',
          statusCode: response.statusCode,
        );
      }
      return decoded;
    } on SocketException catch (_) {
      throw const ApiException(
        'Unable to reach TTB OpsDesk. Check the server and network.',
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, dynamic>> postMultipart(
    String path, {
    required Map<String, String> fields,
    required String fileField,
    required String fileName,
    required String contentType,
    required List<int> bytes,
    bool authenticated = false,
    bool retrying = false,
  }) async {
    final uri = Uri.parse('$baseUrl/api$path');
    final client = HttpClient();
    try {
      final request = await client.postUrl(uri);
      final boundary =
          'opsdesk-${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 32)}';
      request.headers.contentType = ContentType(
        'multipart',
        'form-data',
        parameters: {'boundary': boundary},
      );
      if (authenticated) {
        final token = await _readToken('ttb_access_token');
        if (token == null) {
          throw const ApiException(
            'Session expired. Sign in again.',
            statusCode: 401,
          );
        }
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      }
      for (final entry in fields.entries) {
        request.write('--$boundary\r\n');
        request.write(
          'Content-Disposition: form-data; name="${entry.key}"\r\n\r\n',
        );
        request.write('${entry.value}\r\n');
      }
      final safeFileName = fileName.replaceAll(RegExp(r'["\r\n]'), '_');
      request.write('--$boundary\r\n');
      request.write(
        'Content-Disposition: form-data; name="$fileField"; '
        'filename="$safeFileName"\r\n',
      );
      request.write('Content-Type: $contentType\r\n\r\n');
      request.add(bytes);
      request.write('\r\n--$boundary--\r\n');

      final response = await request.close();
      final text = await response.transform(utf8.decoder).join();
      final decoded = text.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(text) as Map<String, dynamic>;
      if (response.statusCode == 401 && authenticated && !retrying) {
        await _refreshSession();
        return postMultipart(
          path,
          fields: fields,
          fileField: fileField,
          fileName: fileName,
          contentType: contentType,
          bytes: bytes,
          authenticated: true,
          retrying: true,
        );
      }
      if (authenticated && _mustEndSession(response.statusCode, decoded)) {
        await _endSession();
        throw const ApiException(
          'Account access changed. Sign in again.',
          statusCode: 401,
        );
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final error = decoded['error'];
        throw ApiException(
          error is Map
              ? (error['message'] as String? ?? 'Request failed')
              : 'Request failed',
          statusCode: response.statusCode,
        );
      }
      return decoded;
    } on SocketException catch (_) {
      throw const ApiException(
        'Unable to reach TTB OpsDesk. Check the server and network.',
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, dynamic>> patch(
    String path,
    Map<String, dynamic> body, {
    bool authenticated = false,
    bool retrying = false,
  }) async {
    final uri = Uri.parse('$baseUrl/api$path');
    final client = HttpClient();
    try {
      final request = await client.patchUrl(uri);
      request.headers.contentType = ContentType.json;
      if (authenticated) {
        final token = await _readToken('ttb_access_token');
        if (token == null) {
          throw const ApiException(
            'Session expired. Sign in again.',
            statusCode: 401,
          );
        }
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      }
      request.write(jsonEncode(body));
      final response = await request.close();
      final text = await response.transform(utf8.decoder).join();
      final decoded = text.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(text) as Map<String, dynamic>;
      if (response.statusCode == 401 && authenticated && !retrying) {
        await _refreshSession();
        return patch(path, body, authenticated: true, retrying: true);
      }
      if (authenticated && _mustEndSession(response.statusCode, decoded)) {
        await _endSession();
        throw const ApiException(
          'Account access changed. Sign in again.',
          statusCode: 401,
        );
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final error = decoded['error'];
        throw ApiException(
          error is Map
              ? (error['message'] as String? ?? 'Request failed')
              : 'Request failed',
          statusCode: response.statusCode,
        );
      }
      return decoded;
    } on SocketException catch (_) {
      throw const ApiException(
        'Unable to reach TTB OpsDesk. Check the server and network.',
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, dynamic>> put(
    String path,
    Map<String, dynamic> body, {
    bool authenticated = false,
    bool retrying = false,
  }) async {
    final uri = Uri.parse('$baseUrl/api$path');
    final client = HttpClient();
    try {
      final request = await client.putUrl(uri);
      request.headers.contentType = ContentType.json;
      if (authenticated) {
        final token = await _readToken('ttb_access_token');
        if (token == null) {
          throw const ApiException(
            'Session expired. Sign in again.',
            statusCode: 401,
          );
        }
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      }
      request.write(jsonEncode(body));
      final response = await request.close();
      final text = await response.transform(utf8.decoder).join();
      final decoded = text.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(text) as Map<String, dynamic>;
      if (response.statusCode == 401 && authenticated && !retrying) {
        await _refreshSession();
        return put(path, body, authenticated: true, retrying: true);
      }
      if (authenticated && _mustEndSession(response.statusCode, decoded)) {
        await _endSession();
        throw const ApiException(
          'Account access changed. Sign in again.',
          statusCode: 401,
        );
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final error = decoded['error'];
        throw ApiException(
          error is Map
              ? (error['message'] as String? ?? 'Request failed')
              : 'Request failed',
          statusCode: response.statusCode,
        );
      }
      return decoded;
    } on SocketException catch (_) {
      throw const ApiException(
        'Unable to reach TTB OpsDesk. Check the server and network.',
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, dynamic>> get(
    String path, {
    bool authenticated = true,
    bool retrying = false,
  }) async {
    final uri = Uri.parse('$baseUrl/api$path');
    final client = HttpClient();
    try {
      final request = await client.getUrl(uri);
      if (authenticated) {
        final token = await _readToken('ttb_access_token');
        if (token == null) {
          throw const ApiException(
            'Session expired. Sign in again.',
            statusCode: 401,
          );
        }
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      }
      final response = await request.close();
      final text = await response.transform(utf8.decoder).join();
      final decoded = text.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(text) as Map<String, dynamic>;
      if (response.statusCode == 401 && authenticated && !retrying) {
        await _refreshSession();
        return get(path, authenticated: true, retrying: true);
      }
      if (authenticated && _mustEndSession(response.statusCode, decoded)) {
        await _endSession();
        throw const ApiException(
          'Account access changed. Sign in again.',
          statusCode: 401,
        );
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final error = decoded['error'];
        throw ApiException(
          error is Map
              ? (error['message'] as String? ?? 'Request failed')
              : 'Request failed',
          statusCode: response.statusCode,
        );
      }
      return decoded;
    } on SocketException catch (_) {
      throw const ApiException(
        'Unable to reach TTB OpsDesk. Check the server and network.',
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<void> saveTokens(String accessToken, String refreshToken) async {
    try {
      await _tokenStore.write('ttb_access_token', accessToken);
      await _tokenStore.write('ttb_refresh_token', refreshToken);
    } on PlatformException {
      try {
        await clearTokens();
      } on ApiException {
        throw const ApiException(
          'Secure storage failed and the partial session could not be cleared. '
          'Your Android device identity was preserved.',
        );
      }
      throw const ApiException(
        'The session could not be saved securely. Sign in again; your Android '
        'device identity was preserved.',
      );
    }
  }

  Future<void> _refreshSession() {
    final activeRefresh = _refreshFuture;
    if (activeRefresh != null) return activeRefresh;

    late final Future<void> sharedRefresh;
    sharedRefresh = _performRefresh().whenComplete(() {
      if (identical(_refreshFuture, sharedRefresh)) {
        _refreshFuture = null;
      }
    });
    _refreshFuture = sharedRefresh;
    return sharedRefresh;
  }

  Future<void> _performRefresh() async {
    final refreshToken = await _readToken('ttb_refresh_token');
    if (refreshToken == null) {
      await _endSession();
      throw const ApiException(
        'Session expired. Sign in again.',
        statusCode: 401,
      );
    }
    late final Map<String, dynamic> response;
    try {
      response = await post('/auth/refresh', {'refreshToken': refreshToken});
    } on ApiException catch (error) {
      if (error.statusCode == 401 || error.statusCode == 403) {
        await _endSession();
      }
      rethrow;
    }
    final data = response['data'] as Map<String, dynamic>;
    await saveTokens(
      data['accessToken'] as String,
      data['refreshToken'] as String,
    );
  }

  bool _mustEndSession(int statusCode, Map<String, dynamic> response) {
    if (statusCode != 403) return false;
    final error = response['error'];
    if (error is! Map) return false;
    return const {
      'ACCOUNT_INACTIVE',
      'DEVICE_INACTIVE',
    }.contains(error['code']);
  }

  Future<void> _endSession() async {
    await clearTokens();
    _onSessionExpired();
  }

  Future<void> clearTokens() async {
    PlatformException? deletionFailure;
    for (final key in ['ttb_access_token', 'ttb_refresh_token']) {
      try {
        await _tokenStore.delete(key);
      } on PlatformException catch (error) {
        deletionFailure = error;
      }
    }
    if (deletionFailure != null) {
      throw const ApiException(
        'Saved session data could not be cleared. Your Android device '
        'identity was preserved.',
      );
    }
  }

  Future<String?> _readToken(String key) async {
    try {
      return await _tokenStore.read(key);
    } on PlatformException {
      try {
        await clearTokens();
      } on ApiException {
        throw const ApiException(
          'Saved session data could not be decrypted or cleared. Your Android '
          'device identity was preserved.',
          statusCode: 401,
        );
      }
      throw const ApiException(
        'Saved session data could not be decrypted. Sign in again; your '
        'Android device identity was preserved.',
        statusCode: 401,
      );
    }
  }
}
