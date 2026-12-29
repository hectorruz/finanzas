import '../../../core/planning/calendario_recurrente.dart';
import '../../../core/planning/fechas_civiles.dart';
import '../../../data/models/enums.dart';
import '../web_models.dart';

/// Una ocurrencia futura de una regla recurrente (para el timeline).
class RecurringOccurrence {
  const RecurringOccurrence(this.rule, this.date);
  final RecurringDto rule;
  final DateTime date;

  /// Efecto sobre el balance total (ingreso +, gasto -).
  int get signedCents => rule.type == TransactionType.transfer
      ? 0
      : rule.type == TransactionType.income
          ? rule.amountCents
          : -rule.amountCents;
}

/// Ocurrencias de una regla activa dentro de `[from, to]`, respetando su
/// `endDate`. Empieza en `nextDate` y avanza por frecuencia×intervalo. Acota el
/// número de iteraciones por seguridad.
List<DateTime> occurrencesOf(
  RecurringDto rule, {
  required DateTime from,
  required DateTime to,
}) {
  if (!rule.active || rule.origenPendiente) return const [];
  final out = <DateTime>[];
  var d = rule.nextDate;
  var guard = 0;
  while (diasEntre(d, to) >= 0 && guard++ < 1000) {
    final beyondEnd = rule.endDate != null && diasEntre(rule.endDate!, d) > 0;
    if (beyondEnd) break;
    if (diasEntre(from, d) >= 0) out.add(d);
    d = siguienteOcurrencia(d, rule.frequency, rule.interval,
        diaPreferido: rule.diaPreferido ?? rule.nextDate.day);
  }
  return out;
}

/// Todas las ocurrencias de todas las reglas en `[from, to]`, ordenadas por
/// fecha (timeline unificada de próximos cargos/ingresos).
List<RecurringOccurrence> upcomingTimeline(
  List<RecurringDto> rules, {
  required DateTime from,
  required DateTime to,
}) {
  final out = <RecurringOccurrence>[];
  for (final rule in rules) {
    for (final date in occurrencesOf(rule, from: from, to: to)) {
      out.add(RecurringOccurrence(rule, date));
    }
  }
  out.sort((a, b) => a.date.compareTo(b.date));
  return out;
}
