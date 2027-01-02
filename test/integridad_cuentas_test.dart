import 'package:finanzas/data/backup_service.dart';
import 'package:finanzas/data/models/account.dart';
import 'package:finanzas/data/models/enums.dart';
import 'package:finanzas/data/models/recurring_rule.dart';
import 'package:finanzas/data/models/transaction.dart';
import 'package:finanzas/data/report_service.dart';
import 'package:finanzas/data/repositories/account_repository.dart';
import 'package:finanzas/data/repositories/recurring_repository.dart';
import 'package:finanzas/features/sync/sync_codec.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:isar_community/isar.dart';
import 'support/test_isar.dart';

void main() {
  setUpAll(initTestIsarCore);
  setUpAll(() => initializeDateFormatting('es'));
  late Isar db;
  late AccountRepository cuentas;
  late RecurringRepository reglas;
  late int id;
  final dia = DateTime(2026, 1, 31);
  setUp(() async {
    db = await openTestIsar();
    cuentas = AccountRepository(db);
    reglas = RecurringRepository(db);
    id = await cuentas.save(Account()
      ..name = 'Banco'
      ..initialBalanceCents = 90000);
  });
  tearDown(() => db.close(deleteFromDisk: true));
  RecurringRule luz() => RecurringRule()
    ..name = 'Luz'
    ..accountId = id
    ..amountCents = 3000
    ..nextDate = dia;

  test('el saldo inicial eliminado tampoco aparece en PDF ni Excel', () async {
    await cuentas.delete(id);
    expect(await cuentas.balanceCents(id), 0);
    final datos = await ReportService(db).build(ReportOptions(
        from: dia, to: dia, includeArchived: true, accountIds: [id]));
    expect(datos.accountBalances, isEmpty);
    expect(datos.accountNames, isEmpty);
  });

  test('saldos, movimientos, portada y rankings usan las cuentas visibles',
      () async {
    final archivada = await cuentas.save(Account()
      ..name = 'Antigua'
      ..archived = true);
    final borrada = await cuentas.save(Account()..name = 'Borrada');
    final circular = Account()..name = 'Fuera del árbol';
    circular.id = await cuentas.save(circular);
    await cuentas.save(circular..parentId = circular.id);
    await cuentas.delete(borrada);
    await db.writeTxn(() async {
      for (final cuenta in [id, archivada, borrada, circular.id, 9999]) {
        await db.transactions.put(TransactionModel()
          ..accountId = cuenta
          ..type = TransactionType.expense
          ..concept = 'Compra'
          ..amountCents = 125
          ..date = dia);
      }
    });
    final servicio = ReportService(db);
    final datos = await servicio.build(ReportOptions(from: dia, to: dia));
    expect(datos.accountBalances.map((a) => a.label), ['Banco']);
    expect(datos.accountUsage.single.label, 'Banco');
    expect(datos.expenseByAccount.single.label, 'Banco');
    expect(datos.movements.single.accountId, id);
    expect(datos.totalExpense, 125);
    final ampliado = await servicio
        .build(ReportOptions(from: dia, to: dia, includeArchived: true));
    expect(ampliado.accountNames.keys, unorderedEquals([id, archivada]));
    expect(ampliado.totalExpense, 250);
    final obsoleto = await servicio
        .build(ReportOptions(from: dia, to: dia, accountIds: [borrada]));
    expect(obsoleto.movements, isEmpty);
    expect(obsoleto.accountBalances, isEmpty);
  });

  test('las transferencias requieren dos extremos visibles y uno seleccionado',
      () {
    final filtro = CuentasInforme([1, 2], [2, 99]);
    expect(filtro.incluye(99), isFalse);
    expect(filtro.admiteMovimiento(1, 2), isTrue);
    expect(filtro.admiteMovimiento(1, null), isFalse);
    expect(filtro.admiteMovimiento(99, 2), isFalse);
    expect(filtro.admiteMovimiento(2, 99), isFalse);
  });

  for (final tipo in [TransactionType.expense, TransactionType.income]) {
    test('borrar pausa $tipo y sobrevive a restauración y sync', () async {
      final clave = await reglas.save(luz()..type = tipo);
      await cuentas.delete(id);
      final copia = BackupService(db);
      await copia.importJson(await copia.exportJson());
      expect(await reglas.materializeDue(dia), 0);
      final r = (await db.recurringRules.get(clave))!;
      expect(r.active, isFalse);
      expect(r.motivoPausa, contains('eliminada'));
      const codec = SyncCodec();
      final otra = RecurringRule();
      codec.applyRecurring(
          otra, codec.encodeRecurring(r, (c, i) => 'origen'), (c, u) => id);
      expect(otra.motivoPausa, r.motivoPausa);
      expect(await db.transactions.count(), 0);
    });
  }

  test('desarchivar exige revisar la próxima fecha', () async {
    final clave = await reglas.save(luz());
    await cuentas.archive(id);
    await cuentas.archive(id, archived: false);
    expect(await reglas.materializeDue(dia), 0);
    final r = (await db.recurringRules.get(clave))!;
    expect(r.motivoPausa, contains('archivada'));
    r.active = true;
    await expectLater(reglas.save(r), throwsStateError);
    await reglas.save(r, fechaRevisada: true);
    expect(await reglas.materializeDue(dia), 1);
    expect((await db.recurringRules.get(clave))!.motivoPausa, isNull);
  });

  test('origen en tránsito se resuelve por UUID sin pausar ni adelantar',
      () async {
    const codec = SyncCodec();
    final r = RecurringRule();
    codec.applyRecurring(
        r,
        codec.encodeRecurring(
            luz()..uuid = 'regla', (c, i) => i == id ? 'remota' : null),
        (c, u) => null);
    final clave = await db.writeTxn(() => db.recurringRules.put(r));
    expect(await reglas.materializeDue(dia), 0);
    final pendiente = (await db.recurringRules.get(clave))!;
    expect(pendiente.active, isTrue);
    await expectLater(BackupService(db).exportJson(), throwsStateError);
    expect(pendiente.nextDate, dia);
    expect(codec.encodeRecurring(pendiente, (c, i) => null).data['accountUuid'],
        'remota');
    final remota = await cuentas.save(Account()
      ..name = 'Remota'
      ..uuid = 'remota');
    expect(await reglas.materializeDue(dia), 1);
    expect((await db.transactions.where().findFirst())!.accountId, remota);
  });
}
