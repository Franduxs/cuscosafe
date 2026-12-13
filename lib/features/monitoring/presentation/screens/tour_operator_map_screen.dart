import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/tour_coordinates.dart';
import '../../../../core/network/cuscosafe_api_client.dart';
import '../../../../core/widgets/oracle_sync_banner.dart';
import '../../data/datasources/operator_remote_datasource.dart';
import '../../domain/entities/tourist_live_status.dart';

class TourOperatorMapScreen extends StatefulWidget {
  final String tourId;
  final bool showMapTiles;
  final OperatorRemoteDatasource? remoteDatasource;
  final CuscosafeApiClient? apiClient;
  final String? authToken;
  final VoidCallback? onLogoutTap;

  const TourOperatorMapScreen({
    super.key,
    this.tourId = 'grupo-a',
    this.showMapTiles = true,
    this.remoteDatasource,
    this.apiClient,
    this.authToken,
    this.onLogoutTap,
  });

  @override
  State<TourOperatorMapScreen> createState() => _TourOperatorMapScreenState();
}

class _TourOperatorMapScreenState extends State<TourOperatorMapScreen> {
  static const Duration _staleThreshold = Duration(minutes: 2);

  final MapController _mapController = MapController();
  final TextEditingController _incidentNoteController = TextEditingController();
  late final OperatorRemoteDatasource _datasource;

  String _selectedTourId = 'grupo-a';
  String _selectedIncidentTouristId = 'T-A1';
  String _technicianName = 'Carlos Quispe';
  String _guideName = 'Lucía Condori';
  String _tourStatus = 'activo';
  String _currentPointName = 'Sacsayhuamán';
  bool _usingLocalFallback = false;
  Map<String, dynamic>? _oracleMetrics;
  bool _isLoading = false;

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

  late List<TouristLiveStatus> _tourists;
  List<RemoteSosAlert> _sosAlerts = const <RemoteSosAlert>[];
  List<RemoteTouristMessage> _messages = const <RemoteTouristMessage>[];
  List<SeparationIncident> _incidents = const <SeparationIncident>[];
  List<Map<String, dynamic>> _authLogs = const <Map<String, dynamic>>[];

