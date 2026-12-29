import 'dart:async';

import 'package:finanzas/core/db/isar_provider.dart';
import 'package:finanzas/core/planning/dia_civil_provider.dart';
import 'package:finanzas/data/models/account.dart';
import 'package:finanzas/data/models/app_settings.dart';
import 'package:finanzas/data/models/receipt.dart';
import 'package:finanzas/data/models/transaction.dart';
import 'package:finanzas/data/repositories/account_repository.dart';
import 'package:finanzas/data/repositories/receipt_repository.dart';
import 'package:finanzas/data/repositories/settings_repository.dart';
import 'package:finanzas/data/repositories/transaction_repository.dart';
import 'package:finanzas/features/dashboard/dashboard_providers.dart';
import 'package:finanzas/features/web/pages/web_goals_page.dart';
import 'package:finanzas/features/web/web_models.dart';
import 'package:finanzas/features/web/web_providers.dart';
import 'package:finanzas/shared/widgets/amount_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'support/test_isar.dart';

Future<T> esperar<T>(
    ProviderContainer container,
    ProviderListenable<AsyncValue<T>> provider,
    bool Function(T) coincide) async {
  final resultado = Completer<T>();
  final observador = container.listen(provider, (_, valor) {
    final dato = valor.valueOrNull;
    if (dato != null && !resultado.isCompleted && coincide(dato)) {
      resultado.complete(dato);
    }
  }, fireImmediately: true);
  try {
    return await resultado.future.timeout(const Duration(seconds: 5));
  } finally {
    observador.close();
  }
}

void main() {
  setUpAll(() async {
    await initTestIsarCore();
    await initializeDateFormatting('es_ES');
  });

  test('el total y las tarjetas observan cuentas, cobros y el cambio de día',
      () async {
    final db = await openTestIsar();
    addTearDown(() => db.close(deleteFromDisk: true));
    final reloj = StreamController<DateTime>();
    final contenedor = ProviderContainer(overrides: [
      isarProvider.overrideWithValue(db),
      diaCivilProvider.overrideWith((ref) => reloj.stream),
    ]);
    addTearDown(() async {
      contenedor.dispose();
      await reloj.close();
    });
    final saldo = contenedor.listen(totalBalanceProvider, (_, __) {});
    addTearDown(saldo.close);
    reloj.add(DateTime(2026, 1, 31));

    final cuentas = AccountRepository(db);
    final cuenta = Account()
      ..name = 'Banco'
      ..chargeExpensesNextBusinessDay = true;
    final id = await cuentas.save(cuenta);
    await SettingsRepository(db).update((s) => s.balanceSubtotals = [
          BalanceSubtotal(name: 'Ahorro', accountIds: [id]).encode(),
        ]);
    await esperar(contenedor, totalBalanceProvider, (v) => v == 0);
    cuenta.initialBalanceCents = 45000;
    await cuentas.save(cuenta);
    await esperar(contenedor, totalBalanceProvider, (v) => v == 45000);
    await esperar(contenedor, balanceSubtotalsProvider,
        (v) => v.isNotEmpty && v.single.cents == 45000);
    await esperar(contenedor, accountsCardRowsProvider,
        (v) => v.isNotEmpty && v.single.rolledCents == 45000);

    await TransactionRepository(db).save(TransactionModel()
      ..accountId = id
      ..date = DateTime(2026, 1, 31, 12)
      ..amountCents = 1000);
    await esperar(
        contenedor, monthComparisonProvider, (v) => v.currentExpense == 0);
    reloj.add(DateTime(2026, 2));
    await esperar(contenedor, totalBalanceProvider, (v) => v == 44000);
    await esperar(contenedor, monthComparisonProvider,
        (v) => v.currentExpense == 1000 && v.previousExpense == 0);
    await cuentas.save(cuenta..archived = true);
    await esperar(contenedor, balanceSubtotalsProvider,
        (v) => v.isNotEmpty && v.single.cents == 0);
    await esperar(contenedor, accountsCardRowsProvider, (v) => v.isEmpty);
    await esperar(contenedor, totalBalanceProvider, (v) => v == 0);
  });

  test('el ranking reacciona al alta, edición y baja de tickets', () async {
    final db = await openTestIsar();
    addTearDown(() => db.close(deleteFromDisk: true));
    final contenedor =
        ProviderContainer(overrides: [isarProvider.overrideWithValue(db)]);
    addTearDown(contenedor.dispose);
    final repo = ReceiptRepository(db);
    final primero = Receipt()
      ..merchant = 'Tienda'
      ..totalCents = 1000;
    final segundo = Receipt()
      ..merchant = 'Tienda'
      ..totalCents = 2000;
    await repo.save(primero);
    await esperar(
        contenedor, merchantStatsProvider, (v) => v.single.totalCents == 1000);
    final id = await repo.save(segundo);
    await esperar(contenedor, merchantStatsProvider,
        (v) => v.single.totalCents == 3000 && v.single.count == 2);
    await repo.save(segundo..totalCents = 2500);
    await esperar(
        contenedor, merchantStatsProvider, (v) => v.single.totalCents == 3500);
    await repo.delete(id);
    await esperar(contenedor, merchantStatsProvider,
        (v) => v.single.totalCents == 1000 && v.single.count == 1);
  });

  test('cada límite de importe se puede borrar por separado', () {
    const filtro = TransactionFilter(minCents: 300, maxCents: 600);
    expect(filtro.copyWith(minCents: null).minCents, isNull);
    expect(filtro.copyWith(minCents: null).maxCents, 600);
    expect(filtro.copyWith(maxCents: null).minCents, 300);
    expect(filtro.copyWith(maxCents: null).maxCents, isNull);
  });

  testWidgets('el importe acepta el OCR tardío y conserva una corrección',
      (tester) async {
    int? importe;
    Future<void> mostrar(int? sugerido) => tester.pumpWidget(MaterialApp(
            home: Scaffold(
                body: AmountField(
          initialCents: sugerido,
          onChangedCents: (cents) => importe = cents,
        ))));
    await mostrar(null);
    await mostrar(2300);
    final editable = find.byType(EditableText);
    expect(tester.widget<EditableText>(editable).controller.text, '23,00');
    await tester.enterText(editable, '24,50');
    await mostrar(4900);
    expect(tester.widget<EditableText>(editable).controller.text, '24,50');
    expect(importe, 2450);
  });

  testWidgets('el planificador abre y respeta la privacidad a 960 px',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(960, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final contenedor = ProviderContainer(overrides: [
      webGoalsProvider.overrideWith((ref) async => [
            GoalDto(id: 1, name: 'Viaje', targetCents: 250000),
          ]),
    ]);
    addTearDown(contenedor.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: contenedor,
        child: const MaterialApp(home: Scaffold(body: WebGoalsPage()))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Viaje'));
    await tester.pumpAndSettle();
    expect(find.byType(Slider), findsOneWidget);
    contenedor.read(webHideAmountsProvider.notifier).state = true;
    await tester.pumpAndSettle();
    expect(find.byType(Slider), findsNothing);
    expect(find.text('Muestra los importes para usar el simulador.'),
        findsOneWidget);
  });
}
