import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import '../../../../core/ai/heuristic_anomaly_detector.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/tour_coordinates.dart';
import '../../../../core/database/database_helper.dart';
import '../../../../core/network/cuscosafe_api_client.dart';
import '../../../../core/widgets/oracle_sync_banner.dart';
import '../../../emergency/data/models/sos_alert_model.dart';
import '../../../emergency/presentation/widgets/sos_one_touch_button.dart';
import '../../../tracking/data/datasources/sync_dispatcher.dart';
import '../../../tracking/presentation/services/location_tracking_service.dart';

class _TouristRosterOption {
  final String id;
  final String tourId;
  final String name;
  final bool isLead;

  const _TouristRosterOption({
    required this.id,
    required this.tourId,
    required this.name,
    this.isLead = false,
  });
}

class _RegistrationPersonControllers {
  final TextEditingController name = TextEditingController();
  final TextEditingController passport = TextEditingController();
  final TextEditingController phone = TextEditingController();
  void dispose() { name.dispose(); passport.dispose(); phone.dispose(); }
}

class _TouristRegistrationSheet extends StatefulWidget {
  final List<Map<String, dynamic>> availableTours;
  final String initialTourId;
  final CuscosafeApiClient apiClient;
  final Future<void> Function(Map<String, dynamic>) onSaved;
  const _TouristRegistrationSheet({super.key, required this.availableTours, required this.initialTourId, required this.apiClient, required this.onSaved});
  @override
  State<_TouristRegistrationSheet> createState() => _TouristRegistrationSheetState();
}

class _TouristRegistrationSheetState extends State<_TouristRegistrationSheet> {
  final _formKey = GlobalKey<FormState>();
  final _tourType = TextEditingController();
  final _schedule = TextEditingController();
  final _hotel = TextEditingController();
  final _meetingPoint = TextEditingController();
  final List<_RegistrationPersonControllers> _people = <_RegistrationPersonControllers>[
    _RegistrationPersonControllers(),
  ];
  late String _tourId = widget.initialTourId;
  String _shift = 'M';
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _tourType.dispose(); _schedule.dispose(); _hotel.dispose(); _meetingPoint.dispose();
    for (final person in _people) { person.dispose(); }
    super.dispose();
  }

  String? _required(String? value) => value == null || value.trim().isEmpty ? 'Campo obligatorio' : null;

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final Set<String> passports = <String>{};
    for (final person in _people) {
      final String passport = person.passport.text.trim().toLowerCase();
      if (!passports.add(passport)) {
        setState(() => _error = 'Hay pasaportes duplicados en la reserva.');
        return;
      }
    }
    setState(() { _sending = true; _error = null; });
    try {
      final Map<String, dynamic> result = await widget.apiClient.registerPublicReservation(
        tourId: _tourId, tourType: _tourType.text.trim(), schedule: _schedule.text.trim(),
        shift: _shift, hotel: _hotel.text.trim(), meetingPoint: _meetingPoint.text.trim(),
        tourists: _people.map((person) => <String, dynamic>{
          'name': person.name.text.trim(), 'passportNumber': person.passport.text.trim(),
          if (person.phone.text.trim().isNotEmpty) 'phone': person.phone.text.trim(),
        }).toList(),
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      await widget.onSaved(result);
    } on CuscosafeApiException catch (error) {
      if (mounted) setState(() { _error = error.message; _sending = false; });
    } catch (_) {
      if (mounted) setState(() { _error = 'No se pudo guardar la reserva. Inténtalo de nuevo.'; _sending = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final double bottom = MediaQuery.of(context).viewInsets.bottom;
    return SafeArea(child: Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, bottom + 16),
      child: Form(key: _formKey, child: SingleChildScrollView(child: Column(
        mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Registrar turista(s)', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(value: _tourId, isExpanded: true, decoration: const InputDecoration(labelText: 'Grupo operativo'),
            items: widget.availableTours.map((tour) { final String id = tour['id']?.toString() ?? ''; return DropdownMenuItem(value: id, child: Text(tour['groupLabel']?.toString() ?? tour['name']?.toString() ?? id, overflow: TextOverflow.ellipsis)); }).toList(),
            onChanged: _sending ? null : (value) { if (value != null) setState(() => _tourId = value); }),
          _field(_tourType, 'Tipo de tour', max: 120, validator: _required),
          _field(_schedule, 'Horario', hint: 'HH:mm', validator: (value) => value == null || !RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(value.trim()) ? 'Usa el formato HH:mm' : null),
          DropdownButtonFormField<String>(value: _shift, decoration: const InputDecoration(labelText: 'Turno'), items: const [DropdownMenuItem(value: 'M', child: Text('Mañana')), DropdownMenuItem(value: 'T', child: Text('Tarde'))], onChanged: _sending ? null : (value) { if (value != null) setState(() => _shift = value); }),
          _field(_hotel, 'Hotel o alojamiento', max: 160, validator: _required),
          _field(_meetingPoint, 'Punto de encuentro', max: 160),
          const SizedBox(height: 8),
          ..._people.asMap().entries.map((entry) {
            final int index = entry.key; final person = entry.value;
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [Expanded(child: Text(index == 0 ? 'Titular' : 'Turista ${index + 1}', style: const TextStyle(fontWeight: FontWeight.bold))), IconButton(tooltip: 'Quitar turista', onPressed: _sending || _people.length == 1 ? null : () => setState(() { _people.removeAt(index).dispose(); }), icon: const Icon(Icons.remove_circle_outline))]),
              _field(person.name, 'Nombre', max: 120, validator: _required),
              _field(person.passport, 'Pasaporte', max: 40, validator: _required),
              _field(person.phone, 'Teléfono', max: 40),
            ]);
          }),
          Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: _sending || _people.length >= 20 ? null : () => setState(() => _people.add(_RegistrationPersonControllers())), icon: const Icon(Icons.person_add_alt_1), label: const Text('Agregar persona'))),
          if (_error != null) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(_error!, style: const TextStyle(color: AppColors.sosEmergency))),
          SizedBox(width: double.infinity, child: FilledButton(onPressed: _sending ? null : _save, child: Text(_sending ? 'Guardando…' : 'Guardar reserva'))),
        ],
      ))),
    ));
  }

  Widget _field(TextEditingController controller, String label, {int? max, String? hint, String? Function(String?)? validator}) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: TextFormField(controller: controller, maxLength: max, validator: validator, decoration: InputDecoration(labelText: label, hintText: hint, counterText: '')),
  );
}

