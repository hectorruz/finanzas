import '../../data/models/enums.dart';
import 'fechas_civiles.dart';

/// Conserva el día preferido al pasar por meses más cortos.
DateTime siguienteOcurrencia(
  DateTime fecha,
  RecurringFrequency frecuencia,
  int intervalo, {
  required int diaPreferido,
}) {
  final paso = intervalo < 1 ? 1 : intervalo;
  final DateTime dia;
  switch (frecuencia) {
    case RecurringFrequency.daily:
      dia = desplazarDias(fecha, paso);
    case RecurringFrequency.weekly:
      dia = desplazarDias(fecha, 7 * paso);
    case RecurringFrequency.monthly:
    case RecurringFrequency.yearly:
      final salto = frecuencia == RecurringFrequency.yearly ? 12 * paso : paso;
      final mes = fecha.month + salto;
      final ultimo = DateTime.utc(fecha.year, mes + 1, 0).day;
      final preferido =
          diaPreferido >= 1 && diaPreferido <= 31 ? diaPreferido : fecha.day;
      dia = DateTime.utc(
          fecha.year, mes, preferido > ultimo ? ultimo : preferido);
  }
  final construir = fecha.isUtc ? DateTime.utc : DateTime.new;
  return construir(dia.year, dia.month, dia.day, fecha.hour, fecha.minute,
      fecha.second, fecha.millisecond, fecha.microsecond);
}
