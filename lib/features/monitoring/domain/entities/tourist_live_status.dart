import 'package:latlong2/latlong.dart';

enum TouristSafetyState {
  safe,
  warning, // Detenido > 10 min o dato antiguo (> 2 min)
  sosAlert, // Botón de pánico accionado
}

class TouristLiveStatus {
  final String userId;
  final String name;
  final LatLng position;
  final int batteryLevel;
  final DateTime lastSeen;
  final DateTime? receivedAt;
  final int? accuracyMeters;
  final bool consentAuthorized;
  final bool hasLocation;
  final String? locationRestrictedReason;
  final TouristSafetyState state;
  final String statusMessage;

  const TouristLiveStatus({
    required this.userId,
    required this.name,
    required this.position,
    required this.batteryLevel,
    required this.lastSeen,
    this.receivedAt,
    this.accuracyMeters,
    this.consentAuthorized = true,
    this.hasLocation = true,
    this.locationRestrictedReason,
    required this.state,
    required this.statusMessage,
  });
}
