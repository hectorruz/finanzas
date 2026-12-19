import 'package:finanzas/core/planning/goal_planning.dart';
import 'package:finanzas/data/backup_service.dart';
import 'package:finanzas/data/models/account.dart';
import 'package:finanzas/data/models/enums.dart';
import 'package:finanzas/data/models/goal.dart';
import 'package:finanzas/data/models/recurring_rule.dart';
import 'package:finanzas/data/models/transaction.dart';
import 'package:finanzas/data/repositories/account_repository.dart';
import 'package:finanzas/data/repositories/goal_repository.dart';
import 'package:finanzas/data/repositories/recurring_repository.dart';
import 'package:finanzas/data/repositories/transaction_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/test_isar.dart';

void main() {
  setUpAll(initTestIsarCore);
  test('Limita las cuotas a lo pendiente', () {
    expect(aporteObjetivo(500, 950, 1000), 50);
    expect(aporteObjetivo(500, 1100, 1000), 0);
    expect(aporteObjetivo(500, 100, 1000), 500);
  });
  test('Conversión, traspaso, modificación y borrado sin duplicar saldo',
      () async {
    final db = await openTestIsar();
    addTearDown(() => db.close(deleteFromDisk: true));
    final cuentas = AccountRepository(db);
    final metas = GoalRepository(db);
    final movimientos = TransactionRepository(db);
    final origen = await cuentas.save(Account()
      ..name = 'Banco'
      ..initialBalanceCents = 9000);
    final meta = Goal()
      ..name = 'Viaje'
      ..currentCents = 1000
      ..targetCents = 5000;
    await metas.save(meta);
    expect((await cuentas.all()).length, 1);
    await metas.save(meta, createAccount: true);
    await metas.save((await metas.all()).single, createAccount: true);
    expect((await cuentas.all()).length, 2);
    final destino = (await cuentas.getByUuid(meta.savingsAccountUuid!))!;
    final t = TransactionModel()
      ..type = TransactionType.transfer
      ..accountId = origen
      ..toAccountId = destino.id
      ..amountCents = 2000
      ..concept = 'Ahorro';
    await movimientos.save(t);
    expect((await metas.all()).single.currentCents, 3000);
    expect(await cuentas.balanceCents(origen), 7000);
    await movimientos.save(t..amountCents = 500);
    expect((await metas.all()).single.currentCents, 1500);
    await movimientos.delete(t.id);
    expect((await metas.all()).single.currentCents, 1000);
    await metas.delete(meta.id);
    expect(await cuentas.balanceCents(destino.id), 1000);
  });
  test('Restaura la regla, ajusta la última cuota y se pausa sin repetir',
      () async {
    final db = await openTestIsar();
    addTearDown(() => db.close(deleteFromDisk: true));
    final cuentas = AccountRepository(db);
    final metas = GoalRepository(db);
    final reglas = RecurringRepository(db);
    final origen = await cuentas.save(Account()
      ..name = 'Banco'
      ..initialBalanceCents = 10000);
    final meta = Goal()
      ..name = 'Viaje'
      ..targetCents = 2501;
    await metas.save(meta, createAccount: true);
    final regla = RecurringRule()
      ..name = 'Aporte'
      ..type = TransactionType.transfer
      ..accountId = origen
      ..destinationUuid = meta.savingsAccountUuid
      ..amountCents = 1000
      ..nextDate = DateTime(2026, 1);
    await reglas.save(regla);
    final backup = BackupService(db);
    await backup.importJson(await backup.exportJson());
    expect(await reglas.materializeDue(DateTime(2026, 6)), 3);
    expect(await reglas.materializeDue(DateTime(2026, 7)), 0);
    expect((await db.recurringRules.get(regla.id))!.active, isFalse);
    expect((await metas.all()).single.currentCents, 2501);
    expect(await cuentas.balanceCents(origen), 7499);
  });
}
