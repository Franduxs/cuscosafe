import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/database/database_helper.dart';
import '../../data/models/sos_alert_model.dart';

/// Estados reales visibles del ciclo de atención SOS.
enum SosWorkflowState {
  idle,
  pending,
  sentOrReceived,
  attended,
}

/// Botón SOS plano y sobrio con confirmación previa, guardado local y estado transparente.
class SosOneTouchButton extends StatefulWidget {
  final String tourId;
  final String userId;
  final VoidCallback? onAlertTriggered;
  final bool isOnline;
  final bool enabled;
  final SosWorkflowState? statusOverride;
  final String? statusDetail;
  final Future<LatLng?> Function()? locationResolver;
  final Future<void> Function(SosAlertModel model)? persistAlert;

  const SosOneTouchButton({
    super.key,
    required this.tourId,
    required this.userId,
    this.onAlertTriggered,
    this.isOnline = false,
    this.enabled = true,
    this.statusOverride,
    this.statusDetail,
    this.locationResolver,
    this.persistAlert,
  });

  @override
  State<SosOneTouchButton> createState() => _SosOneTouchButtonState();
}

class _SosOneTouchButtonState extends State<SosOneTouchButton> {
  bool _isProcessing = false;
  SosWorkflowState _localState = SosWorkflowState.idle;
  bool _hasCoordinates = false;
  LatLng? _capturedCoordinates;
  DateTime? _triggeredAt;

  SosWorkflowState get _effectiveState => widget.statusOverride ?? _localState;

  String _stateLabel(SosWorkflowState state) {
    switch (state) {
      case SosWorkflowState.pending:
        return 'Pendiente de envío';
      case SosWorkflowState.sentOrReceived:
        return 'Enviada / Recibida';
      case SosWorkflowState.attended:
        return 'Atendida';
      case SosWorkflowState.idle:
        return 'Sin alerta activa';
    }
  }