class TouristHomeScreen extends StatefulWidget {
  final String tourId;
  final String userId;
  final String touristName;
  final bool showMapTiles;
  final CuscosafeApiClient? apiClient;
  final DatabaseHelper? dbHelper;
  final void Function(String action, String target)? onAlternativeContactTap;
  final Future<LatLng?> Function()? sosLocationResolver;
  final Future<void> Function(SosAlertModel model)? persistSosAlert;
  final VoidCallback? onOperatorLoginTap;

  const TouristHomeScreen({
    super.key,
    this.tourId = 'grupo-a',
    this.userId = 'T-A1',
    this.touristName = 'Mateo Paredes',
    this.showMapTiles = true,
    this.apiClient,
    this.dbHelper,
    this.onAlternativeContactTap,
    this.sosLocationResolver,
    this.persistSosAlert,
    this.onOperatorLoginTap,
  });

  @override
  State<TouristHomeScreen> createState() => _TouristHomeScreenState();
}

class _TouristHomeScreenState extends State<TouristHomeScreen> {
  static const List<_TouristRosterOption> _defaultRoster = <_TouristRosterOption>[
    _TouristRosterOption(id: 'T-A1', tourId: 'grupo-a', name: 'Mateo Paredes'),
    _TouristRosterOption(id: 'T-A2', tourId: 'grupo-a', name: 'Ana García'),
    _TouristRosterOption(id: 'T-A3', tourId: 'grupo-a', name: 'Luis Mendoza'),
    _TouristRosterOption(id: 'T-A4', tourId: 'grupo-a', name: 'Sofía Torres'),
    _TouristRosterOption(id: 'T-B1', tourId: 'grupo-b', name: 'Diego Rojas'),
    _TouristRosterOption(id: 'T-B2', tourId: 'grupo-b', name: 'Valeria Vega'),
  ];

  late List<_TouristRosterOption> _roster;
  List<Map<String, dynamic>> _availableTours = <Map<String, dynamic>>[
    <String, dynamic>{'id': 'grupo-a', 'name': 'City Tour VR · Grupo A', 'groupLabel': 'Grupo A'},
    <String, dynamic>{'id': 'grupo-b', 'name': 'City Tour VR · Grupo B', 'groupLabel': 'Grupo B'},
  ];
  String? _activeReservationId;
  String? _activePassport;
  String? _activeTourType;
  String? _activeSchedule;
  String? _activeShift;
  String? _activeHotel;
  String? _activeMeetingPoint;
  bool _activeIsLead = false;

  final MapController _mapController = MapController();

  late String _selectedTouristId;
  late String _selectedTourId;
  late String _selectedTouristName;

  String _tourName = 'City Tour VR — Grupo A';
  String _tourStatus = 'activo';
  String _currentPointName = 'Sacsayhuamán';
  bool _serverOnline = false;
  bool _isLoadingRemote = false;

  LatLng? _serverLocation;
  DateTime? _serverCapturedAt;
  DateTime? _serverReceivedAt;
  int? _serverAccuracy;

  SosWorkflowState? _sosStatusOverride;
  String? _sosDetail;
  String? _lastSentMessage;
  bool _sendingMessage = false;
  final TextEditingController _messageController = TextEditingController();

  static const MethodChannel _updaterChannel =
      MethodChannel('cuscosafe/updater');

  CuscosafeApiClient get _apiClient =>
      widget.apiClient ?? context.read<SyncDispatcher>().apiClient;

  DatabaseHelper get _dbHelper => widget.dbHelper ?? DatabaseHelper.instance;

