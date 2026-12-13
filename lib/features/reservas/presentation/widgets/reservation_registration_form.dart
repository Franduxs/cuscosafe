import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/cuscosafe_api_client.dart';

class _RegistrationPersonControllers {
  final TextEditingController name = TextEditingController();
  final TextEditingController passport = TextEditingController();
  final TextEditingController phone = TextEditingController();
  void dispose() { name.dispose(); passport.dispose(); phone.dispose(); }
}

class ReservationRegistrationForm extends StatefulWidget {
  final List<Map<String, dynamic>> availableTours;
  final String initialTourId;
  final CuscosafeApiClient apiClient;
  final Future<void> Function(Map<String, dynamic>) onSaved;
  const ReservationRegistrationForm({super.key, required this.availableTours, required this.initialTourId, required this.apiClient, required this.onSaved});
  @override
  State<ReservationRegistrationForm> createState() => _ReservationRegistrationFormState();
}

class _ReservationRegistrationFormState extends State<ReservationRegistrationForm> {
  final _formKey = GlobalKey<FormState>();
  final _tourType = TextEditingController();
  final _schedule = TextEditingController();
  final _hotel = TextEditingController();
  final _meetingPoint = TextEditingController();
  final _notes = TextEditingController();
  final List<_RegistrationPersonControllers> _people = <_RegistrationPersonControllers>[
    _RegistrationPersonControllers(),
  ];
  late String _tourId = widget.initialTourId;
  String _shift = 'M';
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _tourType.dispose(); _schedule.dispose(); _hotel.dispose(); _meetingPoint.dispose(); _notes.dispose();
    for (final person in _people) { person.dispose(); }
    super.dispose();
  }

  String? _required(String? value) => value == null || value.trim().isEmpty ? 'Campo obligatorio' : null;

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final Set<String> passports = <String>{};
    for (final person in _people) {
      final String passport = person.passport.text.trim().toLowerCase();
      if (!passports.add(passport)) {
        setState(() => _error = 'Hay pasaportes duplicados en la reserva.');
        return;
      }
    }
    setState(() { _sending = true; _error = null; });
    try {
      final Map<String, dynamic> result = await widget.apiClient.registerPublicReservation(
        tourId: _tourId, tourType: _tourType.text.trim(), schedule: _schedule.text.trim(),
        shift: _shift, hotel: _hotel.text.trim(), meetingPoint: _meetingPoint.text.trim(), notes: _notes.text,
        tourists: _people.map((person) => <String, dynamic>{
          'name': person.name.text.trim(), 'passportNumber': person.passport.text.trim(),
          if (person.phone.text.trim().isNotEmpty) 'phone': person.phone.text.trim(),
        }).toList(),
      );
      if (!mounted) return;
      _tourType.clear(); _schedule.clear(); _hotel.clear(); _meetingPoint.clear(); _notes.clear();
      for (final person in _people) { person.dispose(); }
      _people
        ..clear()
        ..add(_RegistrationPersonControllers());
      _formKey.currentState?.reset();
      for (final person in _people) { person.name.clear(); person.passport.clear(); person.phone.clear(); }
      setState(() { _shift = 'M'; _sending = false; });
      await widget.onSaved(result);
    } on CuscosafeApiException catch (error) {
      if (mounted) setState(() { _error = error.message; _sending = false; });
    } catch (_) {
      if (mounted) setState(() { _error = 'No se pudo guardar la reserva. Inténtalo de nuevo.'; _sending = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Form(key: _formKey, child: SingleChildScrollView(child: Column(
        mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Nueva reserva', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(value: _tourId, isExpanded: true, decoration: const InputDecoration(labelText: 'Grupo operativo'),
            items: widget.availableTours.map((tour) { final String id = tour['id']?.toString() ?? ''; return DropdownMenuItem(value: id, child: Text(tour['groupLabel']?.toString() ?? tour['name']?.toString() ?? id, overflow: TextOverflow.ellipsis)); }).toList(),
            onChanged: _sending ? null : (value) { if (value != null) setState(() => _tourId = value); }),
          _field(_tourType, 'Tipo de tour', max: 120, validator: _required),
          _field(_schedule, 'Horario', hint: 'HH:mm', validator: (value) => value == null || !RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(value.trim()) ? 'Usa el formato HH:mm' : null),
          DropdownButtonFormField<String>(value: _shift, decoration: const InputDecoration(labelText: 'Turno'), items: const [DropdownMenuItem(value: 'M', child: Text('Mañana')), DropdownMenuItem(value: 'T', child: Text('Tarde'))], onChanged: _sending ? null : (value) { if (value != null) setState(() => _shift = value); }),
          _field(_hotel, 'Hotel o alojamiento', max: 160, validator: _required),
          _field(_meetingPoint, 'Punto de encuentro', max: 160, validator: _required),
          _field(_notes, 'Observaciones (opcional)', max: 500, lines: 3),
          const SizedBox(height: 8),
          ..._people.asMap().entries.map((entry) {
            final int index = entry.key; final person = entry.value;
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [Expanded(child: Text(index == 0 ? 'Titular' : 'Turista ${index + 1}', style: const TextStyle(fontWeight: FontWeight.bold))), IconButton(tooltip: 'Quitar turista', onPressed: _sending || _people.length == 1 ? null : () => setState(() { _people.removeAt(index).dispose(); }), icon: const Icon(Icons.remove_circle_outline))]),
              _field(person.name, 'Nombre', max: 120, validator: _required),
              _field(person.passport, 'Pasaporte', max: 40, validator: _required),
              _field(person.phone, 'Teléfono', max: 40),
            ]);
          }),
          Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: _sending || _people.length >= 20 ? null : () => setState(() => _people.add(_RegistrationPersonControllers())), icon: const Icon(Icons.person_add_alt_1), label: const Text('Agregar persona'))),
          if (_error != null) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(_error!, style: const TextStyle(color: AppColors.sosEmergency))),
          SizedBox(width: double.infinity, child: FilledButton(onPressed: _sending ? null : _save, child: Text(_sending ? 'Guardando…' : 'Guardar reserva'))),
        ],
      ))),
    ));
  }

  Widget _field(TextEditingController controller, String label, {int? max, int lines = 1, String? hint, String? Function(String?)? validator}) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: TextFormField(controller: controller, maxLength: max, maxLines: lines, validator: validator, decoration: InputDecoration(labelText: label, hintText: hint, counterText: '')),
  );
}