  @override
  void initState() {
    super.initState();
    _selectedTourId = widget.tourId;
    _datasource = widget.remoteDatasource ??
        OperatorRemoteDatasource(
          apiClient: widget.apiClient ??
              CuscosafeApiClient(authToken: widget.authToken),
        );
    _tourists = _buildFallbackTourists(_selectedTourId);
    if (_tourists.isNotEmpty) {
      _selectedIncidentTouristId = _tourists.first.userId;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _loadRemoteState();
    });
  }

  @override
  void dispose() {
    _incidentNoteController.dispose();
    super.dispose();
  }

  List<TouristLiveStatus> _buildFallbackTourists(String tourId) {
    final DateTime now = DateTime.now();
    if (tourId == 'grupo-b') {
      return <TouristLiveStatus>[
        TouristLiveStatus(
          userId: 'T-B1',
          name: 'Diego Rojas',
          position: TourCoordinates.plazaDeArmas,
          batteryLevel: 81,
          lastSeen: now.subtract(const Duration(seconds: 35)),
          receivedAt: now.subtract(const Duration(seconds: 30)),
          accuracyMeters: 6,
          consentAuthorized: true,
          hasLocation: true,
          state: TouristSafetyState.safe,
          statusMessage: 'En ruta nominal',
        ),
        TouristLiveStatus(
          userId: 'T-B2',
          name: 'Valeria Vega',
          position: TourCoordinates.qoricancha,
          batteryLevel: 68,
          lastSeen: now.subtract(const Duration(minutes: 4)),
          receivedAt: now.subtract(const Duration(minutes: 3)),
          accuracyMeters: 12,
          consentAuthorized: true,
          hasLocation: true,
          state: TouristSafetyState.warning,
          statusMessage: 'Referencia antigua (> 2 min)',
        ),
      ];
    }

    return <TouristLiveStatus>[
      TouristLiveStatus(
        userId: 'T-A1',
        name: 'Mateo Paredes',
        position: TourCoordinates.plazaDeArmas,
        batteryLevel: 90,
        lastSeen: now,
        consentAuthorized: false,
        hasLocation: false,
        locationRestrictedReason: 'sin_consentimiento',
        state: TouristSafetyState.safe,
        statusMessage: 'Sin autorización de ubicación',
      ),
      TouristLiveStatus(
        userId: 'T-A2',
        name: 'Ana García',
        position: TourCoordinates.sacsayhuaman,
        batteryLevel: 78,
        lastSeen: now.subtract(const Duration(seconds: 35)),
        receivedAt: now.subtract(const Duration(seconds: 28)),
        accuracyMeters: 8,
        consentAuthorized: true,
        hasLocation: true,
        state: TouristSafetyState.safe,
        statusMessage: 'En ruta nominal',
      ),
      TouristLiveStatus(
        userId: 'T-A3',
        name: 'Luis Mendoza',
        position: TourCoordinates.sanCristobal,
        batteryLevel: 62,
        lastSeen: now.subtract(const Duration(minutes: 4)),
        receivedAt: now.subtract(const Duration(minutes: 3)),
        accuracyMeters: 16,
        consentAuthorized: true,
        hasLocation: true,
        state: TouristSafetyState.warning,
        statusMessage: 'Referencia antigua (> 2 min)',
      ),
    ];
  }

  Future<void> _loadRemoteState() async {
    if (_isLoading) return;
    setState(() => _isLoading = true);

    try {
      final TechnicianRemoteState state =
          await _datasource.fetchTechnicianState(_selectedTourId);
      Map<String, dynamic>? metrics;
      List<Map<String, dynamic>> authLogs = const <Map<String, dynamic>>[];
      try {
        final CuscosafeApiClient metricsClient =
            widget.apiClient ?? CuscosafeApiClient(authToken: widget.authToken);
        metrics = await metricsClient.fetchMetrics(
          role: 'technician',
          tourId: _selectedTourId,
          authToken: widget.authToken,
        );
        if (widget.authToken != null && widget.authToken!.isNotEmpty) {
          final Map<String, dynamic> logsResp =
              await metricsClient.fetchAuthLogs(authToken: widget.authToken);
          final dynamic rawLogs = logsResp['logs'];
          if (rawLogs is List) {
            authLogs = rawLogs
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
          }
        }
      } catch (_) {
        metrics = null;
      }
      if (!mounted) return;
      setState(() {
        _usingLocalFallback = false;
        _oracleMetrics = metrics;
        _authLogs = authLogs;
        _technicianName = state.technicianName;
        _guideName = state.guideName;
        _tourStatus = state.tourStatus;
        _currentPointName = state.currentPointName;
        if (state.availableTours.isNotEmpty) {
          _availableTours = state.availableTours;
        }
        _tourists = state.tourists;
        _sosAlerts = state.sosAlerts;
        _messages = state.messages;
        _incidents = state.incidents;
        if (_tourists.isNotEmpty &&
            !_tourists.any((t) => t.userId == _selectedIncidentTouristId)) {
          _selectedIncidentTouristId = _tourists.first.userId;
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _usingLocalFallback = true;
        _tourists = _buildFallbackTourists(_selectedTourId);
        if (_tourists.isNotEmpty &&
            !_tourists.any((t) => t.userId == _selectedIncidentTouristId)) {
          _selectedIncidentTouristId = _tourists.first.userId;
        }
      });
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _attendMessage(String messageId) async {
    try {
      await _datasource.attendTouristMessage(messageId, technicianName: _technicianName);
      await _loadRemoteState();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No se pudo marcar el mensaje como atendido.')));
    }
  }

  Future<void> _attendSos(String sosId) async {
    try {
      await _datasource.attendSosAlert(
        sosId,
        technicianName: _technicianName,
      );
      await _loadRemoteState();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se pudo confirmar la atención SOS en el servidor.'),
        ),
      );
    }
  }

  Future<void> _createIncident() async {
    final String note = _incidentNoteController.text.trim();
    try {
      await _datasource.createIncident(
        tourId: _selectedTourId,
        touristId: _selectedIncidentTouristId,
        note: note,
      );
      _incidentNoteController.clear();
      await _loadRemoteState();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No se pudo registrar la incidencia en el servidor (verifica conexión).',
          ),
        ),
      );
    }
  }

  Future<void> _advanceIncident(String incId, String step) async {
    try {
      await _datasource.advanceIncidentStep(incId, step);
      await _loadRemoteState();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se pudo actualizar el paso de incidencia.'),
        ),
      );
    }
  }

  bool _isStaleReference(TouristLiveStatus tourist) {
    if (!tourist.hasLocation) return false;
    return DateTime.now().difference(tourist.lastSeen) > _staleThreshold;
  }

  String _formatTime(DateTime? dt) {
    if (dt == null) return '--:--:--';
    final DateTime local = dt.toLocal();
    final String hh = local.hour.toString().padLeft(2, '0');
    final String mm = local.minute.toString().padLeft(2, '0');
    final String ss = local.second.toString().padLeft(2, '0');
    return '$hh:$mm:$ss';
  }

  String _formatAge(DateTime capturedAt) {
    final Duration diff = DateTime.now().difference(capturedAt);
    if (diff.inSeconds < 60) {
      return 'Hace ${diff.inSeconds} s';
    }
    return 'Hace ${diff.inMinutes} min';
  }

  @override
  Widget build(BuildContext context) {
    final bool isTourFinished = _tourStatus == 'finalizado';
    final int visibleCount =
        _tourists.where((t) => !isTourFinished && t.consentAuthorized && t.hasLocation).length;
    final int warningCount =
        _tourists.where((t) => t.state == TouristSafetyState.warning).length;
    final int activeSosCount =
        _sosAlerts.where((a) => !a.isAttended).length;
    final int staleCount = _tourists.where(_isStaleReference).length;

    return Scaffold(
      appBar: AppBar(
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: AppColors.corporateSlate,
        leading: Padding(
          padding: const EdgeInsets.all(8.0),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppColors.primaryIncaGold, width: 1),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(7),
              child: Image.asset(
                'assets/icons/icon-192.png',
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => const Icon(
                  Icons.shield_outlined,
                  color: Colors.white,
                  size: 20,
                ),
              ),
            ),
          ),
        ),
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Centro de Control YUYARIY',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 16,
                color: Colors.white,
              ),
            ),
            Text(
              'Monitoreo Técnico · 8 Complejos Oficiales',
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
            tooltip: 'Actualizar desde servidor',
            onPressed: _loadRemoteState,
          ),
          IconButton(
            icon: const Icon(Icons.my_location, color: Colors.white),
            tooltip: 'Centrar en Plaza de Armas',
            onPressed: () {
              _mapController.move(TourCoordinates.plazaDeArmas, 13.4);
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 16),
        children: [
          _buildAdminPanelHeader(),
          const SizedBox(height: 10),
          OracleSyncBanner(
            isOnline: !_usingLocalFallback,
            isSyncing: _isLoading,
            metrics: _oracleMetrics,
            onSyncPressed: _loadRemoteState,
          ),
          const SizedBox(height: 10),
          _buildGroupSelectorCard(isTourFinished),
          const SizedBox(height: 10),
          _buildMetricsHUD(
            total: _tourists.length,
            visible: visibleCount,
            warnings: warningCount,
            sos: activeSosCount,
            stale: staleCount,
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: TourCoordinates.officialComplexes.length,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (ctx, idx) {
                final complex = TourCoordinates.officialComplexes[idx];
                return ActionChip(
                  elevation: 0,
                  backgroundColor: AppColors.cardWhite,
                  side: const BorderSide(color: AppColors.borderLight, width: 1),
                  label: Text(
                    complex.name,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  onPressed: () =>
                      _mapController.move(complex.coordinates, 15.5),
                );
              },
            ),
          ),
          const SizedBox(height: 6),
          _buildMapContainer(isTourFinished),
          const SizedBox(height: 8),
          _buildSosAlertsSection(),
          const SizedBox(height: 8),
          _buildMessagesSection(),
          const SizedBox(height: 8),
          _buildTouristsListSection(isTourFinished),
          const SizedBox(height: 8),
          _buildSeparationIncidentsSection(),
          if (_authLogs.isNotEmpty) ...[
            const SizedBox(height: 8),
            _buildAuthLogsSection(),
          ],
        ],
      ),
    );
  }

  Widget _buildAuthLogsSection() {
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
            'Auditoría de Inicios de Sesión',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          ..._authLogs.take(5).map((log) {
            final String user = log['username']?.toString() ?? 'operador';
            final String role = log['role']?.toString() ?? '';
            final String action = log['action']?.toString() ?? '';
            final String created = log['createdAt']?.toString() ?? '';
            return Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                '• $user ($role) · $action · $created',
                style: const TextStyle(
                  fontSize: 11,
                  color: AppColors.textSecondary,
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildAdminPanelHeader() {
    const List<String> sections = <String>[
      'Mapa en vivo',
      'Alertas SOS',
      'Turistas',
      'Incidentes',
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
            'Panel de Administración · Técnico',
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

  Widget _buildGroupSelectorCard(bool isTourFinished) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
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
                    labelText: 'Grupo / Tour',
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
                            '${t.groupLabel} (${t.id})',
                            style: const TextStyle(fontSize: 12),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    if (value == null || value == _selectedTourId) return;
                    setState(() => _selectedTourId = value);
                    _loadRemoteState();
                  },
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: _usingLocalFallback
                      ? AppColors.statusWarning.withOpacity(0.18)
                      : AppColors.surfaceLight,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: _usingLocalFallback
                        ? AppColors.statusWarning
                        : AppColors.borderLight,
                  ),
                ),
                child: Text(
                  _usingLocalFallback
                      ? 'Referencia local'
                      : (isTourFinished ? 'Finalizado' : 'En vivo'),
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Técnico: $_technicianName · Guía: $_guideName · Punto: $_currentPointName',
            style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }

  Widget _buildMapContainer(bool isTourFinished) {
    final List<TouristLiveStatus> mappableTourists = _tourists
        .where((t) => !isTourFinished && t.consentAuthorized && t.hasLocation)
        .toList();

    return SizedBox(
      height: 210,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.borderLight, width: 1),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(11),
          child: FlutterMap(
            mapController: _mapController,
            options: const MapOptions(
              initialCenter: TourCoordinates.plazaDeArmas,
              initialZoom: 13.0,
            ),
            children: [
              if (widget.showMapTiles)
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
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
                markers: [
                  ...TourCoordinates.officialComplexes.map(
                    (complex) => _buildHitoMarker(
                      complex.coordinates,
                      complex.name,
                      Icons.location_on_outlined,
                    ),
                  ),
                  _buildHitoMarker(
                    TourCoordinates.yuyariyOffice,
                    'YUYARIY S.A.C.',
                    Icons.vrpano_outlined,
                    color: AppColors.primaryTerracotta,
                  ),
                ],
              ),
              MarkerLayer(
                markers: mappableTourists.map(_buildTouristMarker).toList(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSosAlertsSection() {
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
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Text(
                  'Solicitudes SOS recibidas',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13.5,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${_sosAlerts.length} total',
                style: const TextStyle(
                  fontSize: 11,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (_sosAlerts.isEmpty)
            const Text(
              'No hay solicitudes SOS recibidas en este grupo.',
              style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
            )
          else
            ..._sosAlerts.map((alert) {
              return Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.surfaceLight,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: alert.isAttended
                        ? AppColors.borderLight
                        : AppColors.sosEmergency,
                    width: 1,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'SOS: ${alert.touristName} (${alert.id})',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        Text(
                          alert.isAttended ? 'Atendida' : 'Enviada / Recibida',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: alert.isAttended
                                ? AppColors.statusSafe
                                : AppColors.sosEmergency,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${alert.message} · Captura: ${_formatTime(alert.capturedAt)} · Recepción: ${_formatTime(alert.receivedAt)}',
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    if (alert.lat != null && alert.lng != null)
                      Text(
                        'Posición adjunta: ${alert.lat!.toStringAsFixed(5)}, ${alert.lng!.toStringAsFixed(5)}',
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    if (alert.wasOfflineCaptured)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.statusWarning.withOpacity(0.18),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: AppColors.statusWarning),
                          ),
                          child: const Text(
                            'Capturada sin conexión (wasOfflineCaptured)',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.corporateSlate,
                            ),
                          ),
                        ),
                      ),
                    if (alert.isAttended)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          'Atendida por ${alert.attendedBy ?? _technicianName} a las ${_formatTime(alert.attendedAt)}',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: AppColors.statusSafe,
                          ),
                        ),
                      )
                    else
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            elevation: 0,
                            backgroundColor: AppColors.statusSafe,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            minimumSize: const Size(0, 32),
                          ),
                          onPressed: () => _attendSos(alert.id),
                          child: const Text(
                            'Marcar como atendida',
                            style: TextStyle(fontSize: 11.5),
                          ),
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

  Widget _buildMessagesSection() {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: AppColors.cardWhite, borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.borderLight)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          const Text('Mensajes de turistas', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: AppColors.textPrimary)),
          Text('${_messages.length} total', style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
        ]),
        const SizedBox(height: 6),
        if (_messages.isEmpty) const Text('No hay mensajes de turistas.', style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
        ..._messages.map((message) => Container(
          margin: const EdgeInsets.only(bottom: 6), padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(color: AppColors.surfaceLight, borderRadius: BorderRadius.circular(8), border: Border.all(color: message.isAttended ? AppColors.borderLight : AppColors.primaryTerracotta)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [Expanded(child: Text('${message.touristName} (${message.id})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12))), Text(message.isAttended ? 'Atendido' : 'Pendiente', style: TextStyle(fontWeight: FontWeight.w700, color: message.isAttended ? AppColors.statusSafe : AppColors.primaryTerracotta))]),
            Text(message.message, style: const TextStyle(fontSize: 12, color: AppColors.textPrimary)),
            Text('Captura: ${_formatTime(message.createdAt)} \u00b7 Recepci\u00f3n: ${_formatTime(message.receivedAt)}', style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
            if (message.hasCoordinates) ...[
              Text('Coordenadas: ${message.lat!.toStringAsFixed(5)}, ${message.lng!.toStringAsFixed(5)}${message.accuracy != null ? ' \u00b7 \u00b1${message.accuracy} m' : ''}', style: const TextStyle(fontSize: 11, color: AppColors.textPrimary)),
              TextButton.icon(onPressed: () => _mapController.move(LatLng(message.lat!, message.lng!), 16), icon: const Icon(Icons.map_outlined, size: 16), label: const Text('Ver mensaje en mapa')),
            ],
            if (message.wasOfflineCaptured) const Text('Capturado sin conexi\u00f3n', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppColors.corporateSlate)),
            if (!message.isAttended) ElevatedButton(onPressed: () => _attendMessage(message.id), child: const Text('Marcar mensaje como atendido')),
          ]),
        )),
      ]),
    );
  }

  Widget _buildTouristsListSection(bool isTourFinished) {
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
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Text(
                  'Turistas Monitoreados',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13.5,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${_tourists.length} participantes',
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ..._tourists.map((t) {
            final bool canShowCoords =
                !isTourFinished && t.consentAuthorized && t.hasLocation;
            final bool stale = canShowCoords && _isStaleReference(t);
            final Color statusColor = !canShowCoords
                ? AppColors.offlineGrey
                : (stale
                    ? AppColors.statusWarning
                    : (t.state == TouristSafetyState.sosAlert
                        ? AppColors.sosEmergency
                        : AppColors.statusSafe));

            return Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.surfaceLight,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.borderLight, width: 1),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: AppColors.cardWhite,
                      shape: BoxShape.circle,
                      border: Border.all(color: statusColor, width: 1.5),
                    ),
                    child: Icon(
                      stale ? Icons.history_toggle_off : Icons.person_outline,
                      color: statusColor,
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${t.name} (${t.userId})',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ),
                            if (stale)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color:
                                      AppColors.statusWarning.withOpacity(0.2),
                                  borderRadius: BorderRadius.circular(6),
                                  border:
                                      Border.all(color: AppColors.statusWarning),
                                ),
                                child: const Text(
                                  '> 2 min',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.corporateSlate,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        if (!canShowCoords)
                          Text(
                            isTourFinished
                                ? 'Tour finalizado · Coordenadas cerradas.'
                                : (!t.consentAuthorized
                                    ? 'Sin consentimiento informado · Coordenadas ocultas.'
                                    : 'Autorizado · Sin punto recibido todavía.'),
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppColors.offlineGrey,
                            ),
                          )
                        else ...[
                          Text(
                            'Coords: ${t.position.latitude.toStringAsFixed(5)}, ${t.position.longitude.toStringAsFixed(5)}'
                            '${t.accuracyMeters != null ? ' (±${t.accuracyMeters} m)' : ''}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          Text(
                            'Captura: ${_formatTime(t.lastSeen)} (${_formatAge(t.lastSeen)})'
                            '${t.receivedAt != null ? ' · Recepción: ${_formatTime(t.receivedAt)}' : ''}',
                            style: const TextStyle(
                              fontSize: 10.5,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          if (stale)
                            const Text(
                              'Dato antiguo de referencia (> 2 min, no posición actual).',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.corporateSlate,
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                  if (canShowCoords)
                    IconButton(
                      icon: const Icon(
                        Icons.gps_fixed,
                        size: 18,
                        color: AppColors.primaryTerracotta,
                      ),
                      tooltip: 'Centrar en mapa',
                      onPressed: () {
                        _mapController.move(t.position, 16.0);
                      },
                    ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildSeparationIncidentsSection() {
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
            'Separación de turista (Procedimiento D)',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 13.5,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'El guía permanece con el grupo mientras se ejecuta llamada/WhatsApp, búsqueda presencial o escalamiento.',
            style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 8),
          if (_tourists.isNotEmpty)
            DropdownButtonFormField<String>(
              value: _tourists.any((t) => t.userId == _selectedIncidentTouristId)
                  ? _selectedIncidentTouristId
                  : _tourists.first.userId,
              isExpanded: true,
              isDense: true,
              decoration: InputDecoration(
                labelText: 'Turista separado',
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
              items: _tourists
                  .map(
                    (t) => DropdownMenuItem<String>(
                      value: t.userId,
                      child: Text(
                        '${t.name} (${t.userId})',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (value) {
                if (value != null) {
                  setState(() => _selectedIncidentTouristId = value);
                }
              },
            ),
          const SizedBox(height: 6),
          TextField(
            controller: _incidentNoteController,
            decoration: InputDecoration(
              labelText: 'Nota operativa de separación',
              hintText: 'Ej. No abordó transporte en Sacsayhuamán',
              isDense: true,
              filled: true,
              fillColor: AppColors.surfaceLight,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide:
                    const BorderSide(color: AppColors.borderLight, width: 1),
              ),
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                elevation: 0,
                backgroundColor: AppColors.corporateSlate,
                foregroundColor: Colors.white,
              ),
              onPressed: _createIncident,
              icon: const Icon(Icons.report_problem_outlined, size: 17),
              label: const Text('Registrar separación'),
            ),
          ),
          const SizedBox(height: 8),
          if (_incidents.isEmpty)
            const Text(
              'No hay incidencias de separación registradas en este grupo.',
              style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
            )
          else
            ..._incidents.map((inc) {
              return Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.surfaceLight,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.borderLight, width: 1),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${inc.touristName} · ${inc.id}',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        Text(
                          inc.status,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: inc.isClosed
                                ? AppColors.statusSafe
                                : AppColors.primaryTerracotta,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Guía permanece con el grupo: ${inc.guideWithGroup ? 'Sí' : 'No'}',
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    ...inc.steps.map(
                      (s) => Text(
                        '• ${_formatTime(s.at)} — ${s.label}',
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                    if (!inc.isClosed) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          _buildIncidentStepBtn(
                            inc.id,
                            'contacto_intentado',
                            '1. Llamada / WhatsApp',
                          ),
                          _buildIncidentStepBtn(
                            inc.id,
                            'busqueda_presencial',
                            '2. Búsqueda presencial',
                          ),
                          _buildIncidentStepBtn(
                            inc.id,
                            'escalada_reservas',
                            '3. Escalar a Reservas',
                          ),
                          _buildIncidentStepBtn(
                            inc.id,
                            'reincorporado',
                            '4. Marcar reincorporación',
                            highlight: true,
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildIncidentStepBtn(
    String incId,
    String step,
    String label, {
    bool highlight = false,
  }) {
    return OutlinedButton(
      style: OutlinedButton.styleFrom(
        elevation: 0,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        minimumSize: const Size(0, 28),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        backgroundColor:
            highlight ? AppColors.statusSafe.withOpacity(0.14) : AppColors.cardWhite,
        foregroundColor:
            highlight ? AppColors.statusSafe : AppColors.corporateSlate,
        side: BorderSide(
          color: highlight ? AppColors.statusSafe : AppColors.borderLight,
        ),
      ),
      onPressed: () => _advanceIncident(incId, step),
      child: Text(
        label,
        style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600),
      ),
    );
  }

  Marker _buildHitoMarker(
    LatLng pos,
    String label,
    IconData icon, {
    Color color = AppColors.corporateSlate,
  }) {
    return Marker(
      point: pos,
      width: 96,
      height: 46,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 1),
            ),
            child: Icon(icon, color: Colors.white, size: 13),
          ),
          const SizedBox(height: 1),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
            decoration: BoxDecoration(
              color: AppColors.cardWhite,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: AppColors.borderLight, width: 1),
            ),
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 8.5,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Marker _buildTouristMarker(TouristLiveStatus tourist) {
    final bool stale = _isStaleReference(tourist);

    Color markerColor;
    switch (tourist.state) {
      case TouristSafetyState.sosAlert:
        markerColor = AppColors.sosEmergency;
        break;
      case TouristSafetyState.warning:
        markerColor = AppColors.statusWarning;
        break;
      case TouristSafetyState.safe:
        markerColor = stale ? AppColors.offlineGrey : AppColors.statusSafe;
        break;
    }

    return Marker(
      point: tourist.position,
      width: 42,
      height: 42,
      child: GestureDetector(
        onTap: () => _showTouristDetailDialog(tourist),
        child: Container(
          decoration: BoxDecoration(
            color: markerColor,
            shape: BoxShape.circle,
            border: Border.all(
              color: stale ? AppColors.corporateSlate : Colors.white,
              width: 2,
            ),
          ),
          child: Icon(
            stale ? Icons.history_toggle_off : Icons.person,
            color: Colors.white,
            size: 20,
          ),
        ),
      ),
    );
  }

  Widget _buildMetricsHUD({
    required int total,
    required int visible,
    required int warnings,
    required int sos,
    required int stale,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.borderLight, width: 1),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _buildMetricItem('En Grupo', '$total', AppColors.corporateSlate),
          _buildMetricItem('Con GPS', '$visible', AppColors.statusSafe),
          _buildMetricItem('Alertas', '$warnings', AppColors.statusWarning),
          _buildMetricItem('SOS', '$sos', AppColors.sosEmergency),
          _buildMetricItem('Ref. >2m', '$stale', AppColors.offlineGrey),
        ],
      ),
    );
  }

  Widget _buildMetricItem(String label, String value, Color color) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: TextStyle(
            color: color,
            fontSize: 15,
            fontWeight: FontWeight.bold,
          ),
        ),
        Text(
          label,
          style: const TextStyle(color: AppColors.textSecondary, fontSize: 10),
        ),
      ],
    );
  }

  void _showTouristDetailDialog(TouristLiveStatus tourist) {
    final bool stale = _isStaleReference(tourist);

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.cardWhite,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: AppColors.borderLight, width: 1),
        ),
        title: Text(
          tourist.name,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('ID Turista: ${tourist.userId}'),
            const SizedBox(height: 6),
            Text('Estado: ${tourist.statusMessage}'),
            const SizedBox(height: 6),
            Text(
              'Captura (capturedAt): ${_formatTime(tourist.lastSeen)} (${_formatAge(tourist.lastSeen)})',
            ),
            if (tourist.receivedAt != null) ...[
              const SizedBox(height: 4),
              Text('Recepción (receivedAt): ${_formatTime(tourist.receivedAt)}'),
            ],
            if (stale) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.surfaceLight,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.statusWarning, width: 1),
                ),
                child: const Text(
                  'Antigüedad > 2 min: dato antiguo de referencia, no posición actual.',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cerrar'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              elevation: 0,
              backgroundColor: AppColors.primaryTerracotta,
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              Navigator.pop(ctx);
              _mapController.move(tourist.position, 16.0);
            },
            child: const Text('Localizar en Mapa'),
          ),
        ],
      ),
    );
  }
}
