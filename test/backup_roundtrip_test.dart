import 'dart:convert';

import 'package:finanzas/data/backup_service.dart';
import 'package:finanzas/data/models/account.dart';
import 'package:finanzas/data/models/transaction.dart';
import 'package:finanzas/data/models/receipt.dart';
import 'package:finanzas/data/repositories/receipt_repository.dart';
import 'package:finanzas/data/repositories/account_repository.dart';
import 'package:finanzas/data/repositories/settings_repository.dart';
import 'package:finanzas/data/repositories/transaction_repository.dart';
import 'package:isar_community/isar.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/test_isar.dart';

/// Verifica que el backup conserva los campos de sincronización y que un backup
/// antiguo (v1, sin uuid) se importa generando uuids.
void main() {
  setUpAll(initTestIsarCore);

  late Isar isar;
  late BackupService backup;
  setUp(() async {
    isar = await openTestIsar();
    backup = BackupService(isar);
  });
  tearDown(() async => isar.close(deleteFromDisk: true));

  test('export → import conserva uuid/updatedAt/deletedAt', () async {
    final accounts = AccountRepository(isar);
    final txns = TransactionRepository(isar);
    final accId = await accounts.save(Account()
      ..name = 'Banco'
      ..chargeExpensesNextBusinessDay = true);
    final txId = await txns.save(TransactionModel()
      ..concept = 'Café'
      ..amountCents = 250
      ..accountId = accId
      ..date = DateTime(2026, 6, 1));
    // Un movimiento borrado (tombstone) debe preservarse en el backup.
    final delId = await txns.save(TransactionModel()
      ..concept = 'Borrado'
      ..amountCents = 999
      ..accountId = accId
      ..date = DateTime(2026, 6, 2));
    await txns.delete(delId);

    final original = await isar.transactions.get(txId);
    final originalDeleted = await isar.transactions.get(delId);

    final json = await backup.exportJson();
    await backup.importJson(json); // reimporta sobre la misma BD

    final restored = await isar.transactions.get(txId);
    expect(restored!.uuid, original!.uuid);
    expect(restored.updatedAt, original.updatedAt);
    expect(restored.deletedAt, isNull);
    expect(restored.chargeDate, DateTime(2026, 6, 2));
    expect(
      (await isar.accounts.get(accId))!.chargeExpensesNextBusinessDay,
      isTrue,
    );

    final restoredDeleted = await isar.transactions.get(delId);
    expect(restoredDeleted!.uuid, originalDeleted!.uuid);
    expect(restoredDeleted.deletedAt, isNotNull);
  });

  test('importar NO borra los ajustes locales que no viajan en el backup',
      () async {
    // Estado local del dispositivo: identidad de sync, lector de pagos,
    // credenciales de las copias en la nube. Nada de esto se exporta.
    final settings = SettingsRepository(isar);
    await settings.update((s) {
      s.dataVersion = 42;
      s.syncDeviceId = 'device-abc-123';
      s.syncFixedPin = '123456';
      s.paymentReaderEnabled = true;
      s.notificationAppRules = ['{"package":"com.banco"}'];
      s.backupEnabled = true;
      s.backupProviderConfigs = [
        '{"provider":"nextcloud","password":"secreto"}'
      ];
      // Un ajuste que SÍ se exporta, para confirmar que la importación lo aplica.
      s.hideAmounts = true;
    });

    // Un backup ajeno (otro dispositivo) con hideAmounts en false y sin ninguno
    // de los campos locales.
    final foreign = jsonEncode({
      'version': 2,
      'recurringRules': [],
      'receipts': [],
      'goals': [],
      'categories': [],
      'accounts': <dynamic>[],
      'transactions': <dynamic>[],
      'settings': {'hideAmounts': false, 'themeMode': 'dark'},
    });
    await backup.importJson(foreign);

    final s = await settings.getOrCreate();
    // Los locales sobreviven.
    expect(s.dataVersion, 42);
    expect(s.syncDeviceId, 'device-abc-123');
    expect(s.syncFixedPin, '123456');
    expect(s.paymentReaderEnabled, isTrue);
    expect(s.notificationAppRules, ['{"package":"com.banco"}']);
    expect(s.backupEnabled, isTrue);
    expect(s.backupProviderConfigs,
        ['{"provider":"nextcloud","password":"secreto"}']);
    // Los exportados sí se aplican desde el backup.
    expect(s.hideAmounts, isFalse);
    expect(s.themeMode, 'dark');
  });

  test('un backup v1 sin uuid se importa generando uuids', () async {
    final legacy = jsonEncode({
      'version': 1,
      'recurringRules': [],
      'receipts': [],
      'goals': [],
      'categories': [],
      'accounts': [
        {'id': 1, 'name': 'Banco', 'type': 'bank'}
      ],
      'transactions': [
        {
          'id': 1,
          'type': 'expense',
          'amountCents': 500,
          'concept': 'Legacy',
          'date': DateTime(2026, 6, 1).toIso8601String(),
          'accountId': 1,
        }
      ],
    });

    await backup.importJson(legacy);

    final t = (await isar.transactions.where().findAll()).single;
    expect(t.uuid, isNotEmpty);
    expect(t.deletedAt, isNull);
    final a = (await isar.accounts.where().findAll()).single;
    expect(a.uuid, isNotEmpty);
    expect(a.chargeExpensesNextBusinessDay, isFalse);
    expect(t.chargeDate, isNull);
  });

  test('rechaza copias incompletas sin modificar la base', () async {
    final id = await AccountRepository(isar).save(Account()..name = 'Banco');
    await TransactionRepository(isar).save(TransactionModel()
      ..amountCents = 500
      ..accountId = id);
    Map<String, dynamic> original = jsonDecode(await backup.exportJson());
    for (final dato in [
      '{',
      '{}',
      jsonEncode({...original, 'version': 4}),
      jsonEncode({...original}..remove('goals')),
      jsonEncode({...original, 'accounts': []}),
      jsonEncode({
        ...original,
        'accounts': [...original['accounts'], ...original['accounts']]
      }),
      jsonEncode({
        ...original,
        'accounts': [
          ...original['accounts'],
          {...original['accounts'][0], 'id': 22}
        ]
      }),
      jsonEncode({
        ...original,
        'transactions': [
          {...original['transactions'][0], 'amountCents': 4.5}
        ]
      }),
      jsonEncode({
        ...original,
        'transactions': [
          {...original['transactions'][0], 'date': '2026-02-31'}
        ]
      }),
    ]) {
      await expectLater(backup.importJson(dato), throwsFormatException);
      expect(jsonDecode(await backup.exportJson())..remove('exportedAt'),
          equals({...original}..remove('exportedAt')));
    }
  });
  test(
      'mantiene la cuenta del ticket y la recupera del gasto en copias anteriores',
      () async {
    final a = await AccountRepository(isar).save(Account()..name = 'Banco');
    final t = await TransactionRepository(isar).save(TransactionModel()
      ..amountCents = 1200
      ..accountId = a);
    final r = await ReceiptRepository(isar).save(Receipt()
      ..accountId = a
      ..transactionId = t);
    final datos = jsonDecode(await backup.exportJson());
    expect(datos['receipts'][0]['accountId'], a);
    await backup.importJson(jsonEncode(datos));
    expect((await isar.receipts.get(r))!.accountId, a);
    datos['receipts'][0].remove('accountId');
    await backup.importJson(jsonEncode(datos));
    expect((await isar.receipts.get(r))!.accountId, a);
  });
}
