import 'package:latlong2/latlong.dart';
import '../../../../core/constants/tour_coordinates.dart';
import '../../../../core/network/cuscosafe_api_client.dart';
import '../../domain/entities/tourist_live_status.dart';

class TourSummaryOption {
  final String id;
  final String name;
  final String tourName;
  final String groupLabel;
  final String status;

  const TourSummaryOption({
    required this.id,
    required this.name,
    required this.tourName,
    required this.groupLabel,
    required this.status,
  });

  factory TourSummaryOption.fromJson(Map<String, dynamic> json) {
    return TourSummaryOption(
      id: json['id']?.toString() ?? 'grupo-a',
      name: json['name']?.toString() ?? 'City Tour VR',
      tourName: json['tourName']?.toString() ?? 'City Tour VR',
      groupLabel: json['groupLabel']?.toString() ?? 'Grupo A',
      status: json['status']?.toString() ?? 'activo',
    );
  }
}

class RemoteSosAlert {
  final String id;
  final String tourId;
  final String touristId;
  final String touristName;
  final String status; // 'enviada_recibida', 'atendida'
  final String message;
  final double? lat;
  final double? lng;
  final int? accuracy;
  final DateTime capturedAt;
  final DateTime receivedAt;
  final bool wasOfflineCaptured;
  final DateTime? attendedAt;
  final String? attendedBy;

  const RemoteSosAlert({
    required this.id,
    required this.tourId,
    required this.touristId,
    required this.touristName,
    required this.status,
    required this.message,
    this.lat,
    this.lng,
    this.accuracy,
    required this.capturedAt,
    required this.receivedAt,
    this.wasOfflineCaptured = false,
    this.attendedAt,
    this.attendedBy,
  });

  bool get isAttended => status == 'atendida';

  factory RemoteSosAlert.fromJson(Map<String, dynamic> json) {
    return RemoteSosAlert(
      id: json['id']?.toString() ?? 'SOS',
      tourId: json['tourId']?.toString() ?? 'grupo-a',
      touristId: json['touristId']?.toString() ?? '',
      touristName: json['touristName']?.toString() ?? 'Turista',
      status: json['status']?.toString() ?? 'enviada_recibida',
      message: json['message']?.toString() ?? 'Solicitud de asistencia SOS',
      lat: (json['lat'] as num?)?.toDouble(),
      lng: (json['lng'] as num?)?.toDouble(),
      accuracy: (json['accuracy'] as num?)?.round(),
      capturedAt: DateTime.tryParse(json['capturedAt']?.toString() ?? '') ??
          DateTime.now(),
      receivedAt: DateTime.tryParse(json['receivedAt']?.toString() ?? '') ??
          DateTime.now(),
      wasOfflineCaptured: json['wasOfflineCaptured'] == true,
      attendedAt: json['attendedAt'] != null
          ? DateTime.tryParse(json['attendedAt'].toString())
          : null,
      attendedBy: json['attendedBy']?.toString(),
    );
  }
}

class RemoteTouristMessage {
  final String id, tourId, touristId, touristName, message, status;
  final DateTime createdAt;
  final DateTime? receivedAt, attendedAt;
  final String? attendedBy;
  final double? lat, lng;
  final int? accuracy;
  final bool wasOfflineCaptured;

  const RemoteTouristMessage({required this.id, required this.tourId, required this.touristId, required this.touristName, required this.message, required this.status, required this.createdAt, this.receivedAt, this.attendedAt, this.attendedBy, this.lat, this.lng, this.accuracy, this.wasOfflineCaptured = false});
  bool get isAttended => status == 'atendida';
  bool get hasCoordinates => lat != null && lng != null;

  factory RemoteTouristMessage.fromJson(Map<String, dynamic> json) => RemoteTouristMessage(
    id: json['id']?.toString() ?? 'MSG', tourId: json['tourId']?.toString() ?? '',
    touristId: json['touristId']?.toString() ?? '', touristName: json['touristName']?.toString() ?? 'Turista',
    message: json['message']?.toString() ?? '', status: json['status']?.toString() ?? 'pendiente',
    createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? '') ?? DateTime.now(),
    receivedAt: DateTime.tryParse(json['receivedAt']?.toString() ?? ''), attendedAt: DateTime.tryParse(json['attendedAt']?.toString() ?? ''),
    attendedBy: json['attendedBy']?.toString(), lat: (json['lat'] as num?)?.toDouble(), lng: (json['lng'] as num?)?.toDouble(),
    accuracy: (json['accuracy'] as num?)?.round(), wasOfflineCaptured: json['wasOfflineCaptured'] == true,
  );
}

class IncidentStepRecord {
  final String step;
  final String label;
  final DateTime at;
  final String note;

  const IncidentStepRecord({
    required this.step,
    required this.label,
    required this.at,
    this.note = '',
  });

  factory IncidentStepRecord.fromJson(Map<String, dynamic> json) {
    return IncidentStepRecord(
      step: json['step']?.toString() ?? '',
      label: json['label']?.toString() ?? '',
      at: DateTime.tryParse(json['at']?.toString() ?? '') ?? DateTime.now(),
      note: json['note']?.toString() ?? '',
    );
  }
}

