import 'package:finanzas/core/planning/calendario_recurrente.dart';
import 'package:finanzas/core/planning/fechas_civiles.dart';
import 'package:finanzas/data/backup_service.dart';
import 'package:finanzas/data/models/account.dart';
import 'package:finanzas/data/models/enums.dart';
import 'package:finanzas/data/models/recurring_rule.dart';
import 'package:finanzas/data/models/transaction.dart';
import 'package:finanzas/data/report_service.dart';
import 'package:finanzas/data/repositories/account_repository.dart';
import 'package:finanzas/data/repositories/recurring_repository.dart';
import 'package:finanzas/data/repositories/transaction_repository.dart';
import 'package:finanzas/features/accounts/deposit_math.dart';
import 'package:finanzas/features/notifications/notification_planner.dart';
import 'package:finanzas/features/sync/net/api_serializer.dart';
import 'package:finanzas/features/sync/sync_codec.dart';
import 'package:finanzas/features/web/analytics/recurring_timeline.dart';
import 'package:finanzas/features/web/analytics/web_analytics.dart';
import 'package:finanzas/features/web/web_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'support/test_isar.dart';

void main() {
  setUpAll(() async {
    await initTestIsarCore();
    await initializeDateFormatting('es_ES');
  });

  test('el plazo y los avisos cuentan días civiles al cambiar la hora', () {
    final domingo = DateTime(2026, 3, 29);
    final lunes = DateTime(2026, 3, 30);
    expect(diasEntre(domingo, lunes), 1);
    expect(
        estimatedGrossInterestCents(
            principalCents: 1000000, rateBps: 365, start: domingo, end: lunes),
        100);
    expect(daysUntilMaturity(domingo, now: lunes), -1);
    final regla = RecurringRule()..notifyDaysBefore = 1;
    expect(computeNotifyTime(regla, lunes), DateTime(2026, 3, 29, 9));
    expect(
      siguienteOcurrencia(domingo, RecurringFrequency.daily, 1,
          diaPreferido: 29),
      lunes,
    );
    expect(
      siguienteOcurrencia(
          DateTime.utc(2024, 2, 29), RecurringFrequency.yearly, 1,
          diaPreferido: 29),
      DateTime.utc(2025, 2, 28),
    );
    expect(
      siguienteOcurrencia(
          DateTime.utc(2027, 2, 28), RecurringFrequency.yearly, 1,
          diaPreferido: 29),
      DateTime.utc(2028, 2, 29),
    );
  });

  test(
      'móvil, avisos y web recuperan el 31 y conservan el ancla en copia y sync',
      () async {
    final db = await openTestIsar();
    addTearDown(() => db.close(deleteFromDisk: true));
    final cuentas = AccountRepository(db);
    final id = await cuentas.save(Account()..name = 'Banco');
    final reglas = RecurringRepository(db);
    final regla = RecurringRule()
      ..accountId = id
      ..name = 'Alquiler'
      ..amountCents = 100
      ..notifyEnabled = true
      ..nextDate = DateTime(2026, 1, 31, 14)
      ..endDate = DateTime(2026, 3, 31);
    // Fila anterior a la actualización, sin día original persistido.
    final rid =
        await db.writeTxn(() => db.recurringRules.put(regla..uuid = 'r'));
    expect(await reglas.materializeDue(DateTime(2026, 1, 31)), 1);

    final copias = BackupService(db);
    await copias.importJson(await copias.exportJson());
    final restaurada = (await db.recurringRules.get(rid))!;
    const codec = SyncCodec();
    final datos = codec.encodeRecurring(restaurada, (_, __) => 'banco');
    final sincronizada = RecurringRule()..id = rid;
    codec.applyRecurring(sincronizada, datos, (_, __) => id);

    expect(sincronizada.diaPreferido, 31);
    expect(sincronizada.nextDate, DateTime(2026, 2, 28, 14));
    final dto =
        RecurringDto.fromJson(const ApiSerializer().recurring(sincronizada));
    expect(
      occurrencesOf(dto, from: DateTime(2026, 2), to: DateTime(2026, 4)),
      [DateTime(2026, 2, 28, 14), DateTime(2026, 3, 31, 14)],
    );
    expect(
        planNotifications([sincronizada], now: DateTime(2026, 2, 28, 10))
            .single
            .when,
        DateTime(2026, 3, 31, 9));
    expect(await reglas.materializeDue(DateTime(2026, 3, 31)), 2);
    expect(await reglas.materializeDue(DateTime(2026, 4, 30)), 0);
  });

  test('al materializar al amanecer se conserva el aviso de hoy', () {
    final regla = RecurringRule()
      ..id = 1
      ..name = 'Luz'
      ..notifyEnabled = true
      ..nextDate = DateTime(2026, 4, 30)
      ..endDate = DateTime(2026, 3, 31);
    final aviso = planNotifications([regla],
        now: DateTime(2026, 3, 31, 8), importesAnotadosHoy: {1: 2500}).single;
    expect(aviso.when, DateTime(2026, 3, 31, 9));
    expect(aviso.body, contains('25,00'));
    expect(
        planNotifications([regla],
            now: DateTime(2026, 3, 31, 10), importesAnotadosHoy: {1: 2500}),
        isEmpty);
  });

  test('octubre tiene 31 días y la gráfica retrocede por medianoches',
      () async {
    final db = await openTestIsar();
    addTearDown(() => db.close(deleteFromDisk: true));
    final cuenta = await AccountRepository(db).save(Account()..name = 'Banco');
    final transacciones = TransactionRepository(db);
    for (final (fecha, importe) in [
      (DateTime(2026, 8, 30, 23, 59), 999),
      (DateTime(2026, 8, 31), 400),
      (DateTime(2026, 9, 30, 23, 59, 59, 999, 999), 600),
      (DateTime(2026, 10, 24), 31000),
      (DateTime(2026, 11, 1), 999),
    ]) {
      await transacciones.save(TransactionModel()
        ..type = TransactionType.expense
        ..accountId = cuenta
        ..amountCents = importe
        ..date = fecha);
    }
    final desde = DateTime(2026, 10);
    final hasta = DateTime(2026, 10, 31);
    final informe = await ReportService(db).build(ReportOptions(
        from: desde, to: finDia(hasta), comparison: true, averages: true));
    expect(informe.averages!.avgDailyExpense, 1000);
    expect(informe.comparison!.expense, 1000);

    final gastos = [
      TransactionDto(
          type: TransactionType.expense,
          concept: 'Compra',
          amountCents: 1000,
          date: DateTime(2026, 10, 24),
          accountId: cuenta),
      TransactionDto(
          type: TransactionType.expense,
          concept: 'Compra',
          amountCents: 999,
          date: DateTime(2026, 11),
          accountId: cuenta),
    ];
    expect(
        periodSummary(gastos, from: desde, to: desplazarDias(hasta, 1))
            .expenseCents,
        1000);
    final curva = balanceEvolution(gastos,
        currentTotalCents: 9000, days: 5, now: DateTime(2026, 10, 27));
    expect(curva.map((p) => p.date), [
      for (var dia = 23; dia <= 27; dia++) DateTime(2026, 10, dia),
    ]);
    expect(curva.map((p) => p.balanceCents), [10000, 9000, 9000, 9000, 9000]);
  });
}
