import 'dart:async';
import 'package:finanzas/core/planning/fechas_civiles.dart';
import 'package:finanzas/data/models/receipt.dart';
import 'package:finanzas/data/models/recurring_rule.dart';
import 'package:finanzas/data/repositories/receipt_repository.dart';
import 'package:finanzas/features/notifications/notification_service.dart';
import 'package:finanzas/features/sync/sync_codec.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'dart:convert';
import 'dart:io';
import 'package:finanzas/data/repositories/transaction_repository.dart';
import 'package:finanzas/features/wear/wear_command_service.dart';
import 'package:finanzas/features/wear/wear_protocol.dart';
import 'package:finanzas/data/models/account.dart';
import 'package:finanzas/data/models/category.dart';
import 'package:finanzas/data/models/enums.dart';
import 'package:finanzas/data/models/transaction.dart';
import 'package:finanzas/data/repositories/account_repository.dart';
import 'package:finanzas/data/repositories/category_repository.dart';
import 'package:finanzas/features/sync/net/lan_sync_server.dart';
import 'package:finanzas/features/sync/net/sync_identity.dart';
import 'package:finanzas/data/repositories/settings_repository.dart';
import 'package:finanzas/features/sync/sync_engine.dart';
import 'package:finanzas/features/web/web_api_client.dart';
import 'package:finanzas/features/web/web_models.dart';
import 'package:isar_community/isar.dart';
import 'package:http/io_client.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/test_isar.dart';

// El binding de Flutter simula HTTP, pero aquí probamos el servidor real.
class _HttpLocal extends HttpOverrides {}

