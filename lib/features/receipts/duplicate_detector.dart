import '../../data/models/transaction.dart';
import '../../data/models/enums.dart';
import '../../core/planning/coincidencia_gasto.dart';

/// Busca en [candidates] un movimiento que parezca el **mismo apunte** que el
/// ticket escaneado: mismo importe, fecha a ±1 día y, si hay comercio, concepto
/// relacionado. Sirve para avisar antes de crear un doble apunte (p. ej. si el
/// gasto ya lo creó una regla recurrente o se anotó a mano).
///
/// Pura y sin Isar para poder testearla con listas en memoria.
TransactionModel? findPossibleDuplicate(
  List<TransactionModel> candidates, {
  required int cents,
  required DateTime date,
  required String merchant,
  int? excludeId,
  int? cuenta,
  String? tarjeta,
}) {
  for (final t in candidates) {
    if (t.id == excludeId ||
        t.deletedAt != null ||
        t.type != TransactionType.expense) {
      continue;
    }
    if (posibleMismoGasto(
        importe: cents,
        fecha: date,
        comercio: merchant,
        cuenta: cuenta,
        importePrevio: t.amountCents,
        fechaPrevia: t.date,
        concepto: t.concept,
        cuentaPrevia: t.accountId,
        tarjeta: tarjeta,
        notaPrevia: t.note,
        esTicket: t.receiptId != null)) {
      return t;
    }
  }
  return null;
}