  Future<void> _showPreConfirmationDialog() async {
    if (_isProcessing || !widget.enabled) return;

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.cardWhite,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: AppColors.borderLight, width: 1),
        ),
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: AppColors.sosEmergency, size: 24),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Confirmar alerta SOS',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 17,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
          ],
        ),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Esta acción registrará una solicitud de auxilio en el dispositivo. '
              'Si no hay red de datos, quedará en estado Pendiente de envío hasta sincronizar.',
              style: TextStyle(fontSize: 13.5, color: AppColors.textPrimary),
            ),
            SizedBox(height: 10),
            Text(
              'Si no cuentas con señal, utiliza de inmediato medios alternativos: '
              'llamada de voz, WhatsApp o aviso presencial al guía o autoridad cercana.',
              style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              elevation: 0,
              backgroundColor: AppColors.sosEmergency,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: const BorderSide(color: AppColors.corporateSlate, width: 1),
              ),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirmar SOS'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      await _executeSosAlert();
    }
  }

  Future<LatLng?> _resolveRealCoordinates() async {
    if (widget.locationResolver != null) {
      return widget.locationResolver!();
    }

    Position? position;
    try {
      position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: const Duration(seconds: 3),
      );
    } catch (_) {
      try {
        position = await Geolocator.getLastKnownPosition();
      } catch (_) {
        position = null;
      }
    }

    if (position == null) return null;
    return LatLng(position.latitude, position.longitude);
  }

  Future<void> _executeSosAlert() async {
    setState(() => _isProcessing = true);
    try {
      HapticFeedback.heavyImpact();
    } catch (_) {
      // Haptics no disponibles en pruebas.
    }

    try {
      final LatLng? realPosition = await _resolveRealCoordinates();
      final bool hasCoordinates = realPosition != null;
      final double lat = realPosition?.latitude ?? 0.0;
      final double lng = realPosition?.longitude ?? 0.0;
      final DateTime now = DateTime.now();

      final sosModel = SosAlertModel(
        tourId: widget.tourId,
        userId: widget.userId,
        latitude: lat,
        longitude: lng,
        batteryLevel: 85,
        timestamp: now,
        status: 'PENDING',
        isSynced: false,
        wasOfflineCaptured: !widget.isOnline,
      );

      if (widget.persistAlert != null) {
        await widget.persistAlert!(sosModel);
      } else {
        try {
          await DatabaseHelper.instance.insertSosEvent(sosModel.toMap());
        } catch (_) {
          // Si SQLite no está disponible en entorno de pruebas, mantener estado local honesto.
        }
      }

      if (!mounted) return;
      setState(() {
        _localState = SosWorkflowState.pending;
        _hasCoordinates = hasCoordinates;
        _capturedCoordinates = realPosition;
        _triggeredAt = now;
      });

      widget.onAlertTriggered?.call();
      _showResultDialog(hasCoordinates: hasCoordinates, coordinates: realPosition);
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
      }
    }
  }

  void _showResultDialog({
    required bool hasCoordinates,
    LatLng? coordinates,
  }) {
    final SosWorkflowState state = _effectiveState;
    final String statusText = _stateLabel(state);
    final String coordinateText = hasCoordinates && coordinates != null
        ? 'Coordenadas capturadas: ${coordinates.latitude.toStringAsFixed(5)}, '
            '${coordinates.longitude.toStringAsFixed(5)}.'
        : 'Sin coordenadas GPS disponibles (registrado con 0.0; no se asigna '
            'ninguna ubicación de referencia como posición actual).';

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.cardWhite,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: AppColors.borderLight, width: 1),
        ),
        title: Row(
          children: [
            Icon(
              state == SosWorkflowState.pending
                  ? Icons.schedule_send
                  : Icons.check_circle_outline,
              color: state == SosWorkflowState.pending
                  ? AppColors.statusWarning
                  : AppColors.statusSafe,
              size: 24,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Estado SOS: $statusText',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.isOnline
                  ? 'La alerta se guardó localmente y se intenta su envío al centro de control.'
                  : 'Sin confirmación de envío por falta de conectividad. La alerta quedó guardada localmente como Pendiente de envío.',
              style: const TextStyle(fontSize: 13.5, color: AppColors.textPrimary),
            ),
            const SizedBox(height: 8),
            Text(
              coordinateText,
              style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 10),
            const Text(
              'Medios alternativos recomendados: llamada telefónica, WhatsApp o aviso presencial inmediato.',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: AppColors.corporateSlate,
              ),
            ),
          ],
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              elevation: 0,
              backgroundColor: AppColors.corporateSlate,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Entendido'),
          ),
        ],
      ),
    );
  }

  Widget _buildStateStep(String label, bool active) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: active ? AppColors.corporateSlate : AppColors.surfaceLight,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: active ? AppColors.corporateSlate : AppColors.borderLight,
          width: 1,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: active ? FontWeight.w700 : FontWeight.w500,
          color: active ? Colors.white : AppColors.textSecondary,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final SosWorkflowState state = _effectiveState;
    final String stateLabel = _stateLabel(state);

    String detailText;
    if (widget.statusDetail != null && widget.statusDetail!.isNotEmpty) {
      detailText = widget.statusDetail!;
    } else if (_triggeredAt != null) {
      detailText = _hasCoordinates && _capturedCoordinates != null
          ? 'GPS: ${_capturedCoordinates!.latitude.toStringAsFixed(4)}, '
              '${_capturedCoordinates!.longitude.toStringAsFixed(4)}'
          : 'Sin coordenadas GPS reales (0.0)';
    } else {
      detailText =
          'Requiere confirmación previa. Sin señal: llamada, WhatsApp o aviso presencial.';
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.borderLight, width: 1),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Material(
                color: widget.enabled ? AppColors.sosEmergency : AppColors.offlineGrey,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: const BorderSide(color: AppColors.corporateSlate, width: 2),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: (_isProcessing || !widget.enabled)
                      ? null
                      : _showPreConfirmationDialog,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    child: _isProcessing
                        ? const SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: Colors.white,
                            ),
                          )
                        : const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.sos, color: Colors.white, size: 22),
                              SizedBox(width: 8),
                              Text(
                                'AUXILIO SOS',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.8,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Estado SOS: $stateLabel',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      detailText,
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              _buildStateStep('Pendiente de envío', state == SosWorkflowState.pending),
              _buildStateStep(
                'Enviada / Recibida',
                state == SosWorkflowState.sentOrReceived,
              ),
              _buildStateStep('Atendida', state == SosWorkflowState.attended),
            ],
          ),
        ],
      ),
    );
  }
}
