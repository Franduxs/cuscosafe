import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import '../../../../core/database/database_helper.dart';
import '../../../../core/network/cuscosafe_api_client.dart';
import '../../../emergency/data/models/sos_alert_model.dart';
import '../models/location_point_model.dart';

/// Despachador Store & Forward para sincronizar datos locales (SQLite) con la API REST de CuscoSafe.
/// Se activa automáticamente al recuperar conectividad tras cruzar cañones urbanos en Cusco.
class SyncDispatcher with ChangeNotifier {
  final DatabaseHelper _dbHelper;
  final CuscosafeApiClient _apiClient;
  final Connectivity _connectivity = Connectivity();
  final bool _enableConnectivityListener;

  StreamSubscription<dynamic>? _connectivitySubscription;

  bool _isOnline;
  bool _isSyncing = false;
  bool _initialized = false;
  int _pendingLocationsCount = 0;
  DateTime? _lastSyncTime;
  String? _lastSyncError;

  SyncDispatcher({
    CuscosafeApiClient? apiClient,
    DatabaseHelper? dbHelper,
    bool enableConnectivityListener = true,
    bool initialOnline = false,
  })  : _apiClient = apiClient ?? CuscosafeApiClient(),
        _dbHelper = dbHelper ?? DatabaseHelper.instance,
        _enableConnectivityListener = enableConnectivityListener,
        _isOnline = initialOnline;

  CuscosafeApiClient get apiClient => _apiClient;
  bool get isOnline => _isOnline;
  bool get isSyncing => _isSyncing;
  int get pendingLocationsCount => _pendingLocationsCount;
  DateTime? get lastSyncTime => _lastSyncTime;
  String? get lastSyncError => _lastSyncError;

  void initialize() {
    if (_initialized) return;
    _initialized = true;

    if (_enableConnectivityListener) {
      _checkInitialConnectivity();
      try {
        _connectivitySubscription =
            _connectivity.onConnectivityChanged.listen((dynamic event) {
          final bool hasNet = _parseConnectivityResult(event);
          _isOnline = hasNet;
          notifyListeners();

          if (_isOnline) {
            syncPendingData();
          }
        });
      } catch (_) {
        // Ignorar si el canal de conectividad no está registrado en entorno de pruebas.
      }
    }

    refreshPendingCount();
  }

  bool _parseConnectivityResult(dynamic event) {
    if (event is List) {
      return event.any((dynamic r) => r != ConnectivityResult.none);
    }
    if (event is ConnectivityResult) {
      return event != ConnectivityResult.none;
    }
    return false;
  }

  Future<void> _checkInitialConnectivity() async {
    try {
      final dynamic results = await _connectivity.checkConnectivity();
      _isOnline = _parseConnectivityResult(results);
      notifyListeners();

      if (_isOnline) {
        await syncPendingData();
      }
    } catch (_) {
      _isOnline = false;
    }
  }

  /// Actualiza el contador visible de puntos GPS pendientes en SQLite.
  Future<void> refreshPendingCount() async {
    try {
      _pendingLocationsCount = await _dbHelper.getUnsyncedLocationsCount();
      notifyListeners();
    } catch (_) {
      // Sin base SQLite disponible en pruebas de widget.
    }
  }

  /// Permite actualizar el estado de red manualmente (útil en pruebas o verificación tras llamadas REST).
  void setOnlineStatus(bool online) {
    if (_isOnline == online) return;
    _isOnline = online;
    notifyListeners();
  }

  /// Ejecuta la sincronización por lotes hacia la API REST de CuscoSafe.
  Future<void> syncPendingData() async {
    if (_isSyncing || !_isOnline) return;

    _isSyncing = true;
    _lastSyncError = null;
    notifyListeners();

    try {
      // 1. PRIORIDAD MÁXIMA: Sincronizar Alertas SOS pendientes
      final List<Map<String, dynamic>> unsyncedSos =
          await _dbHelper.getUnsyncedSosEvents();
      for (final item in unsyncedSos) {
        final SosAlertModel sosModel = SosAlertModel.fromMap(item);
        try {
          final Map<String, dynamic> response =
              await _apiClient.sendSos(sosModel.toApiPayload());
          final dynamic alertRaw = response['alert'];
          final Map<String, dynamic>? alertMap = alertRaw is Map
              ? Map<String, dynamic>.from(alertRaw)
              : null;
          final String? remoteId = alertMap?['id']?.toString();
          final String? remoteStatus = alertMap?['status']?.toString();
          final String localStatus =
              remoteStatus == 'atendida' ? 'RESOLVED' : 'SENT';

          if (sosModel.id != null) {
            await _dbHelper.markSosEventAsSynced(
              sosModel.id!,
              remoteId: remoteId,
              status: localStatus,
            );
          }
          _lastSyncTime = DateTime.now();
        } on CuscosafeApiException catch (e) {
          _lastSyncError = e.message;
          debugPrint('[Store & Forward SOS API Error]: ${e.message}');
        } catch (e) {
          _lastSyncError = e.toString();
          debugPrint('[Store & Forward SOS Network Error]: $e');
        }
      }

      // 2. Sincronizar Historial de Coordenadas GPS agrupado por turista
      final List<Map<String, dynamic>> unsyncedPoints =
          await _dbHelper.getUnsyncedLocations(limit: 50);
      if (unsyncedPoints.isNotEmpty) {
        final Map<String, List<LocationPointModel>> grouped =
            <String, List<LocationPointModel>>{};
        for (final raw in unsyncedPoints) {
          final LocationPointModel point = LocationPointModel.fromMap(raw);
          grouped.putIfAbsent(point.userId, () => <LocationPointModel>[]).add(point);
        }

        for (final entry in grouped.entries) {
          try {
            await _apiClient.sendLocations(
              touristId: entry.key,
              points: entry.value.map((p) => p.toApiPoint()).toList(),
            );
            final List<int> syncedIds = entry.value
                .where((p) => p.id != null)
                .map((p) => p.id!)
                .toList();
            await _dbHelper.markLocationsAsSynced(syncedIds);
            _lastSyncTime = DateTime.now();
          } on CuscosafeApiException catch (e) {
            _lastSyncError = e.message;
            debugPrint('[Store & Forward Location API Error]: ${e.message}');
          } catch (e) {
            _lastSyncError = e.toString();
            debugPrint('[Store & Forward Location Network Error]: $e');
          }
        }
      }
    } catch (e) {
      _lastSyncError = e.toString();
      debugPrint('[Store & Forward Sync Error]: $e');
    } finally {
      _isSyncing = false;
      await refreshPendingCount();
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _connectivitySubscription?.cancel();
    super.dispose();
  }
}
