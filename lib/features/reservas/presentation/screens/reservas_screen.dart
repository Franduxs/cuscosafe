import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/tour_coordinates.dart';
import '../../../../core/network/cuscosafe_api_client.dart';
import '../../../../core/widgets/oracle_sync_banner.dart';
import '../../../monitoring/data/datasources/operator_remote_datasource.dart';
import '../../../monitoring/domain/entities/tourist_live_status.dart';
import '../widgets/reservation_registration_form.dart';

/// Registro horario de llegada y salida en cada complejo del City Tour.
class ComplexScheduleRecord {
  final DateTime? llegada;
  final DateTime? salida;

  const ComplexScheduleRecord({
    this.llegada,
    this.salida,
  });

  ComplexScheduleRecord copyWith({
    DateTime? llegada,
    DateTime? salida,
  }) {
    return ComplexScheduleRecord(
      llegada: llegada ?? this.llegada,
      salida: salida ?? this.salida,
    );
  }

  int get completedMilestonesCount {
    int count = 0;
    if (llegada != null) count++;
    if (salida != null) count++;
    return count;
  }
}

/// Vista del tercer rol de la tesis: Área de Reservas de EPG YUYARIY S.A.C.
class ReservasScreen extends StatefulWidget {
  final CuscosafeApiClient? apiClient;
  final bool showMapTiles;
  final String? authToken;
  final VoidCallback? onLogoutTap;

  const ReservasScreen({
    super.key,
    this.apiClient,
    this.showMapTiles = true,
    this.authToken,
    this.onLogoutTap,
  });

  @override
  State<ReservasScreen> createState() => _ReservasScreenState();
}

class _ReservasScreenState extends State<ReservasScreen> {
  static const Duration _staleThreshold = Duration(minutes: 2);

  final TextEditingController _reasonController = TextEditingController();
  final TextEditingController _verifiedTimeController = TextEditingController();
  late final CuscosafeApiClient _apiClient;
  late Map<String, ComplexScheduleRecord> _schedules;

  String _selectedTourId = 'grupo-a';
  String _tourStatus = 'activo';
  String _currentPointName = 'Sacsayhuamán';
  DateTime? _tourStartedAt;
  DateTime? _tourFinishedAt;
  bool _usingLocalFallback = false;
  bool _showRegistrationForm = false;
  Map<String, dynamic>? _oracleMetrics;

  List<TourSummaryOption> _availableTours = const <TourSummaryOption>[
    TourSummaryOption(
      id: 'grupo-a',
      name: 'City Tour VR — Grupo A',
      tourName: 'City Tour VR',
      groupLabel: 'Grupo A',
      status: 'activo',
    ),
    TourSummaryOption(
      id: 'grupo-b',
      name: 'City Tour VR — Grupo B',
      tourName: 'City Tour VR',
      groupLabel: 'Grupo B',
      status: 'activo',
    ),
  ];

  bool _exceptionalAccessEnabled = false;
  String? _activeIncidentReason;
  String? _selectedIncidentId;
  DateTime? _accessGrantedAt;
  String? _validationError;
  String? _lastClosureNote;

  List<SeparationIncident> _incidents = const <SeparationIncident>[];
  List<TouristLiveStatus> _exceptionalTourists = const <TouristLiveStatus>[];
  List<Map<String, dynamic>> _authLogs = const <Map<String, dynamic>>[];
  List<RemoteTouristMessage> _messages = const <RemoteTouristMessage>[];
  List<RemoteSosAlert> _sosAlerts = const <RemoteSosAlert>[];

