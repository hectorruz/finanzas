import 'package:isar_community/isar.dart';
import '../../core/sync/sync_stamp.dart';
import '../models/account.dart';
import '../models/enums.dart';
import '../models/recurring_rule.dart';

String? motivoCuenta(Account? cuenta, String papel) {
  if (cuenta == null) return 'Falta la cuenta de $papel';
  if (cuenta.deletedAt != null) return 'Cuenta de $papel eliminada';
  if (cuenta.archived) return 'Cuenta de $papel archivada';
  return null;
}

String? motivoRegla(RecurringRule regla, Account? origen, Account? destino) {
  final problema = motivoCuenta(origen, 'origen');
  if (problema != null || regla.type != TransactionType.transfer) {
    return problema;
  }
  if (origen?.id == destino?.id) return 'Origen y destino deben ser distintos';
  return motivoCuenta(destino, 'destino');
}

/// Se ejecuta después de resolver las relaciones y en la misma escritura que
/// modifica las cuentas. Una referencia de sync en tránsito no es un borrado.
Future<void> revisarReglasEnTxn(Isar db) async {
  final reglas = await db.recurringRules.filter().deletedAtIsNull().findAll();
  if (reglas.isEmpty) return;
  final cuentas = await db.accounts.where().findAll();
  final porId = {for (final a in cuentas) a.id: a};
  final porUuid = {for (final a in cuentas) a.uuid: a};
  for (final r in reglas) {
    final pendiente = r.origenPendienteUuid;
    if (pendiente != null) {
      final origen = porUuid[pendiente];
      if (origen == null) continue;
      r
        ..accountId = origen.id
        ..origenPendienteUuid = null;
      // Resolver el id local no es una modificación del contenido compartido.
      await db.recurringRules.put(r);
    }
    if (!r.active) continue;
    final destino = porUuid[r.destinationUuid];
    final origen = porId[r.accountId];
    if (r.type == TransactionType.transfer &&
        r.destinationUuid != null &&
        destino == null &&
        motivoCuenta(origen, 'origen') == null) {
      continue;
    }
    final motivo = motivoRegla(r, origen, destino);
    if (motivo == null) continue;
    r
      ..active = false
      ..motivoPausa = motivo;
    stampForSave(r);
    await db.recurringRules.put(r);
  }
}