class SeparationIncident {
  final String id;
  final String tourId;
  final String touristId;
  final String touristName;
  final String status; // 'abierta', 'escalada_reservas', 'reincorporado'
  final String currentStep;
  final bool guideWithGroup;
  final String notes;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? reincorporatedAt;
  final List<IncidentStepRecord> steps;

  const SeparationIncident({
    required this.id,
    required this.tourId,
    required this.touristId,
    required this.touristName,
    required this.status,
    required this.currentStep,
    this.guideWithGroup = true,
    this.notes = '',
    required this.createdAt,
    required this.updatedAt,
    this.reincorporatedAt,
    this.steps = const <IncidentStepRecord>[],
  });

  bool get isClosed => status == 'reincorporado';

  factory SeparationIncident.fromJson(Map<String, dynamic> json) {
    final List<dynamic> rawSteps =
        json['steps'] is List ? json['steps'] as List<dynamic> : const [];
    return SeparationIncident(
      id: json['id']?.toString() ?? 'INC',
      tourId: json['tourId']?.toString() ?? 'grupo-a',
      touristId: json['touristId']?.toString() ?? '',
      touristName: json['touristName']?.toString() ?? 'Turista',
      status: json['status']?.toString() ?? 'abierta',
      currentStep: json['currentStep']?.toString() ?? 'detectada',
      guideWithGroup: json['guideWithGroup'] != false,
      notes: json['notes']?.toString() ?? '',
      createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? '') ??
          DateTime.now(),
      updatedAt: DateTime.tryParse(json['updatedAt']?.toString() ?? '') ??
          DateTime.now(),
      reincorporatedAt: json['reincorporatedAt'] != null
          ? DateTime.tryParse(json['reincorporatedAt'].toString())
          : null,
      steps: rawSteps
          .whereType<Map>()
          .map((s) => IncidentStepRecord.fromJson(Map<String, dynamic>.from(s)))
          .toList(),
    );
  }
}

class TechnicianRemoteState {
  final String tourId;
  final String tourName;
  final String groupLabel;
  final String technicianName;
  final String guideName;
  final String tourStatus;
  final String currentPointName;
  final List<TourSummaryOption> availableTours;
  final List<TouristLiveStatus> tourists;
  final List<RemoteSosAlert> sosAlerts;
  final List<RemoteTouristMessage> messages;
  final List<SeparationIncident> incidents;

  const TechnicianRemoteState({
    required this.tourId,
    required this.tourName,
    required this.groupLabel,
    required this.technicianName,
    required this.guideName,
    required this.tourStatus,
    required this.currentPointName,
    required this.availableTours,
    required this.tourists,
    required this.sosAlerts,
    this.messages = const <RemoteTouristMessage>[],
    required this.incidents,
  });

  bool get isTourFinished => tourStatus == 'finalizado';

