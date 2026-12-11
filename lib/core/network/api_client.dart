import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import '../navigation/app_navigator.dart';

class ApiException implements Exception {
  const ApiException(this.message, {this.statusCode, this.code});

  final String message;
  final int? statusCode;
  final String? code;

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

const String productionApiBaseUrl =
    'https://passionate-delight-production-51f35a6d.up.railway.app';

const String emulatorApiBaseUrl = 'http://10.0.2.2:5000';

bool apiHostIsDeviceLocal(String value) {
  final host = Uri.tryParse(value.trim())?.host.toLowerCase() ?? '';
  return host.isEmpty ||
      host == '10.0.2.2' ||
      host == 'localhost' ||
      host == '127.0.0.1' ||
      host == '0.0.0.0' ||
      host == '::1' ||
      host == '[::1]';
}

/// Release builds use the live HTTPS API. Debug builds keep the emulator
/// host unless a non-local [API_BASE_URL] is provided at compile time.
String resolveApiBaseUrl({
  String fromEnvironment = const String.fromEnvironment('API_BASE_URL'),
  bool isWeb = kIsWeb,
  bool isRelease = kReleaseMode,
}) {
  final override = fromEnvironment.trim();
  if (override.isNotEmpty && !(isRelease && apiHostIsDeviceLocal(override))) {
    return override;
  }
  if (isWeb || isRelease) return productionApiBaseUrl;
  return emulatorApiBaseUrl;
}

class ApiClient {
  ApiClient({
    String? baseUrl,
    ApiTokenStore? tokenStore,
    http.Client? client,
    void Function()? onSessionExpired,
  }) : _tokenStore = tokenStore ?? const _SecureApiTokenStore(),
       _client = client ?? http.Client(),
       _onSessionExpired = onSessionExpired ?? returnToLogin,
       baseUrl = baseUrl ?? resolveApiBaseUrl();

  static final ApiClient instance = ApiClient();
  final ApiTokenStore _tokenStore;
  final http.Client _client;
  final void Function() _onSessionExpired;
  final String baseUrl;
  Future<void>? _refreshFuture;

  String get platform {
    if (kIsWeb) return 'web';
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => 'android',
      TargetPlatform.iOS => 'ios',
      _ => 'unsupported',
    };
  }

  String get deviceModel => kIsWeb
      ? 'TTB OpsDesk browser ${defaultTargetPlatform.name}'
      : 'TTB OpsDesk ${defaultTargetPlatform.name}';

  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> body, {
    bool authenticated = false,
    bool retrying = false,
  }) => _request(
    'POST',
    path,
    body: body,
    authenticated: authenticated,
    retrying: retrying,
  );

  Future<Map<String, dynamic>> postMultipart(
    String path, {
    required Map<String, String> fields,
    required String fileField,
    required String fileName,
    required String contentType,
    required List<int> bytes,
    bool authenticated = false,
    bool retrying = false,
  }) => _request(
    'POST',
    path,
    fields: fields,
    fileField: fileField,
    fileName: fileName,
    contentType: contentType,
    bytes: bytes,
    authenticated: authenticated,
    retrying: retrying,
  );

  Future<Map<String, dynamic>> patch(
    String path,
    Map<String, dynamic> body, {
    bool authenticated = false,
    bool retrying = false,
  }) => _request(
    'PATCH',
    path,
    body: body,
    authenticated: authenticated,
    retrying: retrying,
  );

  Future<Map<String, dynamic>> put(
    String path,
    Map<String, dynamic> body, {
    bool authenticated = false,
    bool retrying = false,
  }) => _request(
    'PUT',
    path,
    body: body,
    authenticated: authenticated,
    retrying: retrying,
  );

  Future<Map<String, dynamic>> delete(
    String path, {
    bool authenticated = true,
    bool retrying = false,
  }) => _request(
    'DELETE',
    path,
    authenticated: authenticated,
    retrying: retrying,
  );

  Future<Map<String, dynamic>> get(
    String path, {
    bool authenticated = true,
    bool retrying = false,
  }) => _request('GET', path, authenticated: authenticated, retrying: retrying);

  Future<List<int>> getBytes(String path) async {
    final token = await _readToken('ttb_access_token');
    if (token == null) {
      throw const ApiException('Session expired. Sign in again.', statusCode: 401);
    }
    final response = await _client
        .get(
          Uri.parse('$baseUrl/api$path'),
          headers: {'authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 60));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(
        'The records file could not be downloaded.',
        statusCode: response.statusCode,
      );
    }
    return response.bodyBytes;
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, dynamic> body = const {},
    Map<String, String>? fields,
    String? fileField,
    String? fileName,
    String? contentType,
    List<int>? bytes,
    required bool authenticated,
    bool retrying = false,
  }) async {
    final uri = Uri.parse('$baseUrl/api$path');
    late final http.BaseRequest request;
    if (fileField != null) {
      if (fileName == null || contentType == null || bytes == null) {
        throw const ApiException('Multipart request data is incomplete.');
      }
      final multipartRequest = http.MultipartRequest(method, uri)
        ..fields.addAll(fields ?? const {});
      multipartRequest.files.add(
        http.MultipartFile.fromBytes(
          fileField,
          bytes,
          filename: fileName,
          contentType: MediaType.parse(contentType),
        ),
      );
      request = multipartRequest;
    } else if (method == 'GET' || method == 'HEAD' || method == 'DELETE') {
      request = http.Request(method, uri);
    } else {
      request = http.Request(method, uri)
        ..headers['content-type'] = 'application/json'
        ..body = jsonEncode(body);
    }

    if (authenticated) {
      final token = await _readToken('ttb_access_token');
      if (token == null) {
        throw const ApiException(
          'Session expired. Sign in again.',
          statusCode: 401,
        );
      }
      request.headers['authorization'] = 'Bearer $token';
    }

    late final http.Response response;
    try {
      final streamed = await _client
          .send(request)
          .timeout(const Duration(seconds: 30));
      response = await http.Response.fromStream(streamed);
    } on http.ClientException {
      throw const ApiException(
        'Unable to reach TTB OpsDesk. Check the server and network.',
      );
    } on TimeoutException {
      throw const ApiException('TTB OpsDesk did not respond in time.');
    }

    final decoded = _decodeResponse(response.body);
    if (response.statusCode == 401 && authenticated && !retrying) {
      await _refreshSession();
      return _request(
        method,
        path,
        body: body,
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
        code: error is Map ? error['code'] as String? : null,
      );
    }
    return decoded;
  }

  Map<String, dynamic> _decodeResponse(String text) {
    if (text.isEmpty) return <String, dynamic>{};
    try {
      final decoded = jsonDecode(text);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } on FormatException {
      throw const ApiException('The server returned an invalid response.');
    }
    throw const ApiException('The server returned an invalid response.');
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
          'Your device identity was preserved.',
        );
      }
      throw const ApiException(
        'The session could not be saved securely. Sign in again; your device '
        'identity was preserved.',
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
        'Saved session data could not be cleared. Your device identity '
        'was preserved.',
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
          'Saved session data could not be decrypted or cleared. Your device '
          'identity was preserved.',
          statusCode: 401,
        );
      }
      throw const ApiException(
        'Saved session data could not be decrypted. Sign in again; your '
        'device identity was preserved.',
        statusCode: 401,
      );
    }
  }
}
