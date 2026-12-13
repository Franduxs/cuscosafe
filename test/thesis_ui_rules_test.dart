import 'package:cuscosafe/core/network/cuscosafe_api_client.dart';
import 'package:cuscosafe/features/emergency/data/models/sos_alert_model.dart';
import 'package:cuscosafe/features/emergency/presentation/widgets/sos_one_touch_button.dart';
import 'package:cuscosafe/features/monitoring/data/datasources/operator_remote_datasource.dart';
import 'package:cuscosafe/features/monitoring/presentation/screens/tour_operator_map_screen.dart';
import 'package:cuscosafe/features/reservas/presentation/screens/reservas_screen.dart';
import 'package:cuscosafe/features/reservas/presentation/widgets/reservation_registration_form.dart';
import 'package:cuscosafe/features/tour_guide/presentation/screens/tourist_home_screen.dart';
import 'package:cuscosafe/features/tracking/data/datasources/sync_dispatcher.dart';
import 'package:cuscosafe/features/tracking/presentation/services/location_tracking_service.dart';
import 'package:cuscosafe/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

Future<void> _scrollUntilBuilt(
  WidgetTester tester,
  Finder finder, {
  double step = -500,
  int max = 20,
}) async {
  for (var i = 0; i < max && finder.evaluate().isEmpty; i++) {
    await tester.drag(find.byType(ListView).first, Offset(0, step));
    await tester.pumpAndSettle();
  }
}

class _FakeBackend {
  bool consentAuthorized = false;
  String tourStatus = 'activo';
  bool exceptionalActive = false;
  String exceptionalReason = '';
  String sosStatus = 'enviada_recibida';
  String? sosAttendedBy;
  String messageStatus = 'pendiente';
  String? messageAttendedBy;
  final List<Map<String, dynamic>> incidents = <Map<String, dynamic>>[];
  final Map<String, Map<String, String?>> checkpoints =
      <String, Map<String, String?>>{
    'qenqo': <String, String?>{'arrivalAt': null, 'departureAt': null},
    'tambomachay': <String, String?>{'arrivalAt': null, 'departureAt': null},
    'pucapucara': <String, String?>{'arrivalAt': null, 'departureAt': null},
    'sacsayhuaman': <String, String?>{'arrivalAt': null, 'departureAt': null},
    'sancristobal': <String, String?>{'arrivalAt': null, 'departureAt': null},
    'plaza_armas': <String, String?>{'arrivalAt': null, 'departureAt': null},
    'pampa_castillo': <String, String?>{'arrivalAt': null, 'departureAt': null},
    'qoricancha': <String, String?>{'arrivalAt': null, 'departureAt': null},
  };

  final List<String> calls = <String>[];

