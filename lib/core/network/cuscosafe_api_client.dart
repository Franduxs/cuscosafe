import 'dart:convert';
import 'dart:io';

/// Función inyectable para interceptar llamadas HTTP en pruebas unitarias y de widget.
typedef HttpJsonHandler = Future<Map<String, dynamic>> Function(
  String method,
  Uri uri,
  Map<String, dynamic>? body,
);

/// Excepción controlada para respuestas HTTP de error o fallos de red.
class CuscosafeApiException implements Exception {
  final int? statusCode;
  final String message;

  const CuscosafeApiException({
    this.statusCode,
    required this.message,
  });

  @override
  String toString() {
    if (statusCode != null) {
      return 'CuscosafeApiException($statusCode): $message';
    }
    return 'CuscosafeApiException: $message';
  }
}

/// Información de la última compilación APK publicada en GitHub Releases.
class ApkReleaseInfo {
  final DateTime updatedAt;
  final String downloadUrl;
  final int sizeBytes;

  const ApkReleaseInfo({
    required this.updatedAt,
    required this.downloadUrl,
    required this.sizeBytes,
  });
}

/// Cliente REST HTTP nativo (dart:io + dart:convert) para la API de CuscoSafe.
class CuscosafeApiClient {
  static const String defaultBaseUrl = 'https://franduxs-bot.xyz/cuscosafe/api';

  final String baseUrl;
  final HttpJsonHandler? _handler;
  final Duration timeout;
  String? authToken;

  CuscosafeApiClient({
    String baseUrl = defaultBaseUrl,
    HttpJsonHandler? handler,
    this.timeout = const Duration(seconds: 8),
    this.authToken,
  })  : baseUrl = baseUrl.endsWith('/')
            ? baseUrl.substring(0, baseUrl.length - 1)
            : baseUrl,
        _handler = handler;