/// La API de datos de la webapp sobre HTTP real: emparejar, listar, crear y
/// borrar movimientos, con token obligatorio.
void main() {
  setUpAll(initTestIsarCore);

  late Isar db;
  late LanSyncServer server;
  late int port;
  late int accountId;

  setUp(() async {
    db = await openTestIsar();
    accountId = await AccountRepository(db).save(Account()..name = 'Banco');
    await CategoryRepository(db).save(Category()
      ..name = 'Comida'
      ..kind = CategoryKind.expense);
    final identity = await ensureIdentity(SettingsRepository(db));
    server = LanSyncServer(
      isar: db,
      engine: SyncEngine(db),
      identity: identity,
      pin: '424242',
    );
    port = await server.start(port: 0);
  });
  tearDown(() async {
    await server.stop();
    await db.close(deleteFromDisk: true);
  });

  WebApiClient client({String? token}) => WebApiClient(
        baseUri: Uri(scheme: 'http', host: '127.0.0.1', port: port),
        token: token,
        client: IOClient(_HttpLocal().createHttpClient(null)),
      );

  test('la búsqueda web usa los mismos nombres que el móvil', () async {
    final c = client();
    addTearDown(c.close);
    await c.pair(pin: '424242', deviceId: 'pc', displayName: 'PC');
    final categoria = (await c.categories()).single.id;
    final id = await c.createTransaction(TransactionDto(
        type: TransactionType.expense,
        amountCents: 300,
        concept: 'Cena',
        date: DateTime(2026, 1, 1),
        accountId: accountId,
        categoryId: categoria));
    for (final consulta in ['cena', 'BANCO', ' Comida ']) {
      final encontrados = await c.transactions(query: consulta);
      expect(encontrados.single.id, id);
    }
    expect(await c.transactions(query: 'otra'), isEmpty);
  });

  test('la revisión web cambia al editar cuentas y tickets en Isar', () async {
    final c = client();
    addTearDown(c.close);
    await expectLater(c.revisionDatos(), throwsA(isA<WebApiException>()));
    await c.pair(pin: '424242', deviceId: 'pc', displayName: 'PC');
    final previa = await c.revisionDatos();
    final cuenta = (await db.accounts.get(accountId))!
      ..initialBalanceCents = 45000;
    await AccountRepository(db).save(cuenta);
    final actual = await c.revisionDatos();
    expect(actual, isNot(previa));
    await ReceiptRepository(db).save(Receipt()
      ..merchant = 'Tienda'
      ..totalCents = 300);
    expect(await c.revisionDatos(), isNot(actual));
  });

  test('las altas, cambios y bajas web o por sync reprograman los avisos',
      () async {
    final mensajero =
        TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
    const canal = MethodChannel('dexterous.com/flutter/local_notifications');
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    final avisos = <int, String>{};
    mensajero.setMockMethodCallHandler(canal, (llamada) async {
      switch (llamada.method) {
        case 'zonedSchedule':
          final args = llamada.arguments as Map;
          avisos[args['id'] as int] = args['title'] as String;
        case 'cancel':
          final args = llamada.arguments as Map;
          avisos.remove(args['id'] as int);
        case 'cancelAll':
          fail('Solo se cancelan los avisos de recurrentes.');
      }
      return true;
    });
    addTearDown(() {
      mensajero.setMockMethodCallHandler(canal, null);
      debugDefaultTargetPlatformOverride = null;
    });
    final servicio = RecurringNotificationService(db);
    final cambios = StreamIterator(servicio.observarCambios());
    addTearDown(cambios.cancel);
    Future<void> esperarCambio() async {
      expect(
          await cambios.moveNext().timeout(const Duration(seconds: 5)), isTrue);
    }

    await esperarCambio();

    final c = client();
    addTearDown(c.close);
    await c.pair(pin: '424242', deviceId: 'pc', displayName: 'PC');
    final fecha = desplazarDias(DateTime.now(), 3);
    RecurringDto regla(String titulo, {bool notificar = true}) => RecurringDto(
        name: titulo,
        type: TransactionType.expense,
        amountCents: 100,
        nextDate: fecha,
        accountId: accountId,
        notifyEnabled: notificar);
    final id = await c.createRecurring(regla('Alta web'));
    await esperarCambio();
    expect(avisos, {id: 'Alta web'});
    await c.updateRecurring(id, regla('Edición web'));
    await esperarCambio();
    expect(avisos, {id: 'Edición web'});

    final cuenta = (await db.accounts.get(accountId))!;
    final recibida = (await db.recurringRules.get(id))!
      ..name = 'Edición sincronizada'
      ..updatedAt = DateTime.now();
    await SyncEngine(db).reconcileAsLinked(
      [const SyncCodec().encodeRecurring(recibida, (_, __) => cuenta.uuid)],
      newWatermark: DateTime.now(),
    );
    await esperarCambio();
    expect(avisos, {id: 'Edición sincronizada'});
    await c.deleteRecurring(id);
    await esperarCambio();
    expect(avisos, isEmpty);
  });

  test(
      'una edición web desactualizada no pisa el móvil aunque coincida la fecha',
      () async {
    final c = client();
    addTearDown(c.close);
    await c.pair(pin: '424242', deviceId: 'pc', displayName: 'PC');
    final original = (await c.accounts()).single;
    expect(original.revision, isNotNull);
    final cuenta = await db.accounts.get(accountId);
    await db
        .writeTxn(() => db.accounts.put(cuenta!..name = 'Cambio sincronizado'));
    final conflicto = throwsA(
        isA<WebApiException>().having((e) => e.statusCode, 'estado', 409));
    await expectLater(
        c.updateAccount(accountId, AccountDto(name: 'Anterior'),
            revision: original.revision),
        conflicto);
    await expectLater(
        c.deleteAccount(accountId, revision: original.revision), conflicto);
    expect((await c.accounts()).single.name, 'Cambio sincronizado');
    await c.updateAccount(accountId, AccountDto(name: 'Revisada'),
        revision: (await c.accounts()).single.revision);
    expect((await c.accounts()).single.name, 'Revisada');
  });

  test(
      'si cambia el último movimiento de un lote web se revierte el lote entero',
      () async {
    final c = client();
    addTearDown(c.close);
    await c.pair(pin: '424242', deviceId: 'pc', displayName: 'PC');
    for (final nombre in ['A', 'B']) {
      await c.createTransaction(TransactionDto(
          type: TransactionType.expense,
          amountCents: 100,
          concept: nombre,
          date: DateTime(2026),
          accountId: accountId));
    }
    final filas = await c.transactions();
    final segunda = await db.transactions.get(filas.last.id!);
    await db.writeTxn(() => db.transactions.put(segunda!..amountCents = 200));
    await expectLater(
        c.batchTransactions('delete', filas.map((f) => f.id!).toList(),
            revisiones: {for (final f in filas) '${f.id}': f.revision!}),
        throwsA(
            isA<WebApiException>().having((e) => e.statusCode, 'estado', 409)));
    expect(await c.transactions(), hasLength(2));
  });

  test('emparejar y operar con la API (listar, crear, borrar)', () async {
    final c = client();
    await c.pair(pin: '424242', deviceId: 'pc', displayName: 'PC');

    final accounts = await c.accounts();
    expect(accounts, hasLength(1));
    expect(accounts.single.name, 'Banco');

    final categories = await c.categories();
    expect(categories.single.name, 'Comida');

    expect(await c.transactions(), isEmpty);

    final id = await c.createTransaction(TransactionDto(
      type: TransactionType.expense,
      amountCents: 1599,
      concept: 'Menú',
      date: DateTime(2026, 6, 1),
      accountId: accountId,
      categoryId: categories.single.id,
    ));

    final list = await c.transactions();
    expect(list, hasLength(1));
    expect(list.single.amountCents, 1599);

    // El movimiento creado por la API pasa por el repo: queda sellado para sync.
    expect((await db.transactions.get(id))!.uuid, isNotEmpty);

    await c.deleteTransaction(id);
    expect(await c.transactions(), isEmpty);
    // Borrado lógico: la fila sigue con tombstone.
    expect((await db.transactions.get(id))!.deletedAt, isNotNull);
    c.close();
  });

  test('CRUD de cuentas y categorías vía API (sellado + soft-delete)',
      () async {
    final c = client();
    await c.pair(pin: '424242', deviceId: 'pc', displayName: 'PC');

    final newAccId = await c
        .createAccount(AccountDto(name: 'Efectivo', type: AccountType.cash));
    expect(await c.accounts(), hasLength(2));
    expect((await db.accounts.get(newAccId))!.uuid, isNotEmpty);

    await c.updateAccount(
        newAccId, AccountDto(name: 'Cash', type: AccountType.cash));
    final updated = (await c.accounts()).firstWhere((a) => a.id == newAccId);
    expect(updated.name, 'Cash');

    await c.deleteAccount(newAccId);
    expect((await db.accounts.get(newAccId))!.deletedAt, isNotNull);

    final catId = await c
        .createCategory(CategoryDto(name: 'Ropa', kind: CategoryKind.expense));
    expect((await c.categories()).any((x) => x.id == catId), isTrue);
    await c.deleteCategory(catId);
    expect((await c.categories()).any((x) => x.id == catId), isFalse);
    c.close();
  });

  test('Una cuota web ajusta el saldo del objetivo y conserva el total',
      () async {
    final c = client();
    addTearDown(c.close);
    await c.pair(pin: '424242', deviceId: 'pc', displayName: 'PC');
    await c.createGoal(GoalDto(
        name: 'Viaje',
        targetCents: 5000,
        currentCents: 4000,
        createAccount: true));
    final meta = (await c.goals()).single;
    final destino = (await c.accounts())
        .singleWhere((a) => a.uuid == meta.savingsAccountUuid);
    await c.createRecurring(RecurringDto(
        name: 'Ahorro',
        accountId: accountId,
        type: TransactionType.transfer,
        amountCents: 2000,
        destinationUuid: destino.uuid,
        nextDate: DateTime.now().subtract(const Duration(days: 1))));
    expect((await c.goals()).single.currentCents, 5000);
    final movimiento = (await c.transactions()).single;
    expect(movimiento.toAccountId, destino.id);
    expect(movimiento.amountCents, 1000);
    expect((await c.recurring()).single.active, isFalse);
    expect(
        (await c.accounts()).fold<int>(0, (s, a) => s + a.balanceCents), 4000);
  });

  test('recurrentes, objetivos y ajustes vía API', () async {
    final c = client();
    await c.pair(pin: '424242', deviceId: 'pc', displayName: 'PC');

    final rid = await c.createRecurring(RecurringDto(
      name: 'Alquiler',
      amountCents: 50000,
      nextDate: DateTime(2030, 1, 1),
      accountId: accountId,
    ));
    expect((await c.recurring()).single.name, 'Alquiler');
    await c.deleteRecurring(rid);
    expect(await c.recurring(), isEmpty);

    final gid = await c.createGoal(GoalDto(name: 'Viaje', targetCents: 100000));
    expect((await c.goals()).single.name, 'Viaje');
    await c.deleteGoal(gid);
    expect(await c.goals(), isEmpty);

    final before = await c.getSettings();
    final after = await c.putSettings({'hideAmounts': !before.hideAmounts});
    expect(after.hideAmounts, !before.hideAmounts);
    c.close();
  });

  test('acciones masivas de movimientos', () async {
    final c = client();
    await c.pair(pin: '424242', deviceId: 'pc', displayName: 'PC');
    final catId = (await c.categories()).single.id;

    final id1 = await c.createTransaction(TransactionDto(
      type: TransactionType.expense,
      amountCents: 100,
      concept: 'a',
      date: DateTime(2026, 6, 1),
      accountId: accountId,
    ));
    final id2 = await c.createTransaction(TransactionDto(
      type: TransactionType.expense,
      amountCents: 200,
      concept: 'b',
      date: DateTime(2026, 6, 2),
      accountId: accountId,
    ));

    await c.batchTransactions('setCategory', [id1, id2], categoryId: catId);
    expect(
        (await c.transactions()).every((t) => t.categoryId == catId), isTrue);

    await c.batchTransactions('delete', [id1, id2]);
    expect(await c.transactions(), isEmpty);
    c.close();
  });

  test('filtro de movimientos por tipo, importe y orden', () async {
    final c = client();
    await c.pair(pin: '424242', deviceId: 'pc', displayName: 'PC');

    await c.createTransaction(TransactionDto(
        type: TransactionType.expense,
        amountCents: 100,
        concept: 'barato',
        date: DateTime(2026, 6, 1),
        accountId: accountId));
    await c.createTransaction(TransactionDto(
        type: TransactionType.expense,
        amountCents: 900,
        concept: 'caro',
        date: DateTime(2026, 6, 2),
        accountId: accountId));
    await c.createTransaction(TransactionDto(
        type: TransactionType.income,
        amountCents: 5000,
        concept: 'nómina',
        date: DateTime(2026, 6, 3),
        accountId: accountId));

    final soloGastos = await c.transactions(types: {TransactionType.expense});
    expect(soloGastos, hasLength(2));

    final caros = await c.transactions(minCents: 500);
    expect(caros.map((t) => t.concept), containsAll(['caro', 'nómina']));

    final asc = await c.transactions(sort: WebTxSort.amountAsc);
    expect(asc.first.amountCents, 100);
    c.close();
  });

  test('la API rechaza peticiones sin token válido', () async {
    final c = client(token: 'malo');
    expect(
      () => c.accounts(),
      throwsA(isA<WebApiException>()
          .having((e) => e.statusCode, 'statusCode', 401)),
    );
    c.close();
  });

  test('la web ve la pausa y exige confirmar la fecha', () async {
    final c = client();
    addTearDown(c.close);
    await c.pair(pin: '424242', deviceId: 'pc', displayName: 'PC');
    final fecha = DateTime(2040, 1, 1);
    RecurringDto regla(bool confirmar) => RecurringDto(
        name: 'Luz',
        amountCents: 3000,
        nextDate: fecha,
        accountId: accountId,
        fechaRevisada: confirmar);
    await c.createRecurring(regla(false));
    await AccountRepository(db).archive(accountId);
    final pausa = (await c.recurring()).single;
    expect(pausa.motivoPausa, contains('archivada'));
    await AccountRepository(db).archive(accountId, archived: false);
    await expectLater(
        c.updateRecurring(pausa.id, regla(false), revision: pausa.revision),
        throwsA(isA<Exception>()));
    await c.updateRecurring(pausa.id, regla(true), revision: pausa.revision);
    expect((await c.recurring()).single.active, isTrue);
  });

  test(
      'historial común móvil, web y Wear conserva el cobro y revierte lotes circulares',
      () async {
    final c = client();
    addTearDown(c.close);
    await c.pair(pin: '424242', deviceId: 'pc', displayName: 'PC');
    final cuentas = AccountRepository(db);
    final repo = TransactionRepository(db);
    final banco = (await cuentas.getById(accountId))!;
    final destino = await cuentas.save(Account()..name = 'Destino');
    final fecha = DateTime(2026, 1, 31, 17, 45);
    final id = await repo.save(TransactionModel()
      ..amountCents = 2345
      ..accountId = accountId
      ..date = fecha
      ..concept = 'Tienda');
    final transferencia = await c.createTransaction(TransactionDto(
        type: TransactionType.transfer,
        accountId: accountId,
        toAccountId: destino,
        amountCents: 3000,
        date: fecha,
        concept: 'Traspaso'));
    final filas = await c.transactions();
    final revisiones = {for (final f in filas) '${f.id}': f.revision!};
    await expectLater(
        c.batchTransactions('setAccount', [id, transferencia],
            accountId: destino, revisiones: revisiones),
        throwsA(isA<WebApiException>()
            .having((e) => e.statusCode, 'estado', 409)
            .having((e) => jsonDecode(e.body)['ids'], 'filas', [
          transferencia
        ]).having((e) => e.toString(), 'motivo', contains('distintos'))));
    expect((await repo.getById(id))!.accountId, accountId);
    expect(await cuentas.balanceCents(destino), 3000);
    expect(await cuentas.balanceCents(accountId), -5345);
    banco.chargeExpensesNextBusinessDay = true;
    await cuentas.save(banco);
    await c.batchTransactions('setAccount', [id],
        accountId: accountId, revisiones: revisiones);
    final previo = (await repo.getById(id))!;
    expect(previo.chargeDate, isNull);
    final wear = WearCommandService(db);
    final comando = jsonEncode({
      'version': 1,
      'op': 'update',
      'commandId': 'cambio',
      'baseUpdatedAt': previo.updatedAt.toUtc().toIso8601String(),
      'transaction': {
        'uuid': previo.uuid,
        'type': 'expense',
        'concept': 'Tienda nueva',
        'date': DateTime(2026, 1, 31).toUtc().toIso8601String(),
        'amountCents': 2345,
        'accountUuid': banco.uuid
      }
    });
    for (final resultado
        in await wear.processEncodedCommands([comando, comando])) {
      expect(resultado.status, WearResultStatus.applied);
    }
    final despues = (await c.transactions()).singleWhere((t) => t.id == id);
    expect(despues.concept, 'Tienda nueva');
    expect(despues.date, fecha);
    expect(despues.chargeDate, isNull);
    final snapshot = await wear.buildSnapshot();
    final fila = (snapshot['transactions'] as List)
        .singleWhere((t) => t['uuid'] == previo.uuid);
    expect(DateTime.parse(fila['date'] as String).toLocal(), fecha);
    expect(fila['chargeDate'], isNull);
    expect(await cuentas.balanceCents(accountId), -5345);
  });
}
