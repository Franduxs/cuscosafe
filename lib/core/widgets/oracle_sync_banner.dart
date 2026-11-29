import 'package:flutter/material.dart';
import '../constants/app_colors.dart';

/// Indicador sobrio de estado de sincronización con la API de Oracle
/// y resumen opcional de métricas (`/api/metrics`) para Técnico y Reservas.
class OracleSyncBanner extends StatelessWidget {
  final bool isOnline;
  final bool isSyncing;
  final int pendingCount;
  final Map<String, dynamic>? metrics;
  final VoidCallback? onSyncPressed;

  const OracleSyncBanner({
    super.key,
    required this.isOnline,
    this.isSyncing = false,
    this.pendingCount = 0,
    this.metrics,
    this.onSyncPressed,
  });

  @override
  Widget build(BuildContext context) {
    final Color statusColor =
        isOnline ? AppColors.statusSafe : AppColors.statusWarning;
    final String statusText =
        isOnline ? 'Conectado a Oracle' : 'Modo offline local';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.surfaceLight,
        border: Border.all(color: AppColors.borderLight),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(
                isOnline ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
                size: 16,
                color: statusColor,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  statusText,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: statusColor,
                  ),
                ),
              ),
              if (pendingCount > 0)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(
                    'Pendientes: $pendingCount',
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              if (onSyncPressed != null)
                InkWell(
                  onTap: isSyncing ? null : onSyncPressed,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    child: Text(
                      isSyncing ? 'Sincronizando...' : 'Sincronizar',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primaryTerracotta,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          if (metrics != null && metrics!.isNotEmpty) ...[
            const SizedBox(height: 6),
            const Divider(height: 1, color: AppColors.borderLight),
            const SizedBox(height: 6),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: _buildMetricChips(metrics!),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _buildMetricChips(Map<String, dynamic> data) {
    final List<MapEntry<String, String>> items = <MapEntry<String, String>>[];
    if (data['activeTours'] != null || data['toursCount'] != null) {
      items.add(MapEntry('Tours', '${data['activeTours'] ?? data['toursCount']}'));
    }
    if (data['touristsCount'] != null || data['totalTourists'] != null) {
      items.add(MapEntry('Turistas', '${data['touristsCount'] ?? data['totalTourists']}'));
    }
    if (data['locationsCount'] != null || data['totalLocations'] != null) {
      items.add(MapEntry('Puntos', '${data['locationsCount'] ?? data['totalLocations']}'));
    }
    if (data['activeSos'] != null || data['sosCount'] != null) {
      items.add(MapEntry('SOS', '${data['activeSos'] ?? data['sosCount']}'));
    }
    if (data['openIncidents'] != null || data['incidentsCount'] != null) {
      items.add(MapEntry('Incidentes', '${data['openIncidents'] ?? data['incidentsCount']}'));
    }
    if (items.isEmpty) {
      return <Widget>[
        const Text(
          'Métricas Oracle disponibles',
          style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
        ),
      ];
    }
    return items
        .map(
          (e) => Text(
            '${e.key}: ${e.value}',
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: AppColors.textPrimary,
            ),
          ),
        )
        .toList();
  }
}
