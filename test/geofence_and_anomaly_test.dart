import 'package:cuscosafe/core/ai/geofence_evaluator.dart';
import 'package:cuscosafe/core/ai/heuristic_anomaly_detector.dart';
import 'package:cuscosafe/core/constants/tour_coordinates.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  group('GeofenceEvaluator.isPointInsidePolygon', () {
    test('retorna true para los 8 complejos oficiales dentro del polígono seguro', () {
      for (final complex in TourCoordinates.officialComplexes) {
        expect(
          GeofenceEvaluator.isPointInsidePolygon(
            complex.coordinates,
            TourCoordinates.cityTourSafePolygon,
          ),
          isTrue,
          reason: '${complex.name} debe estar dentro de cityTourSafePolygon',
        );
      }

      expect(
        GeofenceEvaluator.isPointInsidePolygon(
          TourCoordinates.yuyariyOffice,
          TourCoordinates.cityTourSafePolygon,
        ),
        isTrue,
      );
      expect(
        GeofenceEvaluator.isPointInsidePolygon(
          TourCoordinates.mercadoSanPedro,
          TourCoordinates.cityTourSafePolygon,
        ),
        isTrue,
      );
    });

    test('retorna false para puntos fuera del polígono de Cusco', () {
      const LatLng outsideCusco = LatLng(-13.4500, -71.9000);
      const LatLng lima = LatLng(-12.0464, -77.0428);

      expect(
        GeofenceEvaluator.isPointInsidePolygon(
          outsideCusco,
          TourCoordinates.cityTourSafePolygon,
        ),
        isFalse,
      );
      expect(
        GeofenceEvaluator.isPointInsidePolygon(
          lima,
          TourCoordinates.cityTourSafePolygon,
        ),
        isFalse,
      );
    });

    test('retorna false cuando el polígono tiene menos de 3 vértices', () {
      expect(
        GeofenceEvaluator.isPointInsidePolygon(
          TourCoordinates.plazaDeArmas,
          const [],
        ),
        isFalse,
      );
      expect(
        GeofenceEvaluator.isPointInsidePolygon(
          TourCoordinates.plazaDeArmas,
          const [TourCoordinates.plazaDeArmas],
        ),
        isFalse,
      );
      expect(
        GeofenceEvaluator.isPointInsidePolygon(
          TourCoordinates.plazaDeArmas,
          const [TourCoordinates.plazaDeArmas, TourCoordinates.qoricancha],
        ),
        isFalse,
      );
    });
  });

  group('HeuristicAnomalyDetector', () {
    late HeuristicAnomalyDetector detector;
    final DateTime baseTime = DateTime(2026, 11, 26, 9, 0, 0);

    setUp(() {
      detector = HeuristicAnomalyDetector();
    });

    test('estado inicial registra inicio sin anomalía', () {
      final result = detector.evaluatePosition(
        currentPosition: TourCoordinates.plazaDeArmas,
        safePolygon: TourCoordinates.cityTourSafePolygon,
        currentTimestamp: baseTime,
      );

      expect(result.type, AnomalyType.none);
      expect(result.hasAnomaly, isFalse);
      expect(result.message, contains('Rastreo inicializado'));
    });

    test('desplazamiento normal (>15m) mantiene estado nominal y reinicia temporizador', () {
      detector.evaluatePosition(
        currentPosition: TourCoordinates.plazaDeArmas,
        safePolygon: TourCoordinates.cityTourSafePolygon,
        currentTimestamp: baseTime,
      );

      // ~166 metros al sur dentro del polígono
      const LatLng movedPosition = LatLng(-13.5175, -71.9788);
      final movedResult = detector.evaluatePosition(
        currentPosition: movedPosition,
        safePolygon: TourCoordinates.cityTourSafePolygon,
        currentTimestamp: baseTime.add(const Duration(minutes: 6)),
      );

      expect(movedResult.type, AnomalyType.none);
      expect(movedResult.hasAnomaly, isFalse);

      // 5 minutos después del último desplazamiento aún no llega al umbral de 10 min
      final followUp = detector.evaluatePosition(
        currentPosition: movedPosition,
        safePolygon: TourCoordinates.cityTourSafePolygon,
        currentTimestamp: baseTime.add(const Duration(minutes: 11)),
      );

      expect(followUp.type, AnomalyType.none);
      expect(followUp.hasAnomaly, isFalse);
    });

    test('inmovilidad prolongada (>=10 min) dispara prolongedStop fuera de parada programada', () {
      detector.evaluatePosition(
        currentPosition: TourCoordinates.plazaDeArmas,
        safePolygon: TourCoordinates.cityTourSafePolygon,
        currentTimestamp: baseTime,
      );

      // ~5.5 metros dentro del radio de ruido GPS (<=15m)
      const LatLng minorDrift = LatLng(-13.51605, -71.9788);
      final result = detector.evaluatePosition(
        currentPosition: minorDrift,
        safePolygon: TourCoordinates.cityTourSafePolygon,
        currentTimestamp: baseTime.add(const Duration(minutes: 10)),
        isScheduledStop: false,
      );

      expect(result.type, AnomalyType.prolongedStop);
      expect(result.hasAnomaly, isTrue);
    });

    test('parada programada (isScheduledStop: true) no dispara anomalía por inmovilidad', () {
      detector.evaluatePosition(
        currentPosition: TourCoordinates.qoricancha,
        safePolygon: TourCoordinates.cityTourSafePolygon,
        currentTimestamp: baseTime,
      );

      final result = detector.evaluatePosition(
        currentPosition: TourCoordinates.qoricancha,
        safePolygon: TourCoordinates.cityTourSafePolygon,
        currentTimestamp: baseTime.add(const Duration(minutes: 15)),
        isScheduledStop: true,
      );

      expect(result.type, AnomalyType.none);
      expect(result.hasAnomaly, isFalse);
    });

    test('salida del polígono seguro dispara outOfBounds', () {
      const LatLng outOfPolygon = LatLng(-13.4500, -71.9000);
      final result = detector.evaluatePosition(
        currentPosition: outOfPolygon,
        safePolygon: TourCoordinates.cityTourSafePolygon,
        currentTimestamp: baseTime,
      );

      expect(result.type, AnomalyType.outOfBounds);
      expect(result.hasAnomaly, isTrue);
    });
  });

  group('TourCoordinates', () {
    test('contiene los 8 complejos oficiales de la tesis con coordenadas exactas', () {
      expect(TourCoordinates.officialComplexes.length, 8);

      final Map<String, LatLng> expected = {
        "Q'enqo": const LatLng(-13.5091, -71.9708),
        'Tambomachay': const LatLng(-13.4803, -71.9672),
        'Puca Pucara': const LatLng(-13.4832, -71.9616),
        'Sacsayhuamán': const LatLng(-13.5080, -71.9816),
        'San Cristóbal': const LatLng(-13.5133, -71.9806),
        'Plaza de Armas': const LatLng(-13.5160, -71.9788),
        'Pampa del Castillo': const LatLng(-13.5191, -71.9767),
        'Qoricancha': const LatLng(-13.5204, -71.9754),
      };

      for (final entry in expected.entries) {
        final match = TourCoordinates.officialComplexes.where(
          (complex) => complex.name == entry.key,
        );
        expect(
          match.length,
          1,
          reason: 'Debe existir exactamente un complejo ${entry.key}',
        );
        expect(
          match.first.coordinates.latitude,
          closeTo(entry.value.latitude, 1e-6),
        );
        expect(
          match.first.coordinates.longitude,
          closeTo(entry.value.longitude, 1e-6),
        );
      }

      expect(TourCoordinates.yuyariyOffice, const LatLng(-13.5186, -71.9772));
      expect(TourCoordinates.mercadoSanPedro, const LatLng(-13.5200, -71.9830));
    });
  });
}
