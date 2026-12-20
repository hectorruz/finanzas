import 'dart:convert';
import 'package:crypto/crypto.dart';

import '../core/sync/syncable.dart';
import '../features/sync/model/entity_change.dart';
import '../features/sync/sync_codec.dart';
import 'models/account.dart';
import 'models/category.dart';
import 'models/goal.dart';
import 'models/receipt.dart';
import 'models/recurring_rule.dart';
import 'models/transaction.dart';

/// La web edita en la misma base que el móvil. Aquí interesan también los
/// ids locales, por si una restauración reasigna un id a otro UUID.
String revisionRegistro(Syncable fila) {
  const codec = SyncCodec();
  String? local(SyncCollection grupo, int? id) => id?.toString();
  final cambio = switch (fila) {
    Account a => codec.encodeAccount(a, local),
    Category c => codec.encodeCategory(c, local),
    TransactionModel t => codec.encodeTransaction(t, local),
    RecurringRule r => codec.encodeRecurring(r, local),
    Receipt r => codec.encodeReceipt(r, local),
    Goal g => codec.encodeGoal(g, local),
    _ => throw ArgumentError('Registro desconocido'),
  };
  if (fila is Goal && fila.savingsAccountUuid != null) {
    // El saldo se calcula al listar y no forma parte del formulario.
    cambio.data.remove('currentCents');
  }
  return sha256.convert(utf8.encode(jsonEncode(cambio.toJson()))).toString();
}

/// Siempre dentro de la transacción que escribe, incluso en los lotes.
void comprobarRevision(Syncable? actual, String? esperada) {
  if (esperada != null &&
      (actual == null ||
          actual.deletedAt != null ||
          revisionRegistro(actual) != esperada)) {
    throw StateError(
        'El registro ha cambiado. Actualiza la lista y revisa los cambios.');
  }
}
