import 'package:finanzas/core/planning/charge_date_planner.dart';
import 'package:finanzas/data/models/account.dart';
import 'package:finanzas/data/models/enums.dart';
import 'package:finanzas/data/models/transaction.dart';
import 'package:finanzas/data/report_service.dart';
import 'package:finanzas/data/repositories/account_repository.dart';
import 'package:finanzas/data/repositories/transaction_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'support/test_isar.dart';

void main() {
  group('calendario hábil español', () {
    test('avanza un día entre semana', () {
      expect(
        nextSpanishBusinessDay(DateTime(2026, 7, 27)),
        DateTime(2026, 7, 28),
      );
    });

    test('salta fin de semana', () {
      expect(
        nextSpanishBusinessDay(DateTime(2026, 7, 31)),
        DateTime(2026, 8, 3),
      );
    });

    test('salta Viernes Santo y el fin de semana', () {
      expect(
        nextSpanishBusinessDay(DateTime(2026, 4, 2)),
        DateTime(2026, 4, 6),
      );
    });

    test('salta Navidad y cruza el año por Año Nuevo', () {
      expect(
        nextSpanishBusinessDay(DateTime(2026, 12, 24)),
        DateTime(2026, 12, 28),
      );
      expect(
        nextSpanishBusinessDay(DateTime(2026, 12, 31)),
        DateTime(2027, 1, 4),
      );
    });
  });

  group('persistencia y fecha efectiva', () {
    setUpAll(() async {
      initTestIsarCore();
      await initializeDateFormatting('es');
    });

    late Isar isar;
    late AccountRepository accounts;
    late TransactionRepository transactions;

    setUp(() async {
      isar = await openTestIsar();
      accounts = AccountRepository(isar);
      transactions = TransactionRepository(isar);
    });

    tearDown(() async => isar.close(deleteFromDisk: true));

    Future<int> enabledAccount(String name) => accounts.save(Account()
      ..name = name
      ..type = AccountType.bank
      ..chargeExpensesNextBusinessDay = true);

    test('solo los gastos nuevos de una cuenta activada reciben cobro',
        () async {
      final account = Account()..name = 'Tarjeta';
      final accountId = await accounts.save(account);
      final oldId = await transactions.save(TransactionModel()
        ..type = TransactionType.expense
        ..amountCents = 100
        ..accountId = accountId
        ..date = DateTime(2026, 7, 31));

      account.chargeExpensesNextBusinessDay = true;
      await accounts.save(account);

      final old = (await transactions.getById(oldId))!..concept = 'Editado';
      await transactions.save(old);
      expect((await transactions.getById(oldId))!.chargeDate, isNull);

      final newId = await transactions.save(TransactionModel()
        ..type = TransactionType.expense
        ..amountCents = 200
        ..accountId = accountId
        ..date = DateTime(2026, 7, 31));
      expect(
        (await transactions.getById(newId))!.chargeDate,
        DateTime(2026, 8, 3),
      );
    });

    test('recalcula al cambiar fecha/cuenta/tipo y conserva en otros cambios',
        () async {
      final enabledId = await enabledAccount('Tarjeta');
      final disabledId = await accounts.save(Account()..name = 'Banco');
      final id = await transactions.save(TransactionModel()
        ..type = TransactionType.expense
        ..amountCents = 100
        ..accountId = enabledId
        ..date = DateTime(2026, 7, 31));

      var transaction = (await transactions.getById(id))!;
      transaction.amountCents = 500;
      await transactions.save(transaction);
      expect(
        (await transactions.getById(id))!.chargeDate,
        DateTime(2026, 8, 3),
      );

      transaction = (await transactions.getById(id))!;
      transaction.date = DateTime(2026, 8, 3);
      await transactions.save(transaction);
      expect(
        (await transactions.getById(id))!.chargeDate,
        DateTime(2026, 8, 4),
      );

      transaction = (await transactions.getById(id))!;
      transaction.type = TransactionType.income;
      await transactions.save(transaction);
      expect((await transactions.getById(id))!.chargeDate, isNull);

      transaction = (await transactions.getById(id))!;
      transaction.type = TransactionType.expense;
      await transactions.save(transaction);
      expect((await transactions.getById(id))!.chargeDate, isNotNull);

      await transactions.bulkSetAccount([id], disabledId);
      expect((await transactions.getById(id))!.chargeDate, isNull);
    });

    test('el saldo descuenta el gasto desde el día de cobro', () async {
      final accountId = await enabledAccount('Tarjeta');
      await transactions.save(TransactionModel()
        ..type = TransactionType.expense
        ..amountCents = 750
        ..accountId = accountId
        ..date = DateTime(2026, 7, 31));

      expect(
        await accounts.balanceCents(accountId, asOf: DateTime(2026, 8, 2)),
        0,
      );
      expect(
        await accounts.balanceCents(accountId, asOf: DateTime(2026, 8, 3)),
        -750,
      );
    });

    test('un gasto del 31 de julio entra en el informe de agosto', () async {
      final accountId = await enabledAccount('Tarjeta');
      await transactions.save(TransactionModel()
        ..type = TransactionType.expense
        ..amountCents = 990
        ..accountId = accountId
        ..date = DateTime(2026, 7, 31));
      final reports = ReportService(isar);

      final july = await reports.build(ReportOptions(
        from: DateTime(2026, 7, 1),
        to: DateTime(2026, 7, 31, 23, 59, 59),
      ));
      final august = await reports.build(ReportOptions(
        from: DateTime(2026, 8, 1),
        to: DateTime(2026, 8, 31, 23, 59, 59),
      ));

      expect(july.movements, isEmpty);
      expect(july.totalExpense, 0);
      expect(august.movements.single.effectiveDate, DateTime(2026, 8, 3));
      expect(august.totalExpense, 990);
    });
  });
}