  @override
  void initState() {
    super.initState();
    _apiClient =
        widget.apiClient ?? CuscosafeApiClient(authToken: widget.authToken);
    _schedules = _createEmptySchedules();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _loadReservasState();
    });
  }

  @override
  void dispose() {
    _reasonController.dispose();
    _verifiedTimeController.dispose();
    super.dispose();
  }

  Map<String, ComplexScheduleRecord> _createEmptySchedules() {
    return <String, ComplexScheduleRecord>{
      for (final complex in TourCoordinates.officialComplexes)
        complex.id: const ComplexScheduleRecord(),
    };
  }

  Future<void> _loadReservasState() async {
    try {
      final Map<String, dynamic> data = await _apiClient.fetchState(
        role: 'reservas',
        tourId: _selectedTourId,
      );
      if (!mounted) return;
      _applyServerState(data);
    } catch (_) {
      if (!mounted) return;
      setState(() => _usingLocalFallback = true);
    }
  }

  void _applyServerState(Map<String, dynamic> data) {
    final Map<String, dynamic> tour = data['tour'] is Map
        ? Map<String, dynamic>.from(data['tour'] as Map)
        : <String, dynamic>{};

    final List<dynamic> rawTours = data['availableTours'] is List
        ? data['availableTours'] as List<dynamic>
        : const <dynamic>[];
    final List<dynamic> rawIncidents = data['incidents'] is List
        ? data['incidents'] as List<dynamic>
        : const <dynamic>[];
    final List<dynamic> rawTourists = data['tourists'] is List
        ? data['tourists'] as List<dynamic>
        : const <dynamic>[];

    final Map<String, dynamic> checkpoints = tour['checkpoints'] is Map
        ? Map<String, dynamic>.from(tour['checkpoints'] as Map)
        : <String, dynamic>{};

    final Map<String, ComplexScheduleRecord> parsedSchedules =
        _createEmptySchedules();
    for (final complex in TourCoordinates.officialComplexes) {
      final dynamic cpRaw = checkpoints[complex.id];
      if (cpRaw is Map) {
        parsedSchedules[complex.id] = ComplexScheduleRecord(
          llegada: cpRaw['arrivalAt'] != null
              ? DateTime.tryParse(cpRaw['arrivalAt'].toString())
              : null,
          salida: cpRaw['departureAt'] != null
              ? DateTime.tryParse(cpRaw['departureAt'].toString())
              : null,
        );
      }
    }

    final Map<String, dynamic> exc = tour['exceptionalAccess'] is Map
        ? Map<String, dynamic>.from(tour['exceptionalAccess'] as Map)
        : <String, dynamic>{};
    final String status = tour['status']?.toString() ?? 'activo';
    final bool locationsAccessible =
        data['locationsAccessible'] == true && status != 'finalizado';

    final List<TouristLiveStatus> parsedTourists = rawTourists
        .whereType<Map>()
        .map((raw) {
          final Map<String, dynamic> t = Map<String, dynamic>.from(raw);
          final bool consent = t['consentAuthorized'] == true;
          final Map<String, dynamic>? loc = t['lastLocation'] is Map
              ? Map<String, dynamic>.from(t['lastLocation'] as Map)
              : null;
          final bool hasLoc =
              locationsAccessible && consent && loc != null && loc['lat'] != null && loc['lng'] != null;
          final DateTime capturedAt = hasLoc
              ? (DateTime.tryParse(loc['capturedAt']?.toString() ?? '') ?? DateTime.now())
              : DateTime.now();
          final DateTime? receivedAt = hasLoc && loc['receivedAt'] != null
              ? DateTime.tryParse(loc['receivedAt'].toString())
              : null;
          final bool stale = hasLoc &&
              (loc['isStale'] == true ||
                  DateTime.now().difference(capturedAt) > _staleThreshold);

          return TouristLiveStatus(
            userId: t['id']?.toString() ?? 'T',
            name: t['name']?.toString() ?? 'Turista',
            position: LatLng(
              hasLoc
                  ? (loc['lat'] as num).toDouble()
                  : TourCoordinates.plazaDeArmas.latitude,
              hasLoc
                  ? (loc['lng'] as num).toDouble()
                  : TourCoordinates.plazaDeArmas.longitude,
            ),
            batteryLevel: 85,
            lastSeen: capturedAt,
            receivedAt: receivedAt,
            accuracyMeters:
                hasLoc ? (loc['accuracy'] as num?)?.round() : null,
            consentAuthorized: consent,
            hasLocation: hasLoc,
            state: stale ? TouristSafetyState.warning : TouristSafetyState.safe,
            statusMessage: hasLoc
                ? (stale ? 'Antigua (> 2 min)' : 'Reciente')
                : 'Sin ubicación autorizada',
          );
        })
        .toList();

    final List<RemoteTouristMessage> parsedMessages = data['messages'] is List
        ? (data['messages'] as List).whereType<Map>().map((m) => RemoteTouristMessage.fromJson(Map<String, dynamic>.from(m))).toList()
        : rawTourists.whereType<Map>().where((raw) => (raw['lastMessage']?.toString().trim() ?? '').isNotEmpty).map((raw) {
            final String name = raw['name']?.toString() ?? 'Turista';
            return RemoteTouristMessage(id: 'legacy-${raw['id'] ?? name}', tourId: _selectedTourId, touristId: raw['id']?.toString() ?? '', touristName: name, message: raw['lastMessage'].toString(), status: 'pendiente', createdAt: DateTime.now());
          }).toList();
    final List<RemoteSosAlert> parsedSos = data['sosAlerts'] is List
        ? (data['sosAlerts'] as List).whereType<Map>().map((a) => RemoteSosAlert.fromJson(Map<String, dynamic>.from(a))).toList()
        : const <RemoteSosAlert>[];
    final List<Map<String, dynamic>> parsedAuthLogs = data['authLogs'] is List
        ? (data['authLogs'] as List<dynamic>)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
        : const <Map<String, dynamic>>[];

    setState(() {
      _usingLocalFallback = false;
      _messages = parsedMessages;
      _sosAlerts = parsedSos;
      if (parsedAuthLogs.isNotEmpty) {
        _authLogs = parsedAuthLogs;
      }
      _apiClient
          .fetchMetrics(
            role: 'reservas',
            tourId: _selectedTourId,
            authToken: widget.authToken,
          )
          .then((m) {
        if (mounted) setState(() => _oracleMetrics = m);
      }).catchError((_) {});
      if (rawTours.isNotEmpty) {
        _availableTours = rawTours
            .whereType<Map>()
            .map((t) => TourSummaryOption.fromJson(Map<String, dynamic>.from(t)))
            .toList();
      }
      _tourStatus = status;
      _currentPointName =
          tour['currentPointName']?.toString() ?? _currentPointName;
      _tourStartedAt = tour['startedAt'] != null
          ? DateTime.tryParse(tour['startedAt'].toString())
          : null;
      _tourFinishedAt = tour['finishedAt'] != null
          ? DateTime.tryParse(tour['finishedAt'].toString())
          : null;
      _schedules = parsedSchedules;
      _incidents = rawIncidents
          .whereType<Map>()
          .map((i) => SeparationIncident.fromJson(Map<String, dynamic>.from(i)))
          .toList();
      _exceptionalAccessEnabled =
          locationsAccessible && exc['active'] == true;
      _activeIncidentReason =
          _exceptionalAccessEnabled ? exc['reason']?.toString() : null;
      _accessGrantedAt = _exceptionalAccessEnabled && exc['enabledAt'] != null
          ? DateTime.tryParse(exc['enabledAt'].toString())
          : null;
      _exceptionalTourists = parsedTourists;
      if (_selectedIncidentId != null &&
          !_incidents.any((i) => i.id == _selectedIncidentId)) {
        _selectedIncidentId = null;
      }
    });
  }

  String _formatTime(DateTime? dt) {
    if (dt == null) return '--:--';
    final DateTime local = dt.toLocal();
    final String hh = local.hour.toString().padLeft(2, '0');
    final String mm = local.minute.toString().padLeft(2, '0');
    final String ss = local.second.toString().padLeft(2, '0');
    return '$hh:$mm:$ss';
  }

  Future<void> _attendMessage(String messageId) async {
    try {
      await _apiClient.attendTouristMessage(messageId, operatorName: 'Reservas');
      await _loadReservasState();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No se pudo marcar el mensaje como atendido.')),
      );
    }
  }

  Future<void> _attendReservasSos(String sosId) async {
    try {
      await _apiClient.attendSos(sosId, operatorName: 'Reservas');
      await _loadReservasState();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No se pudo marcar el SOS como atendida.')),
      );
    }
  }

  Widget _buildMessageAndSosCards() {
    if (_messages.isEmpty && _sosAlerts.isEmpty) return const SizedBox.shrink();

    Widget buildCoordinates(double? lat, double? lng, int? accuracy) {
      if (lat == null || lng == null) return const SizedBox.shrink();
      if (!_exceptionalAccessEnabled) {
        return const Text('Coordenadas protegidas', style: TextStyle(fontSize: 11, color: AppColors.textSecondary));
      }
      return Text(
        'Coordenadas: ${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}${accuracy != null ? ' \u00b7 \u00b1$accuracy m' : ''}',
        style: const TextStyle(fontSize: 11, color: AppColors.textPrimary),
      );
    }

    return Column(
      children: [
        ..._messages.map((message) => _buildReservasEventCard(
              title: 'Mensaje de turista',
              touristName: message.touristName,
              message: message.message,
              status: message.isAttended ? 'Atendido' : 'Pendiente',
              capturedAt: message.createdAt,
              receivedAt: message.receivedAt,
              coordinates: buildCoordinates(message.lat, message.lng, message.accuracy),
              buttonLabel: message.isAttended ? null : 'Marcar mensaje como atendido',
              onAttend: message.isAttended ? null : () => _attendMessage(message.id),
            )),
        ..._sosAlerts.map((alert) => _buildReservasEventCard(
              title: 'Alerta SOS',
              touristName: alert.touristName,
              message: alert.message,
              status: alert.isAttended ? 'Atendida' : 'Pendiente',
              capturedAt: alert.capturedAt,
              receivedAt: alert.receivedAt,
              coordinates: buildCoordinates(alert.lat, alert.lng, alert.accuracy),
              buttonLabel: alert.isAttended ? null : 'Marcar SOS como atendida',
              onAttend: alert.isAttended ? null : () => _attendReservasSos(alert.id),
            )),
      ],
    );
  }

  Widget _buildReservasEventCard({
    required String title,
    required String touristName,
    required String message,
    required String status,
    required DateTime capturedAt,
    required DateTime? receivedAt,
    required Widget coordinates,
    required String? buttonLabel,
    required VoidCallback? onAttend,
  }) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.borderLight),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('$title · $touristName', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: AppColors.textPrimary))),
          Text(status, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 11, color: AppColors.textSecondary)),
        ]),
        const SizedBox(height: 4),
        Text(message, style: const TextStyle(fontSize: 12, color: AppColors.textPrimary)),
        Text('Captura: ${_formatTime(capturedAt)} · Recepción: ${_formatTime(receivedAt)}', style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
        coordinates,
        if (buttonLabel != null)
          ElevatedButton(onPressed: onAttend, child: Text(buttonLabel)),
      ]),
    );
  }

  DateTime _resolveLocalTimestamp(String? rawTime) {
    final DateTime now = DateTime.now();
    if (rawTime == null || rawTime.trim().isEmpty) return now;
    final RegExpMatch? match =
        RegExp(r'^(\d{2}):(\d{2})$').firstMatch(rawTime.trim());
    if (match == null) return now;
    final int hh = int.parse(match.group(1)!);
    final int mm = int.parse(match.group(2)!);
    return DateTime(now.year, now.month, now.day, hh, mm);
  }

  Future<void> _updateSchedule({
    required String action,
    String? pointId,
  }) async {
    final String? optionalTime = _verifiedTimeController.text.trim().isEmpty
        ? null
        : _verifiedTimeController.text.trim();

    try {
      await _apiClient.updateReservasSchedule(
        tourId: _selectedTourId,
        action: action,
        pointId: pointId,
        time: optionalTime,
      );
      await _loadReservasState();
      return;
    } on CuscosafeApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
      return;
    } catch (_) {
      // Fallback local si no hay conexión al servidor.
    }

    if (!mounted) return;
    final DateTime recordedAt = _resolveLocalTimestamp(optionalTime);
    setState(() {
      _usingLocalFallback = true;
      if (action == 'start') {
        _tourStatus = 'activo';
        _tourStartedAt = recordedAt;
        _tourFinishedAt = null;
      } else if (action == 'finish') {
        _tourStatus = 'finalizado';
        _tourFinishedAt = recordedAt;
        _exceptionalAccessEnabled = false;
      } else if (pointId != null) {
        final ComplexScheduleRecord current =
            _schedules[pointId] ?? const ComplexScheduleRecord();
        if (action == 'arrival') {
          _schedules[pointId] = current.copyWith(llegada: recordedAt);
          final complex = TourCoordinates.officialComplexes.firstWhere(
            (c) => c.id == pointId,
            orElse: () => TourCoordinates.officialComplexes.first,
          );
          _currentPointName = complex.name;
        } else if (action == 'departure') {
          _schedules[pointId] = current.copyWith(salida: recordedAt);
        }
      }
    });
  }

  Future<void> _enableExceptionalAccess() async {
    final String reason = _reasonController.text.trim();
    if (reason.isEmpty &&
        (_selectedIncidentId == null || _selectedIncidentId!.isEmpty)) {
      setState(() {
        _validationError =
            'Debe registrar un motivo por incidencia escalada para habilitar el acceso.';
      });
      return;
    }

    try {
      await _apiClient.setExceptionalAccess(
        tourId: _selectedTourId,
        action: 'enable',
        reason: reason.isNotEmpty ? reason : null,
        incidentId: _selectedIncidentId,
      );
      if (!mounted) return;
      setState(() {
        _validationError = null;
        _lastClosureNote = null;
      });
      await _loadReservasState();
      return;
    } on CuscosafeApiException catch (e) {
      if (!mounted) return;
      setState(() => _validationError = e.message);
      return;
    } catch (_) {
      // Fallback local si no hay conexión.
    }

    if (!mounted) return;
    setState(() {
      _usingLocalFallback = true;
      _exceptionalAccessEnabled = true;
      _activeIncidentReason =
          reason.isNotEmpty ? reason : 'Incidencia $_selectedIncidentId';
      _accessGrantedAt = DateTime.now();
      _validationError = null;
      _lastClosureNote = null;
      if (_exceptionalTourists.isEmpty) {
        _exceptionalTourists = <TouristLiveStatus>[
          TouristLiveStatus(
            userId: 'T-A2',
            name: 'Ana García',
            position: TourCoordinates.qoricancha,
            batteryLevel: 76,
            lastSeen: DateTime.now().subtract(const Duration(minutes: 3)),
            receivedAt: DateTime.now().subtract(const Duration(minutes: 2)),
            accuracyMeters: 12,
            consentAuthorized: true,
            hasLocation: true,
            state: TouristSafetyState.warning,
            statusMessage: 'Referencia local escalada (> 2 min)',
          ),
        ];
      }
    });
  }

  Future<void> _finalizeExceptionalAccess() async {
    try {
      await _apiClient.setExceptionalAccess(
        tourId: _selectedTourId,
        action: 'disable',
      );
      if (!mounted) return;
      final DateTime closedAt = DateTime.now();
      setState(() {
        _lastClosureNote =
            'Acceso excepcional finalizado a las ${_formatTime(closedAt)}. Acceso bloqueado nuevamente.';
        _reasonController.clear();
        _validationError = null;
      });
      await _loadReservasState();
      return;
    } catch (_) {
      // Fallback local si no hay conexión.
    }

    if (!mounted) return;
    final DateTime closedAt = DateTime.now();
    setState(() {
      _exceptionalAccessEnabled = false;
      _lastClosureNote =
          'Acceso excepcional finalizado a las ${_formatTime(closedAt)}. Acceso bloqueado nuevamente.';
      _activeIncidentReason = null;
      _accessGrantedAt = null;
      _reasonController.clear();
      _validationError = null;
    });
  }

  int get _totalCompletedMilestones {
    return _schedules.values.fold<int>(
      0,
      (sum, record) => sum + record.completedMilestonesCount,
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isTourFinished = _tourStatus == 'finalizado';
    final int totalPossible = TourCoordinates.officialComplexes.length * 2;

    return Scaffold(
      appBar: AppBar(
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: AppColors.corporateSlate,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Área de Reservas · YUYARIY',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 16,
                color: Colors.white,
              ),
            ),
            Text(
              'Horarios de Complejos y Acceso Excepcional',
              style: TextStyle(
                fontSize: 11,
                color: AppColors.primaryIncaGold,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        actions: [
          if (widget.onLogoutTap != null)
            TextButton.icon(
              onPressed: widget.onLogoutTap,
              icon: const Icon(Icons.logout, color: Colors.white, size: 18),
              label: const Text(
                'Cerrar sesión',
                style: TextStyle(color: Colors.white, fontSize: 12),
              ),
            ),
          IconButton(
            icon: const Icon(Icons.sync_outlined, color: Colors.white),
            tooltip: 'Sincronizar estado',
            onPressed: _loadReservasState,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          _buildAdminPanelHeader(),
          const SizedBox(height: 10),
          OracleSyncBanner(
            isOnline: !_usingLocalFallback,
            isSyncing: false,
            metrics: _oracleMetrics,
            onSyncPressed: _loadReservasState,
          ),
          const SizedBox(height: 10),
          _buildTourControlCard(isTourFinished),
          const SizedBox(height: 10),
          Align(alignment: Alignment.centerLeft, child: OutlinedButton.icon(
            onPressed: () => setState(() => _showRegistrationForm = !_showRegistrationForm),
            icon: const Icon(Icons.group_add),
            label: const Text('Registrar reserva'),
          )),
          if (_showRegistrationForm) ReservationRegistrationForm(
            availableTours: _availableTours.map((tour) => <String, dynamic>{'id': tour.id, 'name': tour.name, 'groupLabel': tour.groupLabel, 'tourName': tour.tourName}).toList(),
            initialTourId: _selectedTourId,
            apiClient: _apiClient,
            onSaved: (response) async {
              final dynamic reservation = response['reservation'];
              final String reservationId = reservation is Map ? (reservation['id']?.toString() ?? '?') : '?';
              if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Reserva $reservationId registrada.')));
              await _loadReservasState();
            },
          ),
          const SizedBox(height: 10),
          _buildIncidentsCard(),
          const SizedBox(height: 10),
          _buildExceptionalAccessCard(isTourFinished),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.cardWhite,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.borderLight, width: 1),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Expanded(
                  child: Text(
                    'Registro de horarios en los 8 complejos oficiales',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '$_totalCompletedMilestones / $totalPossible hitos',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.primaryTerracotta,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          ...TourCoordinates.officialComplexes.map(
            (complex) => _buildComplexCard(complex, isTourFinished),
          ),
          const SizedBox(height: 10),
          _buildMessageAndSosCards(),
          if (_authLogs.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.cardWhite,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.borderLight, width: 1),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Auditoría de Inicios de Sesión',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  ..._authLogs.take(5).map(
                    (log) => Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        '• ${log['username'] ?? ''} (${log['role'] ?? ''}) · ${log['action'] ?? ''} · ${log['createdAt'] ?? ''}',
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAdminPanelHeader() {
    const List<String> sections = <String>[
      'Control de Tour',
      'Incidentes',
      'Acceso Excepcional',
      '8 Complejos',
    ];
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.borderLight, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Panel de Administración · Reservas',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: sections
                .map(
                  (label) => Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceLight,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: AppColors.borderLight,
                        width: 1,
                      ),
                    ),
                    child: Text(
                      label,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildTourControlCard(bool isTourFinished) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.borderLight, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: _availableTours.any((t) => t.id == _selectedTourId)
                      ? _selectedTourId
                      : _availableTours.first.id,
                  isExpanded: true,
                  isDense: true,
                  decoration: InputDecoration(
                    labelText: 'Tour',
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    filled: true,
                    fillColor: AppColors.surfaceLight,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide:
                          const BorderSide(color: AppColors.borderLight, width: 1),
                    ),
                  ),
                  items: _availableTours
                      .map(
                        (t) => DropdownMenuItem<String>(
                          value: t.id,
                          child: Text(
                            '${t.name} (${t.id})',
                            style: const TextStyle(fontSize: 12),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    if (value == null || value == _selectedTourId) return;
                    setState(() => _selectedTourId = value);
                    _loadReservasState();
                  },
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: isTourFinished
                      ? AppColors.surfaceLight
                      : AppColors.statusSafe.withOpacity(0.14),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: isTourFinished
                        ? AppColors.offlineGrey
                        : AppColors.statusSafe,
                  ),
                ),
                child: Text(
                  isTourFinished ? 'Finalizado' : 'Activo',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: isTourFinished
                        ? AppColors.offlineGrey
                        : AppColors.statusSafe,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Inicio: ${_formatTime(_tourStartedAt)} · Cierre: ${_formatTime(_tourFinishedAt)} · Punto: $_currentPointName'
            '${_usingLocalFallback ? ' (local)' : ''}',
            style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              SizedBox(
                width: 120,
                child: TextField(
                  controller: _verifiedTimeController,
                  decoration: InputDecoration(
                    labelText: 'Hora (HH:mm)',
                    hintText: 'Opcional',
                    isDense: true,
                    filled: true,
                    fillColor: AppColors.surfaceLight,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        elevation: 0,
                        backgroundColor: AppColors.corporateSlate,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                      ),
                      onPressed: () => _updateSchedule(action: 'start'),
                      child: const Text(
                        'Registrar inicio',
                        style: TextStyle(fontSize: 11.5),
                      ),
                    ),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        elevation: 0,
                        foregroundColor: AppColors.sosEmergency,
                        side: const BorderSide(color: AppColors.sosEmergency),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                      ),
                      onPressed: isTourFinished
                          ? null
                          : () => _updateSchedule(action: 'finish'),
                      child: const Text(
                        'Finalizar tour',
                        style: TextStyle(fontSize: 11.5),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildIncidentsCard() {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.borderLight, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Incidencias escaladas del tour',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          if (_incidents.isEmpty)
            const Text(
              'No hay incidencias escaladas o reportadas en este tour.',
              style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
            )
          else
            ..._incidents.map((inc) {
              final bool isEscalated = inc.status == 'escalada_reservas';
              return Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.surfaceLight,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: isEscalated
                        ? AppColors.sosEmergency
                        : AppColors.borderLight,
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${inc.id} · ${inc.touristName}',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          ),
                          if (inc.steps.isNotEmpty)
                            Text(
                              'Último paso: ${inc.steps.last.label}',
                              style: const TextStyle(
                                fontSize: 11,
                                color: AppColors.textSecondary,
                              ),
                            ),
                        ],
                      ),
                    ),
                    Text(
                      inc.status,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: isEscalated
                            ? AppColors.sosEmergency
                            : AppColors.corporateSlate,
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildExceptionalAccessCard(bool isTourFinished) {
    final List<SeparationIncident> openIncidents =
        _incidents.where((i) => !i.isClosed).toList();
    final List<TouristLiveStatus> mappableTourists = _exceptionalTourists
        .where((t) => t.consentAuthorized && t.hasLocation)
        .toList();

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: _exceptionalAccessEnabled && !isTourFinished
              ? AppColors.statusWarning
              : AppColors.borderLight,
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                _exceptionalAccessEnabled && !isTourFinished
                    ? Icons.lock_open_outlined
                    : Icons.lock_outline,
                color: _exceptionalAccessEnabled && !isTourFinished
                    ? AppColors.statusWarning
                    : AppColors.corporateSlate,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _exceptionalAccessEnabled && !isTourFinished
                      ? 'Acceso excepcional a ubicaciones: HABILITADO'
                      : 'Acceso a ubicaciones: BLOQUEADO POR DEFECTO',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'El Área de Reservas tiene restringida la visualización de ubicaciones en tiempo real. '
            'Solo se habilita acceso excepcional al registrar un motivo por incidencia escalada.',
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 10),
          if (!_exceptionalAccessEnabled || isTourFinished) ...[
            if (openIncidents.isNotEmpty) ...[
              DropdownButtonFormField<String>(
                value: openIncidents.any((i) => i.id == _selectedIncidentId)
                    ? _selectedIncidentId
                    : null,
                isExpanded: true,
                isDense: true,
                decoration: InputDecoration(
                  labelText: 'Vincular incidencia (opcional)',
                  filled: true,
                  fillColor: AppColors.surfaceLight,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                items: [
                  const DropdownMenuItem<String>(
                    value: null,
                    child: Text('— Sin vincular —', style: TextStyle(fontSize: 12)),
                  ),
                  ...openIncidents.map(
                    (i) => DropdownMenuItem<String>(
                      value: i.id,
                      child: Text(
                        '${i.id} — ${i.touristName}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                ],
                onChanged: (value) {
                  setState(() => _selectedIncidentId = value);
                },
              ),
              const SizedBox(height: 8),
            ],
            TextField(
              controller: _reasonController,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: 'Motivo por incidencia escalada',
                hintText:
                    'Ej. Guía reporta retraso crítico o extravío en Sacsayhuamán',
                isDense: true,
                filled: true,
                fillColor: AppColors.surfaceLight,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide:
                      const BorderSide(color: AppColors.borderLight, width: 1),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide:
                      const BorderSide(color: AppColors.borderLight, width: 1),
                ),
              ),
            ),
            if (_validationError != null) ...[
              const SizedBox(height: 6),
              Text(
                _validationError!,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.sosEmergency,
                ),
              ),
            ],
            if (_lastClosureNote != null) ...[
              const SizedBox(height: 6),
              Text(
                _lastClosureNote!,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.statusSafe,
                ),
              ),
            ],
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  elevation: 0,
                  backgroundColor: AppColors.corporateSlate,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                onPressed: isTourFinished ? null : _enableExceptionalAccess,
                icon: const Icon(Icons.verified_user_outlined, size: 18),
                label: const Text('Habilitar acceso excepcional'),
              ),
            ),
          ] else ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.surfaceLight,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.borderLight, width: 1),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Motivo registrado: ${_activeIncidentReason ?? ''}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Habilitado a las ${_formatTime(_accessGrantedAt)} · Vista excepcional de referencia operativa',
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 170,
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.borderLight),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(9),
                  child: FlutterMap(
                    options: const MapOptions(
                      initialCenter: TourCoordinates.plazaDeArmas,
                      initialZoom: 13.0,
                    ),
                    children: [
                      if (widget.showMapTiles)
                        TileLayer(
                          urlTemplate:
                              'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                          userAgentPackageName: 'com.yuyariy.cuscosafe',
                          maxZoom: 19,
                        ),
                      PolygonLayer(
                        polygons: [
                          Polygon(
                            points: TourCoordinates.cityTourSafePolygon,
                            color: AppColors.primaryIncaGold.withOpacity(0.14),
                            borderColor: AppColors.primaryIncaGold,
                            borderStrokeWidth: 2,
                            isFilled: true,
                          ),
                        ],
                      ),
                      MarkerLayer(
                        markers: mappableTourists
                            .map(
                              (t) => Marker(
                                point: t.position,
                                width: 38,
                                height: 38,
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: t.state == TouristSafetyState.warning
                                        ? AppColors.statusWarning
                                        : AppColors.statusSafe,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: Colors.white,
                                      width: 2,
                                    ),
                                  ),
                                  child: const Icon(
                                    Icons.person,
                                    color: Colors.white,
                                    size: 18,
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            ..._exceptionalTourists.map((t) {
              final bool stale = t.hasLocation &&
                  DateTime.now().difference(t.lastSeen) > _staleThreshold;
              return Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.surfaceLight,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.borderLight),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${t.name} (${t.userId})',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                    if (!t.consentAuthorized || !t.hasLocation)
                      const Text(
                        'Sin ubicación autorizada o sin punto registrado.',
                        style: TextStyle(
                          fontSize: 11,
                          color: AppColors.textSecondary,
                        ),
                      )
                    else
                      Text(
                        'Coords: ${t.position.latitude.toStringAsFixed(5)}, ${t.position.longitude.toStringAsFixed(5)}'
                        ' · Captura: ${_formatTime(t.lastSeen)}'
                        '${t.receivedAt != null ? ' · Recepción: ${_formatTime(t.receivedAt)}' : ''}'
                        '${stale ? ' · Antigua (> 2 min)' : ''}',
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.textPrimary,
                        ),
                      ),
                  ],
                ),
              );
            }),
            const SizedBox(height: 6),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  elevation: 0,
                  foregroundColor: AppColors.sosEmergency,
                  side:
                      const BorderSide(color: AppColors.sosEmergency, width: 1),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                onPressed: _finalizeExceptionalAccess,
                icon: const Icon(Icons.lock_outline, size: 18),
                label: const Text('Finalizar acceso excepcional'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildComplexCard(TourComplex complex, bool isTourFinished) {
    final ComplexScheduleRecord record =
        _schedules[complex.id] ?? const ComplexScheduleRecord();

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.borderLight, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  complex.name,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              Text(
                '${complex.coordinates.latitude.toStringAsFixed(4)}, '
                '${complex.coordinates.longitude.toStringAsFixed(4)}',
                style: const TextStyle(
                  fontSize: 10.5,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            complex.subtitle,
            style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _buildMilestoneButton(
                complexId: complex.id,
                action: 'arrival',
                label: 'Llegada',
                recordedAt: record.llegada,
                disabled: isTourFinished,
              ),
              _buildMilestoneButton(
                complexId: complex.id,
                action: 'departure',
                label: 'Salida',
                recordedAt: record.salida,
                disabled: isTourFinished,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMilestoneButton({
    required String complexId,
    required String action,
    required String label,
    required DateTime? recordedAt,
    required bool disabled,
  }) {
    final bool hasTime = recordedAt != null;

    return OutlinedButton(
      style: OutlinedButton.styleFrom(
        elevation: 0,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        minimumSize: const Size(0, 32),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        backgroundColor:
            hasTime ? AppColors.corporateSlate : AppColors.surfaceLight,
        foregroundColor: hasTime ? Colors.white : AppColors.textPrimary,
        side: BorderSide(
          color: hasTime ? AppColors.corporateSlate : AppColors.borderLight,
          width: 1,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      onPressed: disabled
          ? null
          : () => _updateSchedule(action: action, pointId: complexId),
      child: Text(
        hasTime ? '$label: ${_formatTime(recordedAt)}' : label,
        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
      ),
    );
  }
}
