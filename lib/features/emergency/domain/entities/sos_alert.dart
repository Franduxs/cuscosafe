class SosAlert {
  final int? id;
  final String tourId;
  final String userId;
  final double latitude;
  final double longitude;
  final int batteryLevel;
  final DateTime timestamp;
  final String status; // 'PENDING', 'SENT', 'RESOLVED'
  final bool isSynced;
  final String? remoteId;
  final String? attendedBy;
  final DateTime? attendedAt;
  final bool wasOfflineCaptured;

  const SosAlert({
    this.id,
    required this.tourId,
    required this.userId,
    required this.latitude,
    required this.longitude,
    required this.batteryLevel,
    required this.timestamp,
    this.status = 'PENDING',
    this.isSynced = false,
    this.remoteId,
    this.attendedBy,
    this.attendedAt,
    this.wasOfflineCaptured = false,
  });
}
