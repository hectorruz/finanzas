import 'package:uuid/uuid.dart';

const _uuid = Uuid();

/// UUID estable de una ocurrencia recurrente en todos los dispositivos.
///
/// La recurrencia trabaja por días, así que la hora y la zona horaria no forman
/// parte de la identidad. Dos móviles que materializan la misma regla y fecha
/// producen así el mismo movimiento lógico y la sincronización no los duplica.
String recurringOccurrenceUuid({
  required String recurringRuleUuid,
  required DateTime occurrence,
}) {
  if (recurringRuleUuid.isEmpty) {
    throw ArgumentError.value(
      recurringRuleUuid,
      'recurringRuleUuid',
      'La regla recurrente debe tener UUID',
    );
  }

  final date = '${occurrence.year.toString().padLeft(4, '0')}-'
      '${occurrence.month.toString().padLeft(2, '0')}-'
      '${occurrence.day.toString().padLeft(2, '0')}';
  return _uuid.v5(
    Namespace.url.value,
    'finanzas://recurrente/$recurringRuleUuid/$date',
  );
}
