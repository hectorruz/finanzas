import 'dart:convert';

import 'package:finanzas/data/models/account.dart';
import 'package:finanzas/data/models/app_settings.dart';
import 'package:finanzas/data/models/category.dart';
import 'package:finanzas/data/models/enums.dart';
import 'package:finanzas/data/repositories/account_repository.dart';
import 'package:finanzas/data/repositories/category_repository.dart';
import 'package:finanzas/data/repositories/transaction_repository.dart';
import 'package:finanzas/features/wear/wear_command_service.dart';
import 'package:finanzas/features/wear/wear_protocol.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';

import 'support/test_isar.dart';

void main() {
  setUpAll(initTestIsarCore);

  late Isar db;
  late WearCommandService service;
  late Account origin;
  late Account destination;
  late Category expenseCategory;
  late Category incomeCategory;

  setUp(() async {
    db = await openTestIsar();
    service = WearCommandService(db);

    origin = Account()
      ..name = 'Banco'
      ..currency = 'EUR'
      ..sortOrder = 0;
    destination = Account()
      ..name = 'Efectivo'
      ..currency = 'EUR'
      ..sortOrder = 1;
    await AccountRepository(db).save(origin);
    await AccountRepository(db).save(destination);

    expenseCategory = Category()
      ..name = 'Compra'
      ..kind = CategoryKind.expense;
    incomeCategory = Category()
      ..name = 'Nómina'
      ..kind = CategoryKind.income;
    await CategoryRepository(db).save(expenseCategory);
    await CategoryRepository(db).save(incomeCategory);
  });

  tearDown(() => db.close(deleteFromDisk: true));

  Map<String, dynamic> transaction({
    required String uuid,
    String type = 'expense',
    int amountCents = 1234,
    String concept = 'Prueba',
    String? accountUuid,
    String? toAccountUuid,
    String? categoryUuid,
    DateTime? date,
    String note = '',
  }) =>
      {
        'uuid': uuid,
        'type': type,
        'amountCents': amountCents,
        'concept': concept,
        'date': (date ?? DateTime.utc(2026, 7, 29)).toIso8601String(),
        'note': note,
        'accountUuid': accountUuid ?? origin.uuid,
        'toAccountUuid': toAccountUuid,
        'categoryUuid': categoryUuid,
      };

  String command({
    required String id,
    required String op,
    required Map<String, dynamic> transaction,
    DateTime? baseUpdatedAt,
  }) =>
      jsonEncode({
        'version': 1,
        'commandId': id,
        'op': op,
        'transaction': transaction,
        if (baseUpdatedAt != null)
          'baseUpdatedAt': baseUpdatedAt.toIso8601String(),
      });

  test('crea gasto, ingreso y transferencia usando referencias UUID', () async {
    final results = await service.processEncodedCommands([
      command(
        id: 'c1',
        op: 'create',
        transaction: transaction(
          uuid: 'tx-expense',
          categoryUuid: expenseCategory.uuid,
        ),
      ),
      command(
        id: 'c2',
        op: 'create',
        transaction: transaction(
          uuid: 'tx-income',
          type: 'income',
          categoryUuid: incomeCategory.uuid,
        ),
      ),
      command(
        id: 'c3',
        op: 'create',
        transaction: transaction(
          uuid: 'tx-transfer',
          type: 'transfer',
          toAccountUuid: destination.uuid,
        ),
      ),
    ]);

    expect(
      results.map((result) => result.status),
      everyElement(WearResultStatus.applied),
    );
    final transactions =
        await TransactionRepository(db).query(const TransactionFilter());
    expect(transactions, hasLength(3));
    expect(
      transactions.singleWhere((t) => t.uuid == 'tx-transfer').toAccountId,
      destination.id,
    );
  });

  test('reintentar la misma alta no duplica el movimiento', () async {
    final encoded = command(
      id: 'create-once',
      op: 'create',
      transaction: transaction(uuid: 'stable-uuid'),
    );
    expect(
      (await service.processEncodedCommands([encoded])).single.status,
      WearResultStatus.applied,
    );
    expect(
      (await service.processEncodedCommands([encoded])).single.status,
      WearResultStatus.applied,
    );
    expect(
      await TransactionRepository(db).query(const TransactionFilter()),
      hasLength(1),
    );
  });

  test('edita todos los campos y el reintento es idempotente', () async {
    await service.processEncodedCommands([
      command(
        id: 'create',
        op: 'create',
        transaction: transaction(uuid: 'editable'),
      ),
    ]);
    final before = await TransactionRepository(db).getByUuid('editable');
    final desired = transaction(
      uuid: 'editable',
      type: 'income',
      amountCents: 9999,
      concept: 'Editado',
      categoryUuid: incomeCategory.uuid,
      date: DateTime.utc(2026, 8, 1),
      note: 'Desde el reloj',
    );
    final update = command(
      id: 'update',
      op: 'update',
      transaction: desired,
      baseUpdatedAt: before!.updatedAt,
    );

    expect(
      (await service.processEncodedCommands([update])).single.status,
      WearResultStatus.applied,
    );
    expect(
      (await service.processEncodedCommands([update])).single.status,
      WearResultStatus.applied,
      reason: 'el payload ya coincide aunque updatedAt haya cambiado',
    );

    final after = await TransactionRepository(db).getByUuid('editable');
    expect(after!.type, TransactionType.income);
    expect(after.amountCents, 9999);
    expect(after.concept, 'Editado');
    expect(after.note, 'Desde el reloj');
    expect(after.categoryId, incomeCategory.id);
  });

  test('rechaza editar y borrar sobre una versión obsoleta', () async {
    await service.processEncodedCommands([
      command(
        id: 'create',
        op: 'create',
        transaction: transaction(uuid: 'conflict'),
      ),
    ]);
    final stale = DateTime.utc(2020);
    final edit = await service.processEncodedCommands([
      command(
        id: 'stale-edit',
        op: 'update',
        transaction: transaction(uuid: 'conflict', concept: 'Pisaría el móvil'),
        baseUpdatedAt: stale,
      ),
    ]);
    final delete = await service.processEncodedCommands([
      command(
        id: 'stale-delete',
        op: 'delete',
        transaction: transaction(uuid: 'conflict'),
        baseUpdatedAt: stale,
      ),
    ]);

    expect(edit.single.status, WearResultStatus.conflict);
    expect(delete.single.status, WearResultStatus.conflict);
    expect(
      (await TransactionRepository(db).getByUuid('conflict'))!.deletedAt,
      isNull,
    );
  });

  test('borra con tombstone y reconoce el reintento', () async {
    await service.processEncodedCommands([
      command(
        id: 'create',
        op: 'create',
        transaction: transaction(uuid: 'deletable'),
      ),
    ]);
    final before = await TransactionRepository(db).getByUuid('deletable');
    final encoded = command(
      id: 'delete',
      op: 'delete',
      transaction: transaction(uuid: 'deletable'),
      baseUpdatedAt: before!.updatedAt,
    );

    expect(
      (await service.processEncodedCommands([encoded])).single.status,
      WearResultStatus.applied,
    );
    expect(
      (await service.processEncodedCommands([encoded])).single.status,
      WearResultStatus.applied,
    );
    expect(
      (await TransactionRepository(db).getByUuid('deletable'))!.deletedAt,
      isNotNull,
    );
  });

  test('valida importe, cuentas y tipo de categoría', () async {
    final invalid = await service.processEncodedCommands([
      command(
        id: 'amount',
        op: 'create',
        transaction: transaction(uuid: 'bad-amount', amountCents: 0),
      ),
      command(
        id: 'same-account',
        op: 'create',
        transaction: transaction(
          uuid: 'bad-transfer',
          type: 'transfer',
          toAccountUuid: origin.uuid,
        ),
      ),
      command(
        id: 'category',
        op: 'create',
        transaction: transaction(
          uuid: 'bad-category',
          categoryUuid: incomeCategory.uuid,
        ),
      ),
    ]);

    expect(
      invalid.map((result) => result.status),
      everyElement(WearResultStatus.invalid),
    );
    expect(
      await TransactionRepository(db).query(const TransactionFilter()),
      isEmpty,
    );
  });

  test('snapshot contiene catálogos por UUID y solo los 20 más recientes',
      () async {
    await db.writeTxn(
      () => db.settings.put(
        AppSettings()
          ..id = 0
          ..seedColorValue = 0xFF6750A4
          ..dynamicColor = false
          ..amoled = true
          ..themeMode = 'dark',
      ),
    );
    for (var i = 0; i < 22; i++) {
      await service.processEncodedCommands([
        command(
          id: 'cmd-$i',
          op: 'create',
          transaction: transaction(
            uuid: 'tx-$i',
            concept: 'Movimiento $i',
            date: DateTime.utc(2026, 7, i + 1),
          ),
        ),
      ]);
    }

    final snapshot = await service.buildSnapshot();
    expect(snapshot['version'], 1);
    expect(snapshot['accounts'], hasLength(2));
    expect(snapshot['categories'], hasLength(2));
    expect(snapshot['appearance'], {
      'seedColorValue': 0xFF6750A4,
      'dynamicColor': false,
      'amoled': true,
      'themeMode': 'dark',
    });
    final transactions = snapshot['transactions'] as List<dynamic>;
    expect(transactions, hasLength(20));
    expect((transactions.first as Map)['uuid'], 'tx-21');
    expect((transactions.last as Map)['uuid'], 'tx-2');
    expect((transactions.first as Map)['accountUuid'], origin.uuid);
  });
}