  Uri _buildUri(String path, [Map<String, String>? queryParameters]) {
    final String normalizedPath = path.startsWith('/') ? path : '/$path';
    final Uri uri = Uri.parse('$baseUrl$normalizedPath');
    if (queryParameters == null || queryParameters.isEmpty) {
      return uri;
    }
    return uri.replace(queryParameters: queryParameters);
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, String>? queryParameters,
    Map<String, dynamic>? body,
    String? authTokenOverride,
  }) async {
    final Uri uri = _buildUri(path, queryParameters);

    final HttpJsonHandler? handler = _handler;
    if (handler != null) {
      return handler(method, uri, body);
    }

    final HttpClient client = HttpClient()..connectionTimeout = timeout;
    try {
      final HttpClientRequest request = await client
          .openUrl(method, uri)
          .timeout(timeout);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final String? effectiveToken = authTokenOverride ?? authToken;
      if (effectiveToken != null && effectiveToken.isNotEmpty) {
        request.headers.set(
          HttpHeaders.authorizationHeader,
          'Bearer $effectiveToken',
        );
      }

      if (body != null) {
        final List<int> encoded = utf8.encode(jsonEncode(body));
        request.headers.contentType = ContentType.json;
        request.add(encoded);
      }

      final HttpClientResponse response = await request.close().timeout(timeout);
      final String rawBody = await utf8.decoder.bind(response).join().timeout(timeout);

      Map<String, dynamic> decoded = <String, dynamic>{};
      if (rawBody.trim().isNotEmpty) {
        final dynamic jsonVal = jsonDecode(rawBody);
        if (jsonVal is Map<String, dynamic>) {
          decoded = jsonVal;
        } else if (jsonVal is Map) {
          decoded = Map<String, dynamic>.from(jsonVal);
        }
      }

      if (response.statusCode >= 400) {
        throw CuscosafeApiException(
          statusCode: response.statusCode,
          message: decoded['error']?.toString() ?? 'Error HTTP ${response.statusCode}',
        );
      }

      return decoded;
    } finally {
      client.close(force: false);
    }
  }

  /// GET /state?role=...&tourId=...&touristId=...
  Future<Map<String, dynamic>> fetchState({
    required String role,
    String? tourId,
    String? touristId,
  }) {
    final Map<String, String> query = <String, String>{'role': role};
    if (tourId != null && tourId.isNotEmpty) {
      query['tourId'] = tourId;
    }
    if (touristId != null && touristId.isNotEmpty) {
      query['touristId'] = touristId;
    }
    return _request('GET', '/state', queryParameters: query);
  }

  /// POST /auth/login
  Future<Map<String, dynamic>> loginOperator(
    String username,
    String password,
  ) {
    return _request(
      'POST',
      '/auth/login',
      body: <String, dynamic>{
        'username': username,
        'password': password,
      },
    );
  }

  /// POST /auth/logout
  Future<Map<String, dynamic>> logoutOperator(String token) {
    return _request(
      'POST',
      '/auth/logout',
      authTokenOverride: token,
      body: <String, dynamic>{},
    );
  }

  /// GET /auth/logs
  Future<Map<String, dynamic>> fetchAuthLogs({
    int limit = 20,
    String? authToken,
  }) {
    return _request(
      'GET',
      '/auth/logs',
      queryParameters: <String, String>{'limit': limit.toString()},
      authTokenOverride: authToken,
    );
  }

  /// POST /tourist/message
  Future<Map<String, dynamic>> sendTouristMessage({
    required String touristId,
    required String message,
    double? lat,
    double? lng,
    int? accuracy,
    String? capturedAt,
  }) {
    return _request(
      'POST',
      '/tourist/message',
      body: <String, dynamic>{
        'touristId': touristId,
        'message': message,
        if (lat != null) 'lat': lat,
        if (lng != null) 'lng': lng,
        if (accuracy != null) 'accuracy': accuracy,
        if (capturedAt != null) 'capturedAt': capturedAt,
      },
    );
  }

  /// GET /metrics?role=...&tourId=...
  Future<Map<String, dynamic>> fetchMetrics({
    String? role,
    String? tourId,
    String? authToken,
  }) {
    final Map<String, String> query = <String, String>{};
    if (role != null && role.isNotEmpty) {
      query['role'] = role;
    }
    if (tourId != null && tourId.isNotEmpty) {
      query['tourId'] = tourId;
    }
    return _request(
      'GET',
      '/metrics',
      queryParameters: query,
      authTokenOverride: authToken,
    );
  }

  /// POST /tourist/consent
  Future<Map<String, dynamic>> setTouristConsent({
    required String touristId,
    required bool authorized,
  }) {
    return _request(
      'POST',
      '/tourist/consent',
      body: <String, dynamic>{
        'touristId': touristId,
        'authorized': authorized,
      },
    );
  }

  /// POST /tourist/location
  Future<Map<String, dynamic>> sendLocations({
    required String touristId,
    required List<Map<String, dynamic>> points,
  }) {
    return _request(
      'POST',
      '/tourist/location',
      body: <String, dynamic>{
        'touristId': touristId,
        'points': points,
      },
    );
  }

  /// POST /sos
  Future<Map<String, dynamic>> sendSos(Map<String, dynamic> payload) {
    return _request('POST', '/sos', body: payload);
  }

  /// POST /sos/:sosId/attend
  Future<Map<String, dynamic>> attendSos(
    String sosId, {
    String technicianName = 'Técnico',
    String? operatorName,
  }) {
    return _request(
      'POST',
      '/sos/${Uri.encodeComponent(sosId)}/attend',
      body: <String, dynamic>{'technicianName': technicianName, if (operatorName != null) 'operatorName': operatorName},
    );
  }

  /// POST /tourist/messages/:id/attend
  Future<Map<String, dynamic>> attendTouristMessage(String messageId, {String operatorName = 'Reservas'}) {
    return _request('POST', '/tourist/messages/${Uri.encodeComponent(messageId)}/attend', body: <String, dynamic>{'operatorName': operatorName});
  }

  /// POST /incidents
  Future<Map<String, dynamic>> createIncident({
    required String tourId,
    required String touristId,
    required String note,
  }) {
    return _request(
      'POST',
      '/incidents',
      body: <String, dynamic>{
        'tourId': tourId,
        'touristId': touristId,
        'note': note,
      },
    );
  }

  /// POST /incidents/:incId/step
  Future<Map<String, dynamic>> advanceIncidentStep(
    String incId,
    String step, {
    String note = '',
  }) {
    return _request(
      'POST',
      '/incidents/${Uri.encodeComponent(incId)}/step',
      body: <String, dynamic>{
        'step': step,
        if (note.isNotEmpty) 'note': note,
      },
    );
  }

  /// POST /reservas/schedule
  Future<Map<String, dynamic>> updateReservasSchedule({
    required String tourId,
    required String action,
    String? pointId,
    String? time,
  }) {
    return _request(
      'POST',
      '/reservas/schedule',
      body: <String, dynamic>{
        'tourId': tourId,
        'action': action,
        if (pointId != null && pointId.isNotEmpty) 'pointId': pointId,
        if (time != null && time.isNotEmpty) 'time': time,
      },
    );
  }

  /// POST /reservas/exceptional-access
  Future<Map<String, dynamic>> setExceptionalAccess({
    required String tourId,
    required String action,
    String? reason,
    String? incidentId,
  }) {
    return _request(
      'POST',
      '/reservas/exceptional-access',
      body: <String, dynamic>{
        'tourId': tourId,
        'action': action,
        if (reason != null && reason.isNotEmpty) 'reason': reason,
        if (incidentId != null && incidentId.isNotEmpty) 'incidentId': incidentId,
      },
    );
  }

  /// POST /public/reservas/registros
  Future<Map<String, dynamic>> registerPublicReservation({
    required String tourId,
    required String tourType,
    required String schedule,
    required String shift,
    required String hotel,
    required String meetingPoint,
    String? notes,
    required List<Map<String, dynamic>> tourists,
  }) {
    return _request(
      'POST',
      '/public/reservas/registros',
      body: <String, dynamic>{
        'tourId': tourId,
        'tourType': tourType,
        'schedule': schedule,
        'shift': shift,
        'hotel': hotel,
        'meetingPoint': meetingPoint.trim(),
        if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
        'tourists': tourists.map((tourist) {
          final Map<String, dynamic> payload = Map<String, dynamic>.from(tourist);
          final dynamic phone = payload['phone'];
          if (phone == null || phone.toString().trim().isEmpty) {
            payload.remove('phone');
          }
          return payload;
        }).toList(),
      },
    );
  }

  /// Consulta el último release APK en GitHub Releases.
  Future<ApkReleaseInfo> checkLatestApkRelease() async {
    final Uri uri = Uri.parse(
      'https://api.github.com/repos/Franduxs/cuscosafe/releases/tags/v1.0.0-apk',
    );

    Map<String, dynamic> decoded;
    final HttpJsonHandler? handler = _handler;
    if (handler != null) {
      decoded = await handler('GET', uri, null);
    } else {
      final HttpClient client = HttpClient()..connectionTimeout = timeout;
      try {
        final HttpClientRequest request =
            await client.openUrl('GET', uri).timeout(timeout);
        request.headers.set(
          HttpHeaders.acceptHeader,
          'application/vnd.github+json',
        );
        request.headers.set(HttpHeaders.userAgentHeader, 'CuscoSafe-App');

        final HttpClientResponse response =
            await request.close().timeout(timeout);
        final String rawBody =
            await utf8.decoder.bind(response).join().timeout(timeout);

        decoded = <String, dynamic>{};
        if (rawBody.trim().isNotEmpty) {
          final dynamic jsonVal = jsonDecode(rawBody);
          if (jsonVal is Map<String, dynamic>) {
            decoded = jsonVal;
          } else if (jsonVal is Map) {
            decoded = Map<String, dynamic>.from(jsonVal);
          }
        }

        if (response.statusCode >= 400) {
          throw CuscosafeApiException(
            statusCode: response.statusCode,
            message: decoded['message']?.toString() ??
                'Error HTTP ${response.statusCode}',
          );
        }
      } finally {
        client.close(force: false);
      }
    }

    final dynamic assetsRaw = decoded['assets'];
    if (assetsRaw is! List) {
      throw const CuscosafeApiException(
        message: 'No se encontraron assets en el release de GitHub.',
      );
    }

    Map<String, dynamic>? apkAsset;
    for (final dynamic item in assetsRaw) {
      if (item is Map && item['name']?.toString() == 'CuscoSafe.apk') {
        apkAsset = Map<String, dynamic>.from(item);
        break;
      }
    }

    if (apkAsset == null) {
      throw const CuscosafeApiException(
        message: 'No se encontró CuscoSafe.apk en el release.',
      );
    }

    final String downloadUrl =
        apkAsset['browser_download_url']?.toString() ?? '';
    if (downloadUrl.isEmpty) {
      throw const CuscosafeApiException(
        message: 'El asset CuscoSafe.apk no tiene URL de descarga.',
      );
    }

    final String? updatedRaw = apkAsset['updated_at']?.toString() ??
        decoded['published_at']?.toString();
    final DateTime updatedAt = updatedRaw != null
        ? (DateTime.tryParse(updatedRaw) ?? DateTime.now())
        : DateTime.now();

    final dynamic sizeRaw = apkAsset['size'];
    final int sizeBytes = sizeRaw is int
        ? sizeRaw
        : int.tryParse(sizeRaw?.toString() ?? '') ?? 0;

    return ApkReleaseInfo(
      updatedAt: updatedAt,
      downloadUrl: downloadUrl,
      sizeBytes: sizeBytes,
    );
  }
}
