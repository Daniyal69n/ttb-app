import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../navigation/app_navigator.dart';

class ApiException implements Exception {
  const ApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class ApiClient {
  ApiClient({String? baseUrl})
    : baseUrl =
          baseUrl ??
          const String.fromEnvironment(
            'API_BASE_URL',
            defaultValue: 'http://10.0.2.2:5000',
          );

  static final ApiClient instance = ApiClient();
  static const _storage = FlutterSecureStorage();
  final String baseUrl;

  Future<String> deviceIdentifier() async {
    var identifier = await _storage.read(key: 'ttb_device_identifier');
    if (identifier != null) return identifier;
    final random = Random.secure();
    identifier = List<int>.generate(
      32,
      (_) => random.nextInt(256),
    ).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
    await _storage.write(key: 'ttb_device_identifier', value: identifier);
    return identifier;
  }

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
        final token = await _storage.read(key: 'ttb_access_token');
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
        final token = await _storage.read(key: 'ttb_access_token');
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
        final token = await _storage.read(key: 'ttb_access_token');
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
    await _storage.write(key: 'ttb_access_token', value: accessToken);
    await _storage.write(key: 'ttb_refresh_token', value: refreshToken);
  }

  Future<void> _refreshSession() async {
    final refreshToken = await _storage.read(key: 'ttb_refresh_token');
    if (refreshToken == null) {
      await clearTokens();
      throw const ApiException(
        'Session expired. Sign in again.',
        statusCode: 401,
      );
    }
    try {
      final response = await post('/auth/refresh', {
        'refreshToken': refreshToken,
      });
      final data = response['data'] as Map<String, dynamic>;
      await saveTokens(
        data['accessToken'] as String,
        data['refreshToken'] as String,
      );
    } on ApiException {
      await _endSession();
      rethrow;
    }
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
    returnToLogin();
  }

  Future<void> clearTokens() async {
    await _storage.delete(key: 'ttb_access_token');
    await _storage.delete(key: 'ttb_refresh_token');
  }
}
