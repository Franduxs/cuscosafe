import 'package:latlong2/latlong.dart';

/// Modelo inmutable de cada complejo oficial del circuito City Tour Cusco.
class TourComplex {
  final String id;
  final String name;
  final String subtitle;
  final LatLng coordinates;

  const TourComplex({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.coordinates,
  });
}

/// Coordenadas y perímetros de los puntos oficiales del City Tour de EPG YUYARIY S.A.C.
/// Centro Histórico y circuito arqueológico de Cusco, Perú.
class TourCoordinates {
  // Sede Central de YUYARIY (Av. El Sol)
  static const LatLng yuyariyOffice = LatLng(-13.5186, -71.9772);

  // Punto de recojo oficial previo al circuito (no altera los 8 complejos oficiales)
  static const LatLng plazaRegocijo = LatLng(-13.5169, -71.9799);
  static const String plazaRegocijoLabel = 'Plaza Regocijo (Recojo)';
  static const TourComplex plazaRegocijoPoint = TourComplex(
    id: 'plaza_regocijo',
    name: plazaRegocijoLabel,
    subtitle: 'Punto de recojo',
    coordinates: plazaRegocijo,
  );

  // 8 Complejos Oficiales de la Tesis
  static const LatLng qenqo = LatLng(-13.5091, -71.9708);
  static const LatLng tambomachay = LatLng(-13.4803, -71.9672);
  static const LatLng pucaPucara = LatLng(-13.4832, -71.9616);
  static const LatLng sacsayhuaman = LatLng(-13.5080, -71.9816);
  static const LatLng sanCristobal = LatLng(-13.5133, -71.9806);
  static const LatLng plazaDeArmas = LatLng(-13.5160, -71.9788);
  static const LatLng pampaDelCastillo = LatLng(-13.5191, -71.9767);
  static const LatLng qoricancha = LatLng(-13.5204, -71.9754);

  // Compatibilidad con referencias previas
  static const LatLng mercadoSanPedro = LatLng(-13.5200, -71.9830);

  /// Lista oficial de los 8 complejos del City Tour registrados en la tesis.
  static const List<TourComplex> officialComplexes = [
    TourComplex(
      id: 'qenqo',
      name: "Q'enqo",
      subtitle: 'Complejo arqueológico',
      coordinates: qenqo,
    ),
    TourComplex(
      id: 'tambomachay',
      name: 'Tambomachay',
      subtitle: 'Culto al agua',
      coordinates: tambomachay,
    ),
    TourComplex(
      id: 'pucapucara',
      name: 'Puca Pucara',
      subtitle: 'Fortaleza roja',
      coordinates: pucaPucara,
    ),
    TourComplex(
      id: 'sacsayhuaman',
      name: 'Sacsayhuamán',
      subtitle: 'Parque arqueológico',
      coordinates: sacsayhuaman,
    ),
    TourComplex(
      id: 'sancristobal',
      name: 'San Cristóbal',
      subtitle: 'Mirador y templo',
      coordinates: sanCristobal,
    ),
    TourComplex(
      id: 'plaza_armas',
      name: 'Plaza de Armas',
      subtitle: 'Centro Histórico',
      coordinates: plazaDeArmas,
    ),
    TourComplex(
      id: 'pampa_castillo',
      name: 'Pampa del Castillo',
      subtitle: 'Calle histórica',
      coordinates: pampaDelCastillo,
    ),
    TourComplex(
      id: 'qoricancha',
      name: 'Qoricancha',
      subtitle: 'Templo del Sol',
      coordinates: qoricancha,
    ),
  ];

  /// Polígono delimitador del Geocercado (Safe Zone) del City Tour en Cusco.
  /// Cubre los 8 complejos oficiales, incluyendo Tambomachay, Puca Pucara y Q'enqo al norte/noreste.
  static const List<LatLng> cityTourSafePolygon = [
    LatLng(-13.4750, -71.9730), // Extremo Norte (Tambomachay norte)
    LatLng(-13.4790, -71.9560), // Extremo Noreste (Puca Pucara)
    LatLng(-13.5080, -71.9580), // Extremo Este (Q'enqo / San Blas alto)
    LatLng(-13.5240, -71.9710), // Extremo Sureste (Av. El Sol / Qoricancha sur)
    LatLng(-13.5245, -71.9865), // Extremo Suroeste (San Pedro / Estación tren)
    LatLng(-13.5060, -71.9880), // Extremo Noroeste (Sacsayhuamán / Cristo Blanco)
  ];
}