  @override
  void initState() {
    super.initState();
    _roster = List<_TouristRosterOption>.of(_defaultRoster);
    _selectedTouristId = widget.userId;
    _selectedTourId = widget.tourId;
    _selectedTouristName = widget.touristName;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Procedimiento B: NO iniciar rastreo GPS automático sin consentimiento explícito.
      context.read<SyncDispatcher>().initialize();
      _loadTouristState();
    });
  }

  String _formatTime(DateTime? dt) {
    if (dt == null) return 'Sin registro';
    final DateTime local = dt.toLocal();
    final String hh = local.hour.toString().padLeft(2, '0');
    final String mm = local.minute.toString().padLeft(2, '0');
    final String ss = local.second.toString().padLeft(2, '0');
    return '$hh:$mm:$ss';
  }

  Future<void> _loadTouristState() async {
    if (_isLoadingRemote) return;
    setState(() => _isLoadingRemote = true);

    final LocationTrackingService trackingService =
        context.read<LocationTrackingService>();
    final SyncDispatcher syncDispatcher = context.read<SyncDispatcher>();

    Map<String, dynamic>? serverData;
    try {
      serverData = await _apiClient.fetchState(
        role: 'tourist',
        touristId: _selectedTouristId,
      );
      _serverOnline = true;
      syncDispatcher.setOnlineStatus(true);
    } catch (_) {
      _serverOnline = false;
    }

    Map<String, dynamic>? latestLocalSos;
    try {
      latestLocalSos =
          await _dbHelper.getLatestSosEventForUser(_selectedTouristId);
    } catch (_) {
      latestLocalSos = null;
    }

    if (!mounted) return;

    if (serverData != null) {
      final Map<String, dynamic> tourMap = serverData['tour'] is Map
          ? Map<String, dynamic>.from(serverData['tour'] as Map)
          : <String, dynamic>{};
      final Map<String, dynamic> touristMap = serverData['tourist'] is Map
          ? Map<String, dynamic>.from(serverData['tourist'] as Map)
          : <String, dynamic>{};

      final List<dynamic> selectable = serverData['selectableTourists'] is List
          ? serverData['selectableTourists'] as List<dynamic>
          : const <dynamic>[];
      final List<dynamic> tours = serverData['availableTours'] is List
          ? serverData['availableTours'] as List<dynamic>
          : const <dynamic>[];
      for (final dynamic raw in selectable) {
        if (raw is! Map) continue;
        final Map<String, dynamic> item = Map<String, dynamic>.from(raw);
        final String id = item['id']?.toString() ?? '';
        if (id.isEmpty) continue;
        final int existing = _roster.indexWhere((option) => option.id == id);
        final _TouristRosterOption option = _TouristRosterOption(
          id: id,
          name: item['name']?.toString() ?? id,
          tourId: item['tourId']?.toString() ?? 'grupo-a',
          isLead: item['isLead'] == true,
        );
        if (existing < 0) {
          _roster.add(option);
        } else {
          _roster[existing] = option;
        }
      }

      final bool serverConsent = touristMap['consentAuthorized'] == true;
      final String serverTourStatus =
          tourMap['status']?.toString() ?? _tourStatus;

      if (serverTourStatus == 'finalizado') {
        if (trackingService.hasConsent || trackingService.isTracking) {
          await trackingService.stopTracking();
        }
      } else if (serverConsent != trackingService.hasConsent &&
          !trackingService.isTracking) {
        trackingService.setConsentState(serverConsent);
      }

      final Map<String, dynamic>? lastLoc = touristMap['lastLocation'] is Map
          ? Map<String, dynamic>.from(touristMap['lastLocation'] as Map)
          : null;

      final List<dynamic> remoteAlerts = serverData['sosAlerts'] is List
          ? serverData['sosAlerts'] as List<dynamic>
          : const <dynamic>[];

      Map<String, dynamic>? latestRemoteSos;
      if (remoteAlerts.isNotEmpty && remoteAlerts.first is Map) {
        latestRemoteSos = Map<String, dynamic>.from(remoteAlerts.first as Map);
        final String remoteStatus =
            latestRemoteSos['status']?.toString() ?? 'enviada_recibida';
        if (remoteStatus == 'atendida') {
          try {
            await _dbHelper.updateSosEventFromRemote(
              userId: _selectedTouristId,
              remoteId: latestRemoteSos['id']?.toString(),
              status: 'RESOLVED',
              attendedBy: latestRemoteSos['attendedBy']?.toString(),
              attendedAt: latestRemoteSos['attendedAt'] != null
                  ? DateTime.tryParse(latestRemoteSos['attendedAt'].toString())
                  : null,
            );
            latestLocalSos =
                await _dbHelper.getLatestSosEventForUser(_selectedTouristId);
          } catch (_) {
            // Ignorar si SQLite no está disponible en pruebas.
          }
        }
      }

      if (!mounted) return;
      setState(() {
        if (tours.isNotEmpty) {
          _availableTours = tours
              .whereType<Map>()
              .map((item) => Map<String, dynamic>.from(item))
              .toList();
        }
        _activeReservationId = touristMap['reservationId']?.toString();
        _activePassport = touristMap['passportNumber']?.toString();
        _activeTourType = touristMap['tourType']?.toString();
        _activeSchedule = touristMap['schedule']?.toString();
        _activeShift = touristMap['shift']?.toString();
        _activeHotel = touristMap['hotel']?.toString();
        _activeMeetingPoint = touristMap['meetingPoint']?.toString();
        _activeIsLead = touristMap['isLead'] == true;
        _tourName = tourMap['name']?.toString() ?? _tourName;
        _tourStatus = serverTourStatus;
        _currentPointName =
            tourMap['currentPointName']?.toString() ?? _currentPointName;
        _selectedTourId =
            touristMap['tourId']?.toString() ?? _selectedTourId;
        _selectedTouristName =
            touristMap['name']?.toString() ?? _selectedTouristName;
        _lastSentMessage = touristMap['lastMessage']?.toString();

        if (lastLoc != null &&
            lastLoc['lat'] != null &&
            lastLoc['lng'] != null &&
            serverConsent &&
            serverTourStatus != 'finalizado') {
          _serverLocation = LatLng(
            (lastLoc['lat'] as num).toDouble(),
            (lastLoc['lng'] as num).toDouble(),
          );
          _serverCapturedAt = lastLoc['capturedAt'] != null
              ? DateTime.tryParse(lastLoc['capturedAt'].toString())
              : null;
          _serverReceivedAt = lastLoc['receivedAt'] != null
              ? DateTime.tryParse(lastLoc['receivedAt'].toString())
              : null;
          _serverAccuracy = (lastLoc['accuracy'] as num?)?.round();
        } else {
          _serverLocation = null;
          _serverCapturedAt = null;
          _serverReceivedAt = null;
          _serverAccuracy = null;
        }

        _applyResolvedSosState(
          latestLocalSos: latestLocalSos,
          latestRemoteSos: latestRemoteSos,
        );
      });
    } else {
      setState(() {
        _applyResolvedSosState(
          latestLocalSos: latestLocalSos,
          latestRemoteSos: null,
        );
      });
    }

    if (mounted) {
      setState(() => _isLoadingRemote = false);
    }
  }

  void _applyResolvedSosState({
    required Map<String, dynamic>? latestLocalSos,
    required Map<String, dynamic>? latestRemoteSos,
  }) {
    final bool hasUnsyncedLocal =
        latestLocalSos != null && (latestLocalSos['is_synced'] as int? ?? 0) == 0;

    if (hasUnsyncedLocal) {
      _sosStatusOverride = SosWorkflowState.pending;
      _sosDetail =
          'Guardada localmente como Pendiente de envío. Usa llamada, WhatsApp o aviso presencial.';
      return;
    }

    if (latestRemoteSos != null) {
      final String status = latestRemoteSos['status']?.toString() ?? '';
      final String id = latestRemoteSos['id']?.toString() ?? '';
      if (status == 'atendida') {
        final String by = latestRemoteSos['attendedBy']?.toString() ?? 'Técnico';
        final DateTime? at = latestRemoteSos['attendedAt'] != null
            ? DateTime.tryParse(latestRemoteSos['attendedAt'].toString())
            : null;
        _sosStatusOverride = SosWorkflowState.attended;
        _sosDetail = 'Atendida ($id) por $by a las ${_formatTime(at)}.';
      } else {
        final DateTime? rec = latestRemoteSos['receivedAt'] != null
            ? DateTime.tryParse(latestRemoteSos['receivedAt'].toString())
            : null;
        _sosStatusOverride = SosWorkflowState.sentOrReceived;
        _sosDetail = 'Recibida en control ($id) a las ${_formatTime(rec)}.';
      }
      return;
    }

    if (latestLocalSos != null) {
      final String localStatus = latestLocalSos['status']?.toString() ?? '';
      if (localStatus == 'RESOLVED') {
        final String by = latestLocalSos['attended_by']?.toString() ?? 'Técnico';
        _sosStatusOverride = SosWorkflowState.attended;
        _sosDetail = 'Atendida por $by.';
      } else {
        _sosStatusOverride = SosWorkflowState.sentOrReceived;
        _sosDetail = 'Sincronizada con el servidor.';
      }
      return;
    }

    _sosStatusOverride = null;
    _sosDetail = null;
  }

  Future<void> _onSelectTourist(String? newId) async {
    if (newId == null || newId == _selectedTouristId) return;
    final _TouristRosterOption chosen = _roster.firstWhere(
      (t) => t.id == newId,
      orElse: () => _roster.first,
    );

    final LocationTrackingService trackingService =
        context.read<LocationTrackingService>();
    if (trackingService.isTracking || trackingService.hasConsent) {
      await trackingService.stopTracking();
    }

    if (!mounted) return;
    setState(() {
      _selectedTouristId = chosen.id;
      _selectedTourId = chosen.tourId;
      _selectedTouristName = chosen.name;
      _serverLocation = null;
      _serverCapturedAt = null;
      _serverReceivedAt = null;
      _serverAccuracy = null;
      _sosStatusOverride = null;
      _sosDetail = null;
    });

    await _loadTouristState();
  }

  Future<void> _toggleConsent(
    LocationTrackingService trackingService,
    SyncDispatcher syncDispatcher,
  ) async {
    if (_tourStatus == 'finalizado') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('El tour ha finalizado; el seguimiento está cerrado.'),
        ),
      );
      return;
    }

    final bool currentlyActive =
        trackingService.hasConsent || trackingService.isTracking;
    final bool nextAuthorized = !currentlyActive;

    try {
      await _apiClient.setTouristConsent(
        touristId: _selectedTouristId,
        authorized: nextAuthorized,
      );
      syncDispatcher.setOnlineStatus(true);
    } on CuscosafeApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
      if (e.statusCode == 403) {
        await _loadTouristState();
        return;
      }
    } catch (_) {
      // Sin conexión: permitir activar/revocar localmente para operación offline-first.
    }

    if (!mounted) return;
    if (!nextAuthorized) {
      await trackingService.stopTracking();
      if (!mounted) return;
      setState(() {
        _serverLocation = null;
        _serverCapturedAt = null;
        _serverReceivedAt = null;
        _serverAccuracy = null;
      });
      await _loadTouristState();
      return;
    }

    final bool started = await trackingService.startTracking(
      tourId: _selectedTourId,
      userId: _selectedTouristId,
      onPointCaptured: () async {
        await syncDispatcher.refreshPendingCount();
        if (syncDispatcher.isOnline) {
          await syncDispatcher.syncPendingData();
        }
      },
    );

    if (!started && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Consentimiento activo. GPS de hardware no disponible: puedes usar "Capturar punto de prueba".',
          ),
        ),
      );
    }

    await _loadTouristState();
  }

  Future<void> _captureManualPoint(
    LocationTrackingService trackingService,
    SyncDispatcher syncDispatcher,
  ) async {
    if (!trackingService.hasConsent || _tourStatus == 'finalizado') return;

    final bool captured = await trackingService.captureManualPoint(
      tourId: _selectedTourId,
      userId: _selectedTouristId,
      onPointCaptured: () => syncDispatcher.refreshPendingCount(),
    );

    if (!captured || !mounted) return;

    if (syncDispatcher.isOnline) {
      await syncDispatcher.syncPendingData();
      await _loadTouristState();
    }

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          syncDispatcher.isOnline
              ? 'Punto capturado y sincronizado. Pendientes SQLite: ${syncDispatcher.pendingLocationsCount}.'
              : 'Punto guardado en SQLite (pendientes: ${syncDispatcher.pendingLocationsCount}).',
        ),
      ),
    );
  }

  Future<void> _handleAlternativeContact(String action, String target) async {
    if (widget.onAlternativeContactTap != null) {
      widget.onAlternativeContactTap!(action, target);
    }

    try {
      await Clipboard.setData(ClipboardData(text: target));
    } catch (_) {
      // Ignorar si clipboard no está disponible.
    }

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$action: $target (copiado al portapapeles).'),
      ),
    );
  }

  Future<void> _checkAppUpdate() async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    try {
      final ApkReleaseInfo info = await _apiClient.checkLatestApkRelease();
      if (!mounted) return;
      final DateTime localDate = info.updatedAt.toLocal();
      final String dateLabel =
          '${localDate.year.toString().padLeft(4, '0')}-'
          '${localDate.month.toString().padLeft(2, '0')}-'
          '${localDate.day.toString().padLeft(2, '0')} '
          '${localDate.hour.toString().padLeft(2, '0')}:'
          '${localDate.minute.toString().padLeft(2, '0')}';
      final String sizeMb = (info.sizeBytes / (1024 * 1024)).toStringAsFixed(1);

      await showDialog<void>(
        context: context,
        builder: (BuildContext dialogContext) {
          return AlertDialog(
            title: const Text('Actualización de CuscoSafe'),
            content: Text(
              'Última compilación: $dateLabel\nTamaño: $sizeMb MB',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Cerrar'),
              ),
              ElevatedButton(
                onPressed: () async {
                  Navigator.of(dialogContext).pop();
                  await _updaterChannel.invokeMethod<void>(
                    'openUrl',
                    <String, dynamic>{'url': info.downloadUrl},
                  );
                },
                child: const Text('Descargar e instalar'),
              ),
            ],
          );
        },
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('No se pudo verificar actualización: $e'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final LocationTrackingService trackingService =
        context.watch<LocationTrackingService>();
    final SyncDispatcher syncDispatcher = context.watch<SyncDispatcher>();
    final Position? currentPosition = trackingService.currentPosition;
    final bool consentActive =
        trackingService.hasConsent || trackingService.isTracking;
    final bool isTourFinished = _tourStatus == 'finalizado';

    final LatLng? touristLatLng = !consentActive || isTourFinished
        ? null
        : (currentPosition != null
            ? LatLng(currentPosition.latitude, currentPosition.longitude)
            : _serverLocation);

    final DateTime? effectiveCapturedAt =
        trackingService.lastCapturedAt ?? _serverCapturedAt;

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
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'CuscoSafe · City Tour',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 16,
                color: Colors.white,
              ),
            ),
            Text(
              'EPG YUYARIY S.A.C. · $_selectedTouristName',
              style: const TextStyle(
                fontSize: 11,
                color: AppColors.primaryIncaGold,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.system_update_outlined, color: Colors.white),
            tooltip: 'Actualizar app',
            onPressed: _checkAppUpdate,
          ),
          IconButton(
            icon: const Icon(Icons.refresh, color: Colors.white),
            tooltip: 'Actualizar estado',
            onPressed: _loadTouristState,
          ),
          IconButton(
            icon: Icon(
              syncDispatcher.isOnline || _serverOnline
                  ? Icons.cloud_done_outlined
                  : Icons.cloud_off_outlined,
              color: syncDispatcher.isOnline || _serverOnline
                  ? Colors.white
                  : AppColors.statusWarning,
            ),
            tooltip: syncDispatcher.isOnline
                ? 'Conectado'
                : 'Modo Offline (Store & Forward)',
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              await syncDispatcher.syncPendingData();
              await _loadTouristState();
              if (!mounted) return;
              messenger.showSnackBar(
                SnackBar(
                  content: Text(
                    syncDispatcher.isOnline
                        ? 'En línea. Pendientes en SQLite: ${syncDispatcher.pendingLocationsCount}.'
                        : 'Sin señal de datos. ${syncDispatcher.pendingLocationsCount} puntos guardados en SQLite.',
                  ),
                ),
              );
            },
          ),
          if (widget.onOperatorLoginTap != null)
            IconButton(
              icon: const Icon(
                Icons.admin_panel_settings_outlined,
                color: Colors.white,
              ),
              tooltip: 'Operador',
              onPressed: widget.onOperatorLoginTap,
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 16),
        children: [
          OracleSyncBanner(
            isOnline: syncDispatcher.isOnline || _serverOnline,
            isSyncing: syncDispatcher.isSyncing,
            pendingCount: syncDispatcher.pendingLocationsCount,
            onSyncPressed: () async {
              await syncDispatcher.syncPendingData();
              await _loadTouristState();
            },
          ),
          const SizedBox(height: 10),
          _buildTouristSelectorCard(isTourFinished),
          const SizedBox(height: 10),
          _buildReservationCard(),
          const SizedBox(height: 10),
          _buildAnomalyBanner(trackingService.lastAnomaly),
          const SizedBox(height: 10),
          _buildConsentAndFreshnessCard(
            consentActive: consentActive,
            isTourFinished: isTourFinished,
            effectiveCapturedAt: effectiveCapturedAt,
            trackingService: trackingService,
            syncDispatcher: syncDispatcher,
          ),
          const SizedBox(height: 10),
          _buildQuickLocationMessageCard(
            isTourFinished: isTourFinished,
            touristLatLng: touristLatLng,
          ),
          const SizedBox(height: 10),
          _buildMapCard(touristLatLng),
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
                  'Asistencia y Emergencia SOS',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                SosOneTouchButton(
                  tourId: _selectedTourId,
                  userId: _selectedTouristId,
                  isOnline: syncDispatcher.isOnline || _serverOnline,
                  enabled: !isTourFinished,
                  statusOverride: _sosStatusOverride,
                  statusDetail: _sosDetail,
                  locationResolver: widget.sosLocationResolver,
                  persistAlert: widget.persistSosAlert,
                  onAlertTriggered: () async {
                    await syncDispatcher.syncPendingData();
                    await _loadTouristState();
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          _buildAlternativeContactsCard(touristLatLng),
        ],
      ),
    );
  }

  Widget _buildTouristSelectorCard(bool isTourFinished) {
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
                  value: _roster.any((t) => t.id == _selectedTouristId)
                      ? _selectedTouristId
                      : _roster.first.id,
                  isExpanded: true,
                  isDense: true,
                  decoration: InputDecoration(
                    labelText: 'Turista activo',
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
                  items: _roster
                      .map(
                        (t) => DropdownMenuItem<String>(
                          value: t.id,
                          child: Text(
                            '${t.id} · ${t.name} (${t.tourId})${t.isLead ? ' · Titular' : ''}',
                            style: const TextStyle(fontSize: 12),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: _onSelectTourist,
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
                    width: 1,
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
          const SizedBox(height: 4),
          Text(
            '$_tourName · Punto actual: $_currentPointName',
            style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _openRegistrationSheet,
              icon: const Icon(Icons.group_add),
              label: const Text('Registrar turista(s)'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReservationCard() {
    Widget row(String label, String? value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Text('$label: ${value == null || value.isEmpty ? '—' : value}',
              style: const TextStyle(fontSize: 12, color: AppColors.textPrimary)),
        );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.borderLight, width: 1),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Datos de la reserva del turista activo', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
        const SizedBox(height: 4),
        row('Reserva', _activeReservationId ?? 'Sin reserva'),
        row('Rol', _activeReservationId == null ? '—' : (_activeIsLead ? 'Titular' : 'Acompañante')),
        row('Pasaporte', _activePassport),
        row('Tipo de tour', _activeTourType),
        row('Horario', _activeSchedule),
        row('Turno', _activeShift == 'M' ? 'Mañana' : _activeShift == 'T' ? 'Tarde' : _activeShift),
        row('Hotel', _activeHotel),
        row('Punto de encuentro', _activeMeetingPoint),
      ]),
    );
  }

  Future<void> _openRegistrationSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _TouristRegistrationSheet(
        availableTours: _availableTours,
        initialTourId: _availableTours.any((tour) => tour['id']?.toString() == _selectedTourId)
            ? _selectedTourId
            : (_availableTours.isEmpty ? '' : _availableTours.first['id']?.toString() ?? ''),
        apiClient: _apiClient,
        onSaved: (Map<String, dynamic> response) async {
          final dynamic reservation = response['reservation'];
          final dynamic tourists = response['tourists'];
          final List<dynamic> created = tourists is List ? tourists : const <dynamic>[];
          if (created.isNotEmpty && created.first is Map) {
            final Map<String, dynamic> lead = Map<String, dynamic>.from(created.first as Map);
            final String id = lead['id']?.toString() ?? '';
            if (id.isNotEmpty) {
              setState(() {
                final int index = _roster.indexWhere((entry) => entry.id == id);
                final _TouristRosterOption option = _TouristRosterOption(
                  id: id,
                  name: lead['name']?.toString() ?? id,
                  tourId: lead['tourId']?.toString() ?? _selectedTourId,
                  isLead: true,
                );
                if (index < 0) { _roster.add(option); } else { _roster[index] = option; }
                _selectedTouristId = id;
                _selectedTourId = option.tourId;
                _selectedTouristName = option.name;
              });
            }
          }
          final String reservationId = reservation is Map
              ? (reservation['id']?.toString() ?? '—')
              : '—';
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text('Reserva $reservationId guardada con ${created.length} turista(s)'),
            ));
          }
          await _loadTouristState();
        },
      ),
    );
  }

  Widget _buildConsentAndFreshnessCard({
    required bool consentActive,
    required bool isTourFinished,
    required DateTime? effectiveCapturedAt,
    required LocationTrackingService trackingService,
    required SyncDispatcher syncDispatcher,
  }) {
    return Container(
      width: double.infinity,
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
              Icon(
                consentActive
                    ? Icons.verified_user_outlined
                    : Icons.privacy_tip_outlined,
                size: 16,
                color: consentActive
                    ? AppColors.statusSafe
                    : AppColors.corporateSlate,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  isTourFinished
                      ? 'Tour finalizado: ubicación detenida'
                      : (consentActive
                          ? 'Consentimiento informado activo durante el tour'
                          : 'Ubicación inactiva hasta consentimiento explícito'),
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  elevation: 0,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  minimumSize: const Size(0, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  backgroundColor: consentActive
                      ? AppColors.surfaceLight
                      : AppColors.corporateSlate,
                  foregroundColor:
                      consentActive ? AppColors.corporateSlate : Colors.white,
                  side: const BorderSide(
                    color: AppColors.corporateSlate,
                    width: 1,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                onPressed: isTourFinished
                    ? null
                    : () => _toggleConsent(trackingService, syncDispatcher),
                child: Text(
                  consentActive
                      ? 'Revocar'
                      : 'Autorizar ubicación durante el tour',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  elevation: 0,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  minimumSize: const Size(0, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  backgroundColor: AppColors.surfaceLight,
                  foregroundColor: AppColors.corporateSlate,
                  side: const BorderSide(
                    color: AppColors.borderLight,
                    width: 1,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                onPressed: (consentActive && !isTourFinished)
                    ? () => _captureManualPoint(trackingService, syncDispatcher)
                    : null,
                icon: const Icon(Icons.add_location_alt_outlined, size: 15),
                label: const Text(
                  'Capturar punto de prueba',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 10,
            runSpacing: 4,
            children: [
              _buildFreshnessChip(
                'Hora de captura: ${_formatTime(effectiveCapturedAt)}',
              ),
              _buildFreshnessChip(
                'Última sincronización: ${_formatTime(syncDispatcher.lastSyncTime ?? _serverReceivedAt)}',
              ),
              if (_serverAccuracy != null)
                _buildFreshnessChip('Precisión: ±$_serverAccuracy m'),
              _buildFreshnessChip(
                'Pendientes SQLite: ${syncDispatcher.pendingLocationsCount}',
              ),
              _buildFreshnessChip(
                syncDispatcher.isOnline || _serverOnline
                    ? 'Red: En línea'
                    : 'Red: Offline',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMapCard(LatLng? touristLatLng) {
    return SizedBox(
      height: 200,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.borderLight, width: 1),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(11),
          child: Stack(
            children: [
              FlutterMap(
                mapController: _mapController,
                options: MapOptions(
                  initialCenter: touristLatLng ?? TourCoordinates.plazaDeArmas,
                  initialZoom: 13.4,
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
                    markers: [
                      ...TourCoordinates.officialComplexes.map(
                        (complex) => _buildLandmarkMarker(
                          complex.coordinates,
                          complex.name,
                          Icons.location_on_outlined,
                        ),
                      ),
                      _buildLandmarkMarker(
                        TourCoordinates.plazaRegocijo,
                        TourCoordinates.plazaRegocijoLabel,
                        Icons.flag_outlined,
                        color: AppColors.primaryTerracotta,
                      ),
                      _buildLandmarkMarker(
                        TourCoordinates.yuyariyOffice,
                        'YUYARIY VR',
                        Icons.vrpano_outlined,
                        color: AppColors.primaryTerracotta,
                      ),
                      if (touristLatLng != null)
                        Marker(
                          point: touristLatLng,
                          width: 44,
                          height: 44,
                          child: Container(
                            decoration: BoxDecoration(
                              color: AppColors.statusSafe,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: AppColors.corporateSlate,
                                width: 2,
                              ),
                            ),
                            child: const Icon(
                              Icons.person_pin,
                              color: Colors.white,
                              size: 24,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
              if (touristLatLng == null)
                Positioned(
                  top: 8,
                  left: 8,
                  right: 8,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: AppColors.cardWhite,
                      borderRadius: BorderRadius.circular(8),
                      border:
                          Border.all(color: AppColors.borderLight, width: 1),
                    ),
                    child: const Text(
                      'Sin ubicación actual del turista (mapa centrado en Cusco como referencia)',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAlternativeContactsCard(LatLng? touristLatLng) {
    final String waCoords = touristLatLng != null
        ? 'https://maps.google.com/?q=${touristLatLng.latitude.toStringAsFixed(6)},${touristLatLng.longitude.toStringAsFixed(6)}'
        : 'Sin coordenada GPS actual';
    final String waUri =
        'https://api.whatsapp.com/send?text=${Uri.encodeComponent('Asistencia CuscoSafe ($_selectedTouristName): $waCoords')}';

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
            'Medios alternativos directos (si falla la red o respuesta)',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.bold,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  elevation: 0,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  minimumSize: const Size(0, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  side: const BorderSide(color: AppColors.corporateSlate),
                  foregroundColor: AppColors.corporateSlate,
                ),
                onPressed: () => _handleAlternativeContact(
                  'Llamar POLTUR',
                  'tel:+5184249654',
                ),
                icon: const Icon(Icons.local_police_outlined, size: 15),
                label: const Text(
                  'Llamar POLTUR',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                ),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  elevation: 0,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  minimumSize: const Size(0, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  side: const BorderSide(color: AppColors.sosEmergency),
                  foregroundColor: AppColors.sosEmergency,
                ),
                onPressed: () => _handleAlternativeContact(
                  'Llamar SAMU',
                  'tel:106',
                ),
                icon: const Icon(Icons.medical_services_outlined, size: 15),
                label: const Text(
                  'SAMU 106',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                ),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  elevation: 0,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  minimumSize: const Size(0, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  side: const BorderSide(color: AppColors.statusSafe),
                  foregroundColor: AppColors.statusSafe,
                ),
                onPressed: () => _handleAlternativeContact(
                  'WhatsApp',
                  waUri,
                ),
                icon: const Icon(Icons.chat_outlined, size: 15),
                label: const Text(
                  'WhatsApp',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  Future<void> _sendTouristLocationMessage(
    String message,
    LatLng? currentPos,
  ) async {
    final String cleanMsg = message.trim();
    if (cleanMsg.isEmpty || _sendingMessage) return;
    setState(() => _sendingMessage = true);
    try {
      final LatLng ref = currentPos ?? TourCoordinates.plazaRegocijo;
      await _apiClient.sendTouristMessage(
        touristId: _selectedTouristId,
        message: cleanMsg,
        lat: ref.latitude,
        lng: ref.longitude,
        accuracy: _serverAccuracy ?? 10,
        capturedAt: DateTime.now().toUtc().toIso8601String(),
      );
      if (!mounted) return;
      setState(() {
        _lastSentMessage = cleanMsg;
        _messageController.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Mensaje y ubicación enviados a la agencia/guía.'),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Sin conexión con Oracle. Usa SOS o llamada directa.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _sendingMessage = false);
    }
  }

  Widget _buildQuickLocationMessageCard({
    required bool isTourFinished,
    required LatLng? touristLatLng,
  }) {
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
            'Mensaje de ubicación para la agencia / guía',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.bold,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ActionChip(
                label: const Text(
                  'No me ubico / No sé dónde estoy',
                  style: TextStyle(fontSize: 11),
                ),
                onPressed: isTourFinished
                    ? null
                    : () => _messageController.text =
                        'No me ubico, no sé dónde estoy',
              ),
              ActionChip(
                label: const Text(
                  'En Plaza Regocijo (Recojo)',
                  style: TextStyle(fontSize: 11),
                ),
                onPressed: isTourFinished
                    ? null
                    : () => _messageController.text =
                        'Esperando recojo en Plaza Regocijo',
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _messageController,
                  enabled: !isTourFinished,
                  maxLength: 240,
                  decoration: InputDecoration(
                    counterText: '',
                    isDense: true,
                    hintText: 'Ej. No me ubico cerca de Plaza Regocijo',
                    hintStyle: const TextStyle(fontSize: 11.5),
                    filled: true,
                    fillColor: AppColors.surfaceLight,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(
                        color: AppColors.borderLight,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                onPressed: isTourFinished || _sendingMessage
                    ? null
                    : () => _sendTouristLocationMessage(
                          _messageController.text,
                          touristLatLng,
                        ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.corporateSlate,
                  foregroundColor: Colors.white,
                  elevation: 0,
                ),
                child: Text(_sendingMessage ? '...' : 'Enviar'),
              ),
            ],
          ),
          if (_lastSentMessage != null && _lastSentMessage!.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Último mensaje: "$_lastSentMessage"',
              style: const TextStyle(
                fontSize: 11,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFreshnessChip(String text) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 10.5,
        fontWeight: FontWeight.w500,
        color: AppColors.textSecondary,
      ),
    );
  }

  Widget _buildAnomalyBanner(AnomalyResult anomaly) {
    Color bannerColor;
    Color textColor;
    IconData bannerIcon;

    switch (anomaly.type) {
      case AnomalyType.outOfBounds:
        bannerColor = AppColors.sosEmergency;
        textColor = Colors.white;
        bannerIcon = Icons.warning_amber_rounded;
        break;
      case AnomalyType.prolongedStop:
        bannerColor = AppColors.statusWarning;
        textColor = AppColors.corporateSlate;
        bannerIcon = Icons.timer_outlined;
        break;
      case AnomalyType.none:
        bannerColor = AppColors.cardWhite;
        textColor = AppColors.textPrimary;
        bannerIcon = Icons.check_circle_outline;
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: bannerColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: anomaly.type == AnomalyType.none
              ? AppColors.borderLight
              : AppColors.corporateSlate,
          width: 1,
        ),
      ),
      child: Row(
        children: [
          Icon(
            bannerIcon,
            color: anomaly.type == AnomalyType.none
                ? AppColors.statusSafe
                : textColor,
            size: 18,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              anomaly.message,
              style: TextStyle(
                color: textColor,
                fontWeight: FontWeight.w600,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Marker _buildLandmarkMarker(
    LatLng pos,
    String label,
    IconData icon, {
    Color color = AppColors.corporateSlate,
  }) {
    return Marker(
      point: pos,
      width: 92,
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
}