  CuscosafeApiClient createClient({bool failNetwork = false}) {
    return CuscosafeApiClient(
      handler: (String method, Uri uri, Map<String, dynamic>? body) async {
        calls.add('$method ${uri.path}');
        if (failNetwork) {
          throw const CuscosafeApiException(message: 'Sin conexión');
        }

        final DateTime now = DateTime.now().toUtc();
        final String nowIso = now.toIso8601String();
        final String staleIso =
            now.subtract(const Duration(minutes: 4)).toIso8601String();

        if (method == 'GET' && uri.path.endsWith('/state')) {
          final String role = uri.queryParameters['role'] ?? 'tourist';
          final String tourId = uri.queryParameters['tourId'] ?? 'grupo-a';
          final String touristId = uri.queryParameters['touristId'] ?? 'T-A1';

          if (role == 'tourist') {
            return <String, dynamic>{
              'role': 'tourist',
              'tourist': <String, dynamic>{
                'id': touristId,
                'tourId': 'grupo-a',
                'name': 'Mateo Paredes',
                'reservationId': null,
                'passportNumber': null,
                'tourType': null,
                'schedule': null,
                'shift': null,
                'hotel': null,
                'meetingPoint': null,
                'isLead': false,
                'consentAuthorized': consentAuthorized,
                'lastLocation': consentAuthorized
                    ? <String, dynamic>{
                        'lat': -13.5080,
                        'lng': -71.9816,
                        'accuracy': 10,
                        'capturedAt': nowIso,
                        'receivedAt': nowIso,
                      }
                    : null,
              },
              'tour': <String, dynamic>{
                'id': 'grupo-a',
                'name': 'City Tour VR — Grupo A',
                'status': tourStatus,
                'currentPointName': 'Sacsayhuamán',
              },
              'sosAlerts': <Map<String, dynamic>>[],
              'selectableTourists': <Map<String, dynamic>>[
                <String, dynamic>{'id': 'T-A1', 'name': 'Mateo Paredes', 'tourId': 'grupo-a', 'isLead': true},
              ],
              'availableTours': <Map<String, dynamic>>[
                <String, dynamic>{'id': 'grupo-a', 'name': 'City Tour VR · Grupo A', 'groupLabel': 'Grupo A'},
                <String, dynamic>{'id': 'grupo-b', 'name': 'City Tour VR · Grupo B', 'groupLabel': 'Grupo B'},
              ],
            };
          }

          if (role == 'technician') {
            return <String, dynamic>{
              'role': 'technician',
              'availableTours': <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'grupo-a',
                  'name': 'City Tour VR — Grupo A',
                  'tourName': 'City Tour VR',
                  'groupLabel': 'Grupo A',
                  'status': tourStatus,
                },
                <String, dynamic>{
                  'id': 'grupo-b',
                  'name': 'City Tour VR — Grupo B',
                  'tourName': 'City Tour VR',
                  'groupLabel': 'Grupo B',
                  'status': 'activo',
                },
              ],
              'tour': <String, dynamic>{
                'id': tourId,
                'name': 'City Tour VR — Grupo A',
                'tourName': 'City Tour VR',
                'groupLabel': tourId == 'grupo-b' ? 'Grupo B' : 'Grupo A',
                'technicianName': 'Carlos Quispe',
                'guideName': 'Lucía Condori',
                'status': tourStatus,
                'currentPointName': 'Sacsayhuamán',
              },
              'tourists': <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'T-A1',
                  'tourId': tourId,
                  'name': 'Mateo Paredes',
                  'consentAuthorized': false,
                  'locationRestrictedReason': 'sin_consentimiento',
                  'lastLocation': null,
                },
                <String, dynamic>{
                  'id': 'T-A3',
                  'tourId': tourId,
                  'name': 'Luis Mendoza',
                  'consentAuthorized': true,
                  'lastLocation': <String, dynamic>{
                    'lat': -13.5094,
                    'lng': -71.9803,
                    'accuracy': 16,
                    'capturedAt': staleIso,
                    'receivedAt': staleIso,
                    'isStale': true,
                  },
                },
              ],
              'sosAlerts': <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'SOS-TEST1',
                  'tourId': tourId,
                  'touristId': 'T-A3',
                  'touristName': 'Luis Mendoza',
                  'status': sosStatus,
                  'message': 'Solicitud de asistencia SOS',
                  'lat': -13.5094,
                  'lng': -71.9803,
                  'accuracy': 16,
                  'capturedAt': staleIso,
                  'receivedAt': nowIso,
                  'wasOfflineCaptured': true,
                  'attendedAt': sosStatus == 'atendida' ? nowIso : null,
                  'attendedBy': sosAttendedBy,
                },
              ],
              'messages': <Map<String, dynamic>>[
                <String, dynamic>{'id': 'MSG-TEST1', 'tourId': tourId, 'touristId': 'T-A3', 'touristName': 'Luis Mendoza', 'message': 'Necesito ayuda con mi reserva', 'status': messageStatus, 'createdAt': staleIso, 'receivedAt': nowIso, 'lat': -13.5094, 'lng': -71.9803, 'accuracy': 16, 'wasOfflineCaptured': true, 'attendedBy': messageAttendedBy},
              ],
              'incidents': incidents,
            };
          }

          return <String, dynamic>{
            'role': 'reservas',
            'availableTours': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 'grupo-a',
                'name': 'City Tour VR — Grupo A',
                'tourName': 'City Tour VR',
                'groupLabel': 'Grupo A',
                'status': tourStatus,
              },
              <String, dynamic>{
                'id': 'grupo-b',
                'name': 'City Tour VR — Grupo B',
                'tourName': 'City Tour VR',
                'groupLabel': 'Grupo B',
                'status': 'activo',
              },
            ],
            'tour': <String, dynamic>{
              'id': tourId,
              'name': 'City Tour VR — Grupo A',
              'status': tourStatus,
              'currentPointName': "Q'enqo",
              'startedAt': nowIso,
              'finishedAt': tourStatus == 'finalizado' ? nowIso : null,
              'checkpoints': checkpoints,
              'exceptionalAccess': <String, dynamic>{
                'active': exceptionalActive,
                'reason': exceptionalReason,
                'enabledAt': exceptionalActive ? nowIso : null,
              },
            },
            'locationsAccessible':
                exceptionalActive && tourStatus != 'finalizado',
            'tourists': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 'T-A1',
                'name': 'Mateo Paredes',
                'consentAuthorized': false,
              },
              if (exceptionalActive)
                <String, dynamic>{
                  'id': 'T-A2',
                  'name': 'Ana García',
                  'consentAuthorized': true,
                  'lastLocation': <String, dynamic>{
                    'lat': -13.5204,
                    'lng': -71.9754,
                    'accuracy': 10,
                    'capturedAt': staleIso,
                    'receivedAt': nowIso,
                    'isStale': true,
                  },
                },
            ],
            'messages': <Map<String, dynamic>>[
              <String, dynamic>{'id': 'MSG-TEST1', 'tourId': tourId, 'touristId': 'T-A3', 'touristName': 'Luis Mendoza', 'message': 'Necesito ayuda con mi reserva', 'status': messageStatus, 'createdAt': nowIso, 'receivedAt': nowIso, 'lat': -13.5094, 'lng': -71.9803},
            ],
            'sosAlerts': <Map<String, dynamic>>[
              <String, dynamic>{'id': 'SOS-TEST1', 'tourId': tourId, 'touristId': 'T-A3', 'touristName': 'Luis Mendoza', 'status': sosStatus, 'message': 'Solicitud de asistencia SOS', 'lat': -13.5094, 'lng': -71.9803, 'accuracy': 16, 'capturedAt': nowIso, 'receivedAt': nowIso, 'attendedBy': sosAttendedBy},
            ],
            'incidents': incidents,
          };
        }

        if (method == 'POST' && uri.path.endsWith('/tourist/consent')) {
          consentAuthorized = body?['authorized'] == true;
          return <String, dynamic>{
            'ok': true,
            'consentAuthorized': consentAuthorized,
          };
        }

        if (method == 'POST' && uri.path.endsWith('/public/reservas/registros')) {
          return <String, dynamic>{'ok': true, 'reservation': <String, dynamic>{'id': 'R-001'}, 'tourists': <Map<String, dynamic>>[]};
        }

        if (method == 'POST' && uri.path.contains('/tourist/messages/') && uri.path.endsWith('/attend')) {
          messageStatus = 'atendida';
          messageAttendedBy = body?['operatorName']?.toString() ?? 'Tecnico';
          return <String, dynamic>{'ok': true};
        }
        if (method == 'POST' && uri.path.contains('/sos/') && uri.path.endsWith('/attend')) {
          sosStatus = 'atendida';
          sosAttendedBy = body?['operatorName']?.toString() ?? body?['technicianName']?.toString() ?? 'Tecnico';
          return <String, dynamic>{'ok': true};
        }

        if (method == 'POST' && uri.path.endsWith('/incidents')) {
          final String nowIso = DateTime.now().toUtc().toIso8601String();
          final Map<String, dynamic> inc = <String, dynamic>{
            'id': 'INC-001',
            'tourId': body?['tourId'] ?? 'grupo-a',
            'touristId': body?['touristId'] ?? 'T-A1',
            'touristName': 'Mateo Paredes',
            'status': 'abierta',
            'currentStep': 'detectada',
            'guideWithGroup': true,
            'notes': body?['note'] ?? '',
            'createdAt': nowIso,
            'updatedAt': nowIso,
            'steps': <Map<String, dynamic>>[
              <String, dynamic>{
                'step': 'detectada',
                'label': 'Incidencia de separación registrada',
                'at': nowIso,
              },
            ],
          };
          incidents.insert(0, inc);
          return <String, dynamic>{'ok': true, 'incident': inc};
        }

        if (method == 'POST' && uri.path.contains('/incidents/') && uri.path.endsWith('/step')) {
          final String step = body?['step']?.toString() ?? 'contacto_intentado';
          if (incidents.isNotEmpty) {
            incidents.first['currentStep'] = step;
            if (step == 'escalada_reservas' || step == 'reincorporado') {
              incidents.first['status'] = step;
            }
            (incidents.first['steps'] as List<Map<String, dynamic>>).add(
              <String, dynamic>{
                'step': step,
                'label': step == 'reincorporado'
                    ? 'Turista reincorporado al grupo'
                    : 'Paso $step registrado',
                'at': DateTime.now().toUtc().toIso8601String(),
              },
            );
          }
          return <String, dynamic>{
            'ok': true,
            'incident': incidents.first,
          };
        }

        if (method == 'POST' && uri.path.endsWith('/reservas/schedule')) {
          final String action = body?['action']?.toString() ?? '';
          final String? pointId = body?['pointId']?.toString();
          final String nowIso = DateTime.now().toUtc().toIso8601String();
          if (action == 'finish') {
            tourStatus = 'finalizado';
            exceptionalActive = false;
          } else if (action == 'arrival' && pointId != null) {
            checkpoints[pointId]?['arrivalAt'] = nowIso;
          } else if (action == 'departure' && pointId != null) {
            checkpoints[pointId]?['departureAt'] = nowIso;
          }
          return <String, dynamic>{'ok': true};
        }

        if (method == 'POST' && uri.path.endsWith('/reservas/exceptional-access')) {
          final String action = body?['action']?.toString() ?? '';
          if (action == 'enable') {
            exceptionalActive = true;
            exceptionalReason = body?['reason']?.toString() ?? '';
          } else {
            exceptionalActive = false;
            exceptionalReason = '';
          }
          return <String, dynamic>{'ok': true};
        }

        return <String, dynamic>{'ok': true};
      },
    );
  }
}

