import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cuscosafe/core/network/cuscosafe_api_client.dart';
import 'package:cuscosafe/core/widgets/oracle_sync_banner.dart';

void main() {
  group('CuscosafeApiClient - Oracle API & Store-and-Forward', () {
    test('registerPublicReservation publica JSON y omite valores opcionales vacíos', () async {
      String? method;
      Uri? uri;
      Map<String, dynamic>? body;
      final client = CuscosafeApiClient(handler: (m, u, b) async {
        method = m; uri = u; body = b;
        return <String, dynamic>{'ok': true};
      });
      await client.registerPublicReservation(
        tourId: 'grupo-a', tourType: 'City Tour', schedule: '08:30', shift: 'M', hotel: 'Hotel Cusco',
        meetingPoint: 'Plaza de Armas', notes: ' ', tourists: <Map<String, dynamic>>[
          <String, dynamic>{'name': 'Ana', 'passportNumber': 'P1', 'phone': ''},
        ],
      );
      expect(method, 'POST');
      expect(uri!.path, '/cuscosafe/api/public/reservas/registros');
      expect(body, <String, dynamic>{
        'tourId': 'grupo-a', 'tourType': 'City Tour', 'schedule': '08:30', 'shift': 'M', 'hotel': 'Hotel Cusco', 'meetingPoint': 'Plaza de Armas',
        'tourists': <Map<String, dynamic>>[<String, dynamic>{'name': 'Ana', 'passportNumber': 'P1'}],
      });
    });
    test('Usa https://franduxs-bot.xyz/cuscosafe/api como baseUrl por defecto', () {
      final client = CuscosafeApiClient();
      expect(client.baseUrl, 'https://franduxs-bot.xyz/cuscosafe/api');
    });

    test('fetchState y fetchMetrics construyen URI y queryParams según rol', () async {
      final List<Uri> calledUris = <Uri>[];
      final client = CuscosafeApiClient(
        handler: (String method, Uri uri, Map<String, dynamic>? body) async {
          calledUris.add(uri);
          if (uri.path.endsWith('/metrics')) {
            return <String, dynamic>{
              'activeTours': 2,
              'touristsCount': 14,
              'activeSos': 1,
            };
          }
          return <String, dynamic>{'ok': true, 'role': uri.queryParameters['role']};
        },
      );

      final state = await client.fetchState(role: 'tecnico', tourId: 'grupo-a');
      expect(state['role'], 'tecnico');
      expect(calledUris.first.path, '/cuscosafe/api/state');
      expect(calledUris.first.queryParameters['tourId'], 'grupo-a');

      final metrics = await client.fetchMetrics(role: 'reservas', tourId: 'grupo-a');
      expect(metrics['activeTours'], 2);
      expect(calledUris.last.path, '/cuscosafe/api/metrics');
      expect(calledUris.last.queryParameters['role'], 'reservas');
    });

    test('sendLocations y sendSos envían payloads JSON esperados', () async {
      String? lastMethod;
      String? lastPath;
      Map<String, dynamic>? lastBody;

      final client = CuscosafeApiClient(
        handler: (String method, Uri uri, Map<String, dynamic>? body) async {
          lastMethod = method;
          lastPath = uri.path;
          lastBody = body;
          return <String, dynamic>{'ok': true};
        },
      );

      await client.sendLocations(
        touristId: 'tur-01',
        points: <Map<String, dynamic>>[
          <String, dynamic>{'lat': -13.5167, 'lng': -71.9788},
        ],
      );
      expect(lastMethod, 'POST');
      expect(lastPath, '/cuscosafe/api/tourist/location');
      expect(lastBody?['touristId'], 'tur-01');

      await client.sendSos(<String, dynamic>{
        'touristId': 'tur-01',
        'message': 'Ayuda en Sacsayhuamán',
      });
      expect(lastMethod, 'POST');
      expect(lastPath, '/cuscosafe/api/sos');
      expect(lastBody?['message'], 'Ayuda en Sacsayhuamán');
    });

    test('loginOperator y logoutOperator llaman a /auth/login y /auth/logout',
        () async {
      String? lastMethod;
      String? lastPath;
      Map<String, dynamic>? lastBody;

      final client = CuscosafeApiClient(
        handler: (String method, Uri uri, Map<String, dynamic>? body) async {
          lastMethod = method;
          lastPath = uri.path;
          lastBody = body;
          if (uri.path.endsWith('/auth/login')) {
            return <String, dynamic>{
              'ok': true,
              'token': 'tok-test-123',
              'role': 'technician',
            };
          }
          return <String, dynamic>{'ok': true};
        },
      );

      final loginRes = await client.loginOperator('tecnico1', 'clave123');
      expect(lastMethod, 'POST');
      expect(lastPath, '/cuscosafe/api/auth/login');
      expect(lastBody?['username'], 'tecnico1');
      expect(loginRes['token'], 'tok-test-123');
      expect(loginRes['role'], 'technician');

      final logoutRes = await client.logoutOperator('tok-test-123');
      expect(lastMethod, 'POST');
      expect(lastPath, '/cuscosafe/api/auth/logout');
      expect(logoutRes['ok'], isTrue);
    });

    test('checkLatestApkRelease consulta GitHub Releases y extrae CuscoSafe.apk',
        () async {
      String? lastMethod;
      Uri? lastUri;

      final client = CuscosafeApiClient(
        handler: (String method, Uri uri, Map<String, dynamic>? body) async {
          lastMethod = method;
          lastUri = uri;
          return <String, dynamic>{
            'tag_name': 'v1.0.0-apk',
            'published_at': '2026-12-03T18:00:00Z',
            'assets': <Map<String, dynamic>>[
              <String, dynamic>{
                'name': 'CuscoSafe.apk',
                'updated_at': '2026-12-03T19:15:00Z',
                'browser_download_url':
                    'https://github.com/Franduxs/cuscosafe/releases/download/v1.0.0-apk/CuscoSafe.apk',
                'size': 24576000,
              },
            ],
          };
        },
      );

      final ApkReleaseInfo info = await client.checkLatestApkRelease();
      expect(lastMethod, 'GET');
      expect(
        lastUri.toString(),
        'https://api.github.com/repos/Franduxs/cuscosafe/releases/tags/v1.0.0-apk',
      );
      expect(info.updatedAt, DateTime.parse('2026-12-03T19:15:00Z'));
      expect(
        info.downloadUrl,
        'https://github.com/Franduxs/cuscosafe/releases/download/v1.0.0-apk/CuscoSafe.apk',
      );
      expect(info.sizeBytes, 24576000);
    });

    test('sendTouristMessage y fetchAuthLogs envían payload y consultan auditoría',
        () async {
      String? lastMethod;
      String? lastPath;
      Map<String, dynamic>? lastBody;

      final client = CuscosafeApiClient(
        handler: (String method, Uri uri, Map<String, dynamic>? body) async {
          lastMethod = method;
          lastPath = uri.path;
          lastBody = body;
          if (uri.path.endsWith('/auth/logs')) {
            return <String, dynamic>{
              'logs': <Map<String, dynamic>>[
                <String, dynamic>{
                  'username': 'reservas',
                  'role': 'reservas',
                  'action': 'login_success',
                },
              ],
            };
          }
          return <String, dynamic>{
            'ok': true,
            'lastMessage': body?['message'],
          };
        },
      );

      final msgRes = await client.sendTouristMessage(
        touristId: 'T-A1',
        message: 'No me ubico en Plaza Regocijo',
        lat: -13.5169,
        lng: -71.9799,
      );
      expect(lastMethod, 'POST');
      expect(lastPath, '/cuscosafe/api/tourist/message');
      expect(lastBody?['message'], 'No me ubico en Plaza Regocijo');
      expect(msgRes['lastMessage'], 'No me ubico en Plaza Regocijo');

      final logsRes = await client.fetchAuthLogs(limit: 10, authToken: 'tok');
      expect(lastMethod, 'GET');
      expect(lastPath, '/cuscosafe/api/auth/logs');
      expect((logsRes['logs'] as List).length, 1);
    });
  });

  group('OracleSyncBanner UI', () {
    testWidgets('Muestra Conectado a Oracle y métricas cuando está en línea',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: OracleSyncBanner(
              isOnline: true,
              pendingCount: 0,
              metrics: <String, dynamic>{
                'activeTours': 3,
                'touristsCount': 18,
                'activeSos': 0,
              },
            ),
          ),
        ),
      );

      expect(find.text('Conectado a Oracle'), findsOneWidget);
      expect(find.text('Tours: 3'), findsOneWidget);
      expect(find.text('Turistas: 18'), findsOneWidget);
      expect(find.text('SOS: 0'), findsOneWidget);
    });

    testWidgets('Muestra Modo offline local y pendientes cuando no hay red',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: OracleSyncBanner(
              isOnline: false,
              pendingCount: 5,
            ),
          ),
        ),
      );

      expect(find.text('Modo offline local'), findsOneWidget);
      expect(find.text('Pendientes: 5'), findsOneWidget);
    });
  });
}
