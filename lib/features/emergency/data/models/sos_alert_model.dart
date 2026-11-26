import '../../domain/entities/sos_alert.dart';

class SosAlertModel extends SosAlert {
  const SosAlertModel({
    super.id,
    required super.tourId,
    required super.userId,
    required super.latitude,
    required super.longitude,
    required super.batteryLevel,
    required super.timestamp,
    super.status = 'PENDING',
    super.isSynced = false,
    super.remoteId,
    super.attendedBy,
    super.attendedAt,
    super.wasOfflineCaptured = false,
  });

  factory SosAlertModel.fromMap(Map<String, dynamic> map) {
    return SosAlertModel(
      id: map['id'] as int?,
      tourId: map['tour_id'] as String,
      userId: map['user_id'] as String,
      latitude: (map['latitude'] as num).toDouble(),
      longitude: (map['longitude'] as num).toDouble(),
      batteryLevel: map['battery_level'] as int? ?? 100,
      timestamp: DateTime.fromMillisecondsSinceEpoch(map['timestamp'] as int),
      status: map['status'] as String? ?? 'PENDING',
      isSynced: (map['is_synced'] as int? ?? 0) == 1,
      remoteId: map['remote_id'] as String?,
      attendedBy: map['attended_by'] as String?,
      attendedAt: map['attended_at'] != null
          ? DateTime.fromMillisecondsSinceEpoch(map['attended_at'] as int)
          : null,
      wasOfflineCaptured: (map['was_offline_captured'] as int? ?? 0) == 1,
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      if (id != null) 'id': id,
      'tour_id': tourId,
      'user_id': userId,
      'latitude': latitude,
      'longitude': longitude,
      'battery_level': batteryLevel,
      'timestamp': timestamp.millisecondsSinceEpoch,
      'status': status,
      'is_synced': isSynced ? 1 : 0,
      if (remoteId != null) 'remote_id': remoteId,
      if (attendedBy != null) 'attended_by': attendedBy,
      if (attendedAt != null) 'attended_at': attendedAt!.millisecondsSinceEpoch,
      'was_offline_captured': wasOfflineCaptured ? 1 : 0,
    };
  }

  /// Payload compatible con POST /api/sos del servidor REST de CuscoSafe.
  Map<String, dynamic> toApiPayload() {
    final bool hasValidCoords = latitude != 0.0 || longitude != 0.0;
    return <String, dynamic>{
      'touristId': userId,
      'tourId': tourId,
      if (hasValidCoords) 'lat': latitude,
      if (hasValidCoords) 'lng': longitude,
      'capturedAt': timestamp.toUtc().toIso8601String(),
      'offlineCaptured': wasOfflineCaptured,
      'message': 'Solicitud de asistencia SOS desde CuscoSafe',
    };
  }
}