void main() {
  group('CuscoSafeApp - Roles y Consentimiento (Procedimiento B)', () {
    testWidgets(
      'muestra solo vista Turista por defecto y oculta paneles Admin hasta iniciar sesión',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(412, 860);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final fakeBackend = _FakeBackend();
        final apiClient = fakeBackend.createClient();
        final trackingService = LocationTrackingService(
          positionResolver: () async => null,
        );
        final syncDispatcher = SyncDispatcher(
          apiClient: apiClient,
          enableConnectivityListener: false,
        );

        await tester.pumpWidget(
          CuscoSafeApp(
            apiClient: apiClient,
            trackingService: trackingService,
            syncDispatcher: syncDispatcher,
            showMapTiles: false,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Admin · Técnico'), findsNothing);
        expect(find.text('Admin · Reservas'), findsNothing);
        expect(find.text('Técnico'), findsNothing);
        expect(find.text('Reservas'), findsNothing);

        expect(trackingService.isTracking, isFalse);
        expect(trackingService.hasConsent, isFalse);
        expect(find.text('Autorizar ubicación durante el tour'), findsOneWidget);
        await _scrollUntilBuilt(
          tester,
          find.textContaining('Sin ubicación actual del turista'),
        );
        expect(
          find.textContaining('Sin ubicación actual del turista'),
          findsOneWidget,
        );

        await tester.tap(find.byTooltip('Operador'));
        await tester.pumpAndSettle();
        expect(find.text('Acceso de Operador'), findsOneWidget);
      },
    );

    testWidgets('valida campos obligatorios del formulario de reserva', (WidgetTester tester) async {
      final apiClient = CuscosafeApiClient(handler: (method, uri, body) async => <String, dynamic>{'ok': true});
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: ReservationRegistrationForm(
        availableTours: const <Map<String, dynamic>>[{'id': 'grupo-a', 'name': 'Grupo A'}],
        initialTourId: 'grupo-a', apiClient: apiClient, onSaved: (_) async {},
      ))));
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Guardar reserva'));
      await tester.tap(find.widgetWithText(FilledButton, 'Guardar reserva'));
      await tester.pumpAndSettle();
      expect(find.text('Campo obligatorio'), findsWidgets);
      expect(find.text('Punto de encuentro'), findsOneWidget);
    });

    testWidgets(
      'sincroniza consentimiento, captura punto de prueba y muestra medios alternativos',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(412, 860);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final fakeBackend = _FakeBackend();
        final apiClient = fakeBackend.createClient();
        final trackingService = LocationTrackingService(
          positionResolver: () async => null,
        );
        final syncDispatcher = SyncDispatcher(
          apiClient: apiClient,
          enableConnectivityListener: false,
        );
        final List<String> contactEvents = <String>[];

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<LocationTrackingService>.value(
                value: trackingService,
              ),
              ChangeNotifierProvider<SyncDispatcher>.value(
                value: syncDispatcher,
              ),
            ],
            child: MaterialApp(
              home: TouristHomeScreen(
                apiClient: apiClient,
                showMapTiles: false,
                onAlternativeContactTap: (action, target) {
                  contactEvents.add('$action:$target');
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Autorizar ubicación durante el tour'));
        await tester.pumpAndSettle();

        expect(fakeBackend.consentAuthorized, isTrue);
        expect(trackingService.hasConsent, isTrue);

        await tester.ensureVisible(find.text('Capturar punto de prueba'));
        await tester.tap(find.text('Capturar punto de prueba'));
        await tester.pumpAndSettle();

        expect(trackingService.lastCapturedAt, isNotNull);

        ScaffoldMessenger.of(
          tester.element(find.byType(TouristHomeScreen)),
        ).clearSnackBars();
        await tester.pumpAndSettle();
        final ScrollableState scrollable = tester.state<ScrollableState>(
          find
              .descendant(
                of: find.byType(ListView),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Llamar POLTUR'));
        await tester.tap(find.text('Llamar POLTUR'));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('SAMU 106'));
        await tester.tap(find.text('SAMU 106'));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('WhatsApp'));
        await tester.tap(find.text('WhatsApp'));
        await tester.pumpAndSettle();

        expect(contactEvents, contains('Llamar POLTUR:tel:+5184249654'));
        expect(contactEvents, contains('Llamar SAMU:tel:106'));
        expect(
          contactEvents.any((e) => e.startsWith('WhatsApp:https://api.whatsapp.com')),
          isTrue,
        );
      },
    );
  });

  group('SosOneTouchButton - Diseño sobrio, confirmación y 3 estados', () {
    testWidgets(
      'no usa ScaleTransition pulsante, exige confirmación y no inventa Plaza de Armas',
      (WidgetTester tester) async {
        final List<SosAlertModel> persistedAlerts = <SosAlertModel>[];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: SosOneTouchButton(
                    tourId: 'grupo-a',
                    userId: 'T-A1',
                    isOnline: false,
                    locationResolver: () async => null,
                    persistAlert: (model) async {
                      persistedAlerts.add(model);
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.byType(SosOneTouchButton),
            matching: find.byType(ScaleTransition),
          ),
          findsNothing,
        );

        expect(find.text('Pendiente de envío'), findsOneWidget);
        expect(find.text('Enviada / Recibida'), findsOneWidget);
        expect(find.text('Atendida'), findsOneWidget);

        await tester.tap(find.text('AUXILIO SOS'));
        await tester.pumpAndSettle();

        expect(find.text('Confirmar alerta SOS'), findsOneWidget);
        expect(persistedAlerts, isEmpty);

        await tester.tap(find.text('Confirmar SOS'));
        await tester.pumpAndSettle();

        expect(persistedAlerts.length, 1);
        expect(persistedAlerts.first.latitude, 0.0);
        expect(persistedAlerts.first.longitude, 0.0);
        expect(persistedAlerts.first.status, 'PENDING');
        expect(persistedAlerts.first.isSynced, isFalse);
        expect(persistedAlerts.first.wasOfflineCaptured, isTrue);

        expect(find.text('Estado SOS: Pendiente de envío'), findsWidgets);
        expect(
          find.textContaining('Sin coordenadas GPS disponibles'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Medios alternativos recomendados'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'refleja estados Enviada / Recibida y Atendida mediante statusOverride',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: SosOneTouchButton(
                tourId: 'grupo-a',
                userId: 'T-A1',
                statusOverride: SosWorkflowState.sentOrReceived,
              ),
            ),
          ),
        );
        expect(find.text('Estado SOS: Enviada / Recibida'), findsOneWidget);

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: SosOneTouchButton(
                tourId: 'grupo-a',
                userId: 'T-A1',
                statusOverride: SosWorkflowState.attended,
              ),
            ),
          ),
        );
        expect(find.text('Estado SOS: Atendida'), findsOneWidget);
      },
    );
  });

  group('TourOperatorMapScreen - Frescura, SOS y Procedimiento D', () {
    testWidgets(
      'oculta coordenadas sin consentimiento, marca > 2 min, atiende SOS y registra separación',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(412, 860);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final fakeBackend = _FakeBackend();
        final apiClient = fakeBackend.createClient();
        final datasource = OperatorRemoteDatasource(apiClient: apiClient);

        await tester.pumpWidget(
          MaterialApp(
            home: TourOperatorMapScreen(
              tourId: 'grupo-a',
              showMapTiles: false,
              remoteDatasource: datasource,
              apiClient: apiClient,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await _scrollUntilBuilt(
          tester,
          find.text('Marcar mensaje como atendido'),
        );
        expect(find.text('Necesito ayuda con mi reserva'), findsOneWidget);
        await tester.ensureVisible(find.text('Marcar mensaje como atendido'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Marcar mensaje como atendido'));
        await tester.pumpAndSettle();
        expect(fakeBackend.messageStatus, 'atendida');
        expect(find.text('Atendido'), findsOneWidget);

        await _scrollUntilBuilt(
          tester,
          find.text('Capturada sin conexión (wasOfflineCaptured)'),
          step: 500,
        );
        expect(
          find.text('Capturada sin conexión (wasOfflineCaptured)'),
          findsOneWidget,
        );
        await tester.ensureVisible(find.text('Marcar como atendida'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Marcar como atendida'));
        await tester.pumpAndSettle();

        expect(fakeBackend.sosStatus, 'atendida');
        expect(find.text('Atendida'), findsOneWidget);

        await _scrollUntilBuilt(
          tester,
          find.textContaining('Sin consentimiento informado · Coordenadas ocultas'),
        );
        expect(
          find.textContaining('Sin consentimiento informado · Coordenadas ocultas'),
          findsOneWidget,
        );
        expect(find.text('> 2 min'), findsOneWidget);

        await _scrollUntilBuilt(tester, find.text('Registrar separación'));
        await tester.ensureVisible(find.text('Registrar separación'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Registrar separación'));
        await tester.pumpAndSettle();

        expect(find.textContaining('INC-001'), findsOneWidget);
        await _scrollUntilBuilt(tester, find.text('4. Marcar reincorporación'));
        expect(find.text('4. Marcar reincorporación'), findsOneWidget);

        await tester.ensureVisible(find.text('4. Marcar reincorporación'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('4. Marcar reincorporación'));
        await tester.pumpAndSettle();

        expect(find.text('reincorporado'), findsOneWidget);
        expect(find.text('4. Marcar reincorporación'), findsNothing);
      },
    );
  });

  group('ReservasScreen - Horarios y Acceso Excepcional', () {
    testWidgets(
      'mantiene acceso restringido por defecto, exige motivo, permite finalizar y registra horarios',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(412, 860);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final fakeBackend = _FakeBackend();
        final apiClient = fakeBackend.createClient();

        await tester.pumpWidget(
          MaterialApp(
            home: ReservasScreen(
              apiClient: apiClient,
              showMapTiles: false,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Acceso a ubicaciones: BLOQUEADO POR DEFECTO'),
          findsOneWidget,
        );
        expect(find.text('Finalizar acceso excepcional'), findsNothing);
        await _scrollUntilBuilt(tester, find.text('Coordenadas protegidas'));
        await tester.ensureVisible(find.text('Coordenadas protegidas').first);
        expect(find.text('Coordenadas protegidas'), findsWidgets);
        expect(find.text('Marcar mensaje como atendido'), findsOneWidget);
        expect(find.text('Marcar SOS como atendida'), findsOneWidget);
        await tester.ensureVisible(find.text('Marcar SOS como atendida'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Marcar SOS como atendida'));
        await tester.pumpAndSettle();
        expect(fakeBackend.sosStatus, 'atendida');
        expect(find.text('Marcar SOS como atendida'), findsNothing);
        await _scrollUntilBuilt(tester, find.text('Marcar mensaje como atendido'));
        await tester.ensureVisible(find.text('Marcar mensaje como atendido'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Marcar mensaje como atendido'));
        await tester.pumpAndSettle();
        expect(fakeBackend.messageStatus, 'atendida');
        expect(find.text('Marcar mensaje como atendido'), findsNothing);
        await _scrollUntilBuilt(tester, find.text("Q'enqo"), step: 600);
        expect(find.text("Q'enqo"), findsOneWidget);

        // Sin motivo no habilita el acceso excepcional
        await _scrollUntilBuilt(
          tester,
          find.text('Habilitar acceso excepcional'),
          step: 600,
        );
        await tester.ensureVisible(find.text('Habilitar acceso excepcional'));
        await tester.tap(find.text('Habilitar acceso excepcional'));
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Debe registrar un motivo por incidencia escalada'),
          findsOneWidget,
        );
        expect(
          find.text('Acceso a ubicaciones: BLOQUEADO POR DEFECTO'),
          findsOneWidget,
        );

        // Con motivo registrado sí habilita, muestra coordenadas autorizadas y permite finalizar
        final Finder reasonField = find.widgetWithText(
          TextField,
          'Motivo por incidencia escalada',
        );
        await tester.ensureVisible(reasonField);
        await tester.enterText(
          reasonField,
          'Incidencia escalada: turista rezagado en Sacsayhuamán',
        );
        await tester.ensureVisible(find.text('Habilitar acceso excepcional'));
        await tester.tap(find.text('Habilitar acceso excepcional'));
        await tester.pumpAndSettle();

        expect(
          find.text('Acceso excepcional a ubicaciones: HABILITADO'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Incidencia escalada: turista rezagado en Sacsayhuamán'),
          findsOneWidget,
        );
        expect(find.textContaining('Ana García (T-A2)'), findsOneWidget);
        expect(find.text('Finalizar acceso excepcional'), findsOneWidget);
        await _scrollUntilBuilt(
          tester,
          find.textContaining('Coordenadas: -13.50940, -71.98030'),
        );
        await tester.ensureVisible(
          find.textContaining('Coordenadas: -13.50940, -71.98030').first,
        );
        expect(find.textContaining('Coordenadas: -13.50940, -71.98030'), findsWidgets);
        expect(find.text('Coordenadas protegidas'), findsNothing);

        await _scrollUntilBuilt(
          tester,
          find.text('Finalizar acceso excepcional'),
          step: 600,
        );
        await tester.ensureVisible(find.text('Finalizar acceso excepcional'));
        await tester.tap(find.text('Finalizar acceso excepcional'));
        await tester.pumpAndSettle();

        await _scrollUntilBuilt(
          tester,
          find.text('Acceso a ubicaciones: BLOQUEADO POR DEFECTO'),
          step: 600,
        );
        expect(
          find.text('Acceso a ubicaciones: BLOQUEADO POR DEFECTO'),
          findsOneWidget,
        );
        expect(find.text('Finalizar acceso excepcional'), findsNothing);

        // Registrar Llegada en Q'enqo (primer botón Llegada)
        await _scrollUntilBuilt(
          tester,
          find.widgetWithText(OutlinedButton, 'Llegada'),
        );
        final Finder firstArrivalBtn = find.widgetWithText(OutlinedButton, 'Llegada').first;
        await tester.ensureVisible(firstArrivalBtn);
        await tester.tap(firstArrivalBtn);
        await tester.pumpAndSettle();

        expect(find.textContaining('Llegada: '), findsOneWidget);
      },
    );
  });
}