  factory TechnicianRemoteState.fromJson(Map<String, dynamic> json) {
    final Map<String, dynamic> tour = json['tour'] is Map
        ? Map<String, dynamic>.from(json['tour'] as Map)
        : <String, dynamic>{};
    final List<dynamic> rawTours = json['availableTours'] is List
        ? json['availableTours'] as List<dynamic>
        : const [];
    final List<dynamic> rawTourists =
        json['tourists'] is List ? json['tourists'] as List<dynamic> : const [];
    final List<dynamic> rawSos = json['sosAlerts'] is List
        ? json['sosAlerts'] as List<dynamic>
        : const [];
    final List<dynamic> rawIncidents = json['incidents'] is List
        ? json['incidents'] as List<dynamic>
        : const [];
    final List<dynamic> rawMessages = json['messages'] is List
        ? json['messages'] as List<dynamic>
        : const [];

    final String tourStatus = tour['status']?.toString() ?? 'activo';
    final bool isFinished = tourStatus == 'finalizado';

    final List<RemoteSosAlert> sosAlerts = rawSos
        .whereType<Map>()
        .map((a) => RemoteSosAlert.fromJson(Map<String, dynamic>.from(a)))
        .toList();

    final Set<String> activeSosTouristIds = sosAlerts
        .where((a) => !a.isAttended)
        .map((a) => a.touristId)
        .toSet();

    final List<TouristLiveStatus> tourists = rawTourists
        .whereType<Map>()
        .map((raw) {
          final Map<String, dynamic> t = Map<String, dynamic>.from(raw);
          final String id = t['id']?.toString() ?? 'T';
          final String name = t['name']?.toString() ?? 'Turista $id';
          final bool consent = t['consentAuthorized'] == true;
          final String? restrictedReason =
              t['locationRestrictedReason']?.toString();
          final Map<String, dynamic>? loc = t['lastLocation'] is Map
              ? Map<String, dynamic>.from(t['lastLocation'] as Map)
              : null;

          final bool hasLoc =
              !isFinished && consent && loc != null && loc['lat'] != null && loc['lng'] != null;
          final double lat =
              hasLoc ? (loc['lat'] as num).toDouble() : TourCoordinates.plazaDeArmas.latitude;
          final double lng =
              hasLoc ? (loc['lng'] as num).toDouble() : TourCoordinates.plazaDeArmas.longitude;
          final DateTime capturedAt = hasLoc
              ? (DateTime.tryParse(loc['capturedAt']?.toString() ?? '') ?? DateTime.now())
              : DateTime.now();
          final DateTime? receivedAt = hasLoc && loc['receivedAt'] != null
              ? DateTime.tryParse(loc['receivedAt'].toString())
              : null;
          final int? accuracy =
              hasLoc ? (loc['accuracy'] as num?)?.round() : null;
          final bool isStale = hasLoc &&
              (loc['isStale'] == true ||
                  DateTime.now().difference(capturedAt) > const Duration(minutes: 2));

          TouristSafetyState safetyState = TouristSafetyState.safe;
          String statusMsg = 'En ruta nominal';

          if (activeSosTouristIds.contains(id)) {
            safetyState = TouristSafetyState.sosAlert;
            statusMsg = 'Alerta SOS activa';
          } else if (isFinished || restrictedReason == 'tour_finalizado') {
            statusMsg = 'Tour finalizado · Coordenadas cerradas';
          } else if (!consent || restrictedReason == 'sin_consentimiento') {
            statusMsg = 'Sin autorización de ubicación';
          } else if (!hasLoc) {
            statusMsg = 'Autorizado · Sin punto recibido';
          } else if (isStale) {
            safetyState = TouristSafetyState.warning;
            statusMsg = 'Referencia antigua (> 2 min)';
          }

          return TouristLiveStatus(
            userId: id,
            name: name,
            position: LatLng(lat, lng),
            batteryLevel: 85,
            lastSeen: capturedAt,
            receivedAt: receivedAt,
            accuracyMeters: accuracy,
            consentAuthorized: consent,
            hasLocation: hasLoc,
            locationRestrictedReason: restrictedReason,
            state: safetyState,
            statusMessage: statusMsg,
          );
        })
        .toList();

    return TechnicianRemoteState(
      tourId: tour['id']?.toString() ?? 'grupo-a',
      tourName: tour['tourName']?.toString() ?? tour['name']?.toString() ?? 'City Tour VR',
      groupLabel: tour['groupLabel']?.toString() ?? 'Grupo A',
      technicianName: tour['technicianName']?.toString() ?? 'T\u00e9cnico',
      guideName: tour['guideName']?.toString() ?? 'Guía',
      tourStatus: tourStatus,
      currentPointName: tour['currentPointName']?.toString() ?? 'Sin registrar',
      availableTours: rawTours
          .whereType<Map>()
          .map((t) => TourSummaryOption.fromJson(Map<String, dynamic>.from(t)))
          .toList(),
      tourists: tourists,
      sosAlerts: sosAlerts,
      messages: rawMessages.whereType<Map>().map((m) => RemoteTouristMessage.fromJson(Map<String, dynamic>.from(m))).toList(),
      incidents: rawIncidents
          .whereType<Map>()
          .map((i) => SeparationIncident.fromJson(Map<String, dynamic>.from(i)))
          .toList(),
    );
  }
}

/// Fuente de datos remota REST para el panel del personal técnico de EPG YUYARIY S.A.C.
class OperatorRemoteDatasource {
  final CuscosafeApiClient _apiClient;

  OperatorRemoteDatasource({CuscosafeApiClient? apiClient})
      : _apiClient = apiClient ?? CuscosafeApiClient();

  Future<TechnicianRemoteState> fetchTechnicianState(String tourId) async {
    final Map<String, dynamic> response = await _apiClient.fetchState(
      role: 'technician',
      tourId: tourId,
    );
    return TechnicianRemoteState.fromJson(response);
  }

  Future<void> attendSosAlert(
    String sosId, {
    String technicianName = 'T\u00e9cnico',
    String? operatorName,
  }) async {
    await _apiClient.attendSos(sosId, technicianName: technicianName, operatorName: operatorName);
  }

  Future<void> attendTouristMessage(String messageId, {String technicianName = 'T\u00e9cnico'}) async {
    await _apiClient.attendTouristMessage(messageId, operatorName: technicianName);
  }

  Future<SeparationIncident> createIncident({
    required String tourId,
    required String touristId,
    required String note,
  }) async {
    final Map<String, dynamic> response = await _apiClient.createIncident(
      tourId: tourId,
      touristId: touristId,
      note: note,
    );
    final Map<String, dynamic> incidentMap = response['incident'] is Map
        ? Map<String, dynamic>.from(response['incident'] as Map)
        : <String, dynamic>{};
    return SeparationIncident.fromJson(incidentMap);
  }

  Future<SeparationIncident> advanceIncidentStep(
    String incId,
    String step, {
    String note = '',
  }) async {
    final Map<String, dynamic> response = await _apiClient.advanceIncidentStep(
      incId,
      step,
      note: note,
    );
    final Map<String, dynamic> incidentMap = response['incident'] is Map
        ? Map<String, dynamic>.from(response['incident'] as Map)
        : <String, dynamic>{};
    return SeparationIncident.fromJson(incidentMap);
  }
}
