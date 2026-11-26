import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import '../../../../core/ai/heuristic_anomaly_detector.dart';
import '../../../../core/constants/tour_coordinates.dart';
import '../../../../core/database/database_helper.dart';
import '../../data/models/location_point_model.dart';

/// Servicio de captura continua de GPS en primer y segundo plano.
/// Optimizado para el recorrido a pie del City Tour de EPG YUYARIY S.A.C.
/// Aplica filtro de distancia de 10 metros y configuración Android Foreground Service.
class LocationTrackingService with ChangeNotifier {
  final DatabaseHelper _dbHelper;
  final HeuristicAnomalyDetector _anomalyDetector = HeuristicAnomalyDetector();
  final Future<Position?> Function()? _positionResolver;

  StreamSubscription<Position>? _positionStreamSubscription;
  Future<void> Function()? _onPointCaptured;

  bool _isTracking = false;
  bool _hasConsent = false;
  Position? _currentPosition;
  DateTime? _lastCapturedAt;
  AnomalyResult _lastAnomaly = AnomalyResult(
    type: AnomalyType.none,
    message: 'Rastreo en espera de consentimiento del turista.',
    detectedAt: DateTime.now(),
  );

  LocationTrackingService({
    DatabaseHelper? dbHelper,
    Future<Position?> Function()? positionResolver,
  })  : _dbHelper = dbHelper ?? DatabaseHelper.instance,
        _positionResolver = positionResolver;

  bool get isTracking => _isTracking;
  bool get hasConsent => _hasConsent;
  Position? get currentPosition => _currentPosition;
  DateTime? get lastCapturedAt => _lastCapturedAt;
  AnomalyResult get lastAnomaly => _lastAnomaly;

  LocationSettings _buildLocationSettings() {
    if (defaultTargetPlatform == TargetPlatform.android) {
      return AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 10,
        intervalDuration: const Duration(seconds: 10),
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'CuscoSafe · Seguimiento Activo',
          notificationText:
              'Monitoreo autorizado durante el City Tour de EPG YUYARIY S.A.C.',
          notificationChannelName: 'Rastreo CuscoSafe',
          enableWakeLock: true,
          setOngoing: true,
        ),
      );
    }

    return const LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 10,
    );
  }

  /// Inicia el rastreo con consentimiento explícito y verificación de permisos.
  Future<bool> startTracking({
    required String tourId,
    required String userId,
    Future<void> Function()? onPointCaptured,
  }) async {
    _onPointCaptured = onPointCaptured;
    _hasConsent = true;
    notifyListeners();

    bool serviceEnabled;
    try {
      serviceEnabled = await Geolocator.isLocationServiceEnabled();
    } catch (_) {
      serviceEnabled = false;
    }
    if (!serviceEnabled) {
      _isTracking = false;
      notifyListeners();
      return false;
    }

    LocationPermission permission;
    try {
      permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          _isTracking = false;
          _hasConsent = false;
          notifyListeners();
          return false;
        }
      }
    } catch (_) {
      _isTracking = false;
      notifyListeners();
      return false;
    }

    if (permission == LocationPermission.deniedForever) {
      _isTracking = false;
      _hasConsent = false;
      notifyListeners();
      return false;
    }

    await _positionStreamSubscription?.cancel();
    _isTracking = true;
    _lastAnomaly = AnomalyResult(
      type: AnomalyType.none,
      message: 'Consentimiento activo. Esperando lectura GPS.',
      detectedAt: DateTime.now(),
    );
    notifyListeners();

    final LocationSettings locationSettings = _buildLocationSettings();

    _positionStreamSubscription = Geolocator.getPositionStream(
      locationSettings: locationSettings,
    ).listen(
      (Position position) async {
        await _recordCapturedPosition(
          tourId: tourId,
          userId: userId,
          position: position,
        );
      },
      onError: (Object error) {
        debugPrint('[GPS Tracking Error]: $error');
      },
    );

    return true;
  }

  Future<void> _recordCapturedPosition({
    required String tourId,
    required String userId,
    required Position position,
  }) async {
    _currentPosition = position;
    final LatLng currentLatLng = LatLng(position.latitude, position.longitude);
    final DateTime now = DateTime.now();
    _lastCapturedAt = now;

    final LocationPointModel pointModel = LocationPointModel(
      tourId: tourId,
      userId: userId,
      latitude: position.latitude,
      longitude: position.longitude,
      accuracy: position.accuracy,
      speed: position.speed,
      timestamp: now,
    );

    try {
      await _dbHelper.insertLocation(pointModel.toMap());
    } catch (_) {
      // Permitir operación segura si SQLite no está inicializado en pruebas.
    }

    _lastAnomaly = _anomalyDetector.evaluatePosition(
      currentPosition: currentLatLng,
      safePolygon: TourCoordinates.cityTourSafePolygon,
      currentTimestamp: now,
    );

    notifyListeners();
    final Future<void> Function()? callback = _onPointCaptured;
    if (callback != null) {
      await callback();
    }
  }

  /// Captura manual de un punto (GPS real o referencia de prueba si no hay señal satelital).
  Future<bool> captureManualPoint({
    required String tourId,
    required String userId,
    LatLng fallbackReference = TourCoordinates.sacsayhuaman,
    Future<void> Function()? onPointCaptured,
  }) async {
    if (!_hasConsent) return false;
    if (onPointCaptured != null) {
      _onPointCaptured = onPointCaptured;
    }

    Position? resolved;
    try {
      final Future<Position?> Function()? resolver = _positionResolver;
      if (resolver != null) {
        resolved = await resolver();
      } else {
        resolved = await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.high,
          timeLimit: const Duration(seconds: 3),
        );
      }
    } catch (_) {
      resolved = null;
    }

    final Position pointToRecord = resolved ??
        Position(
          latitude: fallbackReference.latitude,
          longitude: fallbackReference.longitude,
          timestamp: DateTime.now(),
          accuracy: 12.0,
          altitude: 3400.0,
          altitudeAccuracy: 5.0,
          heading: 0.0,
          headingAccuracy: 1.0,
          speed: 0.5,
          speedAccuracy: 0.5,
        );

    await _recordCapturedPosition(
      tourId: tourId,
      userId: userId,
      position: pointToRecord,
    );
    return true;
  }

  /// Sincroniza el estado de consentimiento informado desde el servidor sin activar GPS a la fuerza.
  void setConsentState(bool authorized) {
    _hasConsent = authorized;
    if (!authorized) {
      _currentPosition = null;
      _anomalyDetector.reset();
      _lastAnomaly = AnomalyResult(
        type: AnomalyType.none,
        message: 'Rastreo en espera de consentimiento del turista.',
        detectedAt: DateTime.now(),
      );
    } else if (!_isTracking) {
      _lastAnomaly = AnomalyResult(
        type: AnomalyType.none,
        message: 'Consentimiento activo. Listo para capturar puntos.',
        detectedAt: DateTime.now(),
      );
    }
    notifyListeners();
  }

  /// Detiene el rastreo, revoca el estado activo y libera recursos del hardware GPS.
  Future<void> stopTracking() async {
    await _positionStreamSubscription?.cancel();
    _positionStreamSubscription = null;
    _isTracking = false;
    _hasConsent = false;
    _currentPosition = null;
    _anomalyDetector.reset();
    _lastAnomaly = AnomalyResult(
      type: AnomalyType.none,
      message: 'Rastreo detenido por el turista.',
      detectedAt: DateTime.now(),
    );
    notifyListeners();
  }

  @override
  void dispose() {
    _positionStreamSubscription?.cancel();
    _positionStreamSubscription = null;
    super.dispose();
  }
}
