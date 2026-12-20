import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:finanzas/core/db/migration_service.dart';
import 'package:finanzas/data/models/sync_peer.dart';
import 'package:finanzas/features/web/web_models.dart';
import 'package:finanzas/features/web/web_api_client.dart';
import 'package:finanzas/features/wear/wear_command_service.dart';
import 'package:finanzas/data/models/account.dart';
import 'package:finanzas/data/backup_service.dart';
import 'package:finanzas/data/models/merchant_rule.dart';
import 'package:finanzas/data/models/app_settings.dart';
import 'package:finanzas/data/models/category.dart';
import 'package:finanzas/data/models/transaction.dart';
import 'package:finanzas/data/report_config.dart';
import 'package:finanzas/data/repositories/account_repository.dart';
import 'package:finanzas/data/repositories/category_repository.dart';
import 'package:finanzas/data/repositories/settings_repository.dart';
import 'package:finanzas/data/repositories/transaction_repository.dart';
import 'package:finanzas/features/payments/card_account_rule.dart';
import 'package:finanzas/features/payments/notification_parser.dart';
import 'package:finanzas/features/sync/model/sync_decisions.dart';
import 'package:finanzas/features/sync/net/lan_sync_client.dart';
import 'package:finanzas/features/sync/net/lan_sync_server.dart';
import 'package:finanzas/features/sync/net/sync_identity.dart';
import 'package:finanzas/features/sync/net/sync_protocol.dart';
import 'package:finanzas/features/sync/sync_engine.dart';
import 'package:finanzas/features/sync/sync_service.dart';
import 'package:isar_community/isar.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/test_isar.dart';

/// Sync completo sobre HTTP real en loopback: emparejar → enviar changelog →
/// revisar/confirmar en el admin → reconciliar en el vinculado. Sin dispositivo.
void main() {
  setUpAll(initTestIsarCore);

  final epoch = DateTime.fromMillisecondsSinceEpoch(0);

  late Isar adminDb;
  late Isar linkedDb;
  late SyncEngine adminEngine;
  late SyncEngine linkedEngine;
  late LanSyncServer server;
  late int port;

  setUp(() async {
    adminDb = await openTestIsar();
    linkedDb = await openTestIsar();
    adminEngine = SyncEngine(adminDb);
    linkedEngine = SyncEngine(linkedDb);
    final identity = await ensureIdentity(SettingsRepository(adminDb));
    server = LanSyncServer(
      isar: adminDb,
      engine: adminEngine,
      identity: identity,
      pin: '123456',
    );
    port = await server.start(port: 0); // puerto efímero
  });
  tearDown(() async {
    await server.stop();
    await adminDb.close(deleteFromDisk: true);
    await linkedDb.close(deleteFromDisk: true);
  });

  Future<Map<String, dynamic>> snapshot(SyncEngine e) async {
    final changes = await e.buildChangelog(epoch);
    return {
      for (final c in changes) c.uuid: {'deleted': c.isDeleted, 'data': c.data}
    };
  }

  test('ambos móviles eligen, conservan lo excluido y recuperan cambios',
      () async {
    final principal = SettingsRepository(adminDb);
    final local = SettingsRepository(linkedDb);
    final linked = LinkedSyncService(linkedDb, linkedEngine, local);
    await linked.pair(host: '127.0.0.1', port: port, pin: '123456');
    Future<SyncOutcome> sincronizar() =>
        linked.sync(host: '127.0.0.1', port: port);
    await principal.update((s) => s
      ..syncExclusions = ['category', 'hideAmounts']
      ..hideAmounts = true
      ..amoled = true
      ..backupHour = 15
      ..reportConfig =
          const ReportConfig(showPercentages: false, balance: true).encode());
    await local.update((s) => s
      ..syncExclusions = ['account', 'backupHour', 'report.balance']
      ..backupHour = 8
      ..hideAmounts = false
      ..reportConfig =
          const ReportConfig(showPercentages: true, balance: false).encode());
    await AccountRepository(adminDb).save(Account()..name = 'Banco');
    await CategoryRepository(linkedDb).save(Category()..name = 'Café');
    await sincronizar();
    await sincronizar();
    expect(await linkedDb.accounts.count(), 0);
    expect(await adminDb.categories.count(), 0);
    final ajustes = await local.getOrCreate();
    expect(ajustes.amoled, isTrue);
    expect(ajustes.backupHour, 8);
    expect(ajustes.hideAmounts, isFalse);
    expect(ReportConfig.decode(ajustes.reportConfig).balance, isFalse);
    expect(ReportConfig.decode(ajustes.reportConfig).showPercentages, isFalse);
    expect(server.debugSessions.last.settings, isNot(contains('backupHour')));
    expect(server.debugSessions.last.settings, isNot(contains('hideAmounts')));
    await principal.update((s) => s.syncExclusions = []);
    await local.update((s) => s.syncExclusions = []);
    await sincronizar();
    expect(await linkedDb.accounts.count(), 1);
    expect(await adminDb.categories.count(), 1);
    expect((await local.getOrCreate()).backupHour, 15);
    expect((await sincronizar()).applied, 0);
  });

  test('borrar y emparejar no borra si faltan datos en la selección', () async {
    await SettingsRepository(adminDb)
        .update((s) => s.syncExclusions = ['goal']);
    final linked =
        LinkedSyncService(linkedDb, linkedEngine, SettingsRepository(linkedDb));
    var borrado = false;
    await expectLater(
        linked.pair(
            host: '127.0.0.1',
            port: port,
            pin: '123456',
            confirmar: (_, descarga) async {
              borrado = true;
              return true;
            }),
        throwsA(isA<LanSyncException>()));
    expect(borrado, isFalse);
  });

  test('al volver a emparejar en limpio descarga también los datos antiguos',
      () async {
    final linked =
        LinkedSyncService(linkedDb, linkedEngine, SettingsRepository(linkedDb));
    await AccountRepository(adminDb).save(Account()..name = 'Banco');
    await linked.pair(host: '127.0.0.1', port: port, pin: '123456');
    await linked.sync(host: '127.0.0.1', port: port);
    await linked.pair(
        host: '127.0.0.1',
        port: port,
        pin: '123456',
        confirmar: (_, descarga) async => true);
    expect(await linkedDb.accounts.count(), 1);
    await linked.sync(host: '127.0.0.1', port: port);
    expect(await linkedDb.accounts.count(), 1);
  });

  test('altas sin conflicto convergen solas, sin revisión', () async {
    // El vinculado tiene datos.
    final accId =
        await AccountRepository(linkedDb).save(Account()..name = 'Banco');
    await TransactionRepository(linkedDb).save(TransactionModel()
      ..concept = 'Café'
      ..amountCents = 250
      ..accountId = accId
      ..date = DateTime(2026, 6, 1));

    final linked =
        LinkedSyncService(linkedDb, linkedEngine, SettingsRepository(linkedDb));

    // Emparejar con PIN.
    final adminName =
        await linked.pair(host: '127.0.0.1', port: port, pin: '123456');
    expect(adminName, isNotEmpty);

    // Solo altas (sin conflicto): se aplican solas, sin que el admin revise nada.
    final outcome = await linked.sync(
      host: '127.0.0.1',
      port: port,
      pollInterval: const Duration(milliseconds: 20),
    );
    expect(outcome.rejected, isFalse);
    expect(outcome.applied, greaterThan(0));

    expect(await snapshot(adminEngine), await snapshot(linkedEngine));
    expect(await adminDb.accounts.where().count(), 1);
    // No debe haber quedado ninguna sesión pendiente de revisión.
    expect(
        server.debugSessions
            .every((s) => s.status != SyncSessionStatus.pending),
        isTrue);
  });

  test('un conflicto real abre revisión y no se aplica sin decisión', () async {
    final linked =
        LinkedSyncService(linkedDb, linkedEngine, SettingsRepository(linkedDb));
    await linked.pair(host: '127.0.0.1', port: port, pin: '123456');

    // 1) El vinculado crea una cuenta y la sincroniza: ahora ambos la tienen
    //    (mismo uuid). Al no haber conflicto, converge sola.
    final accId =
        await AccountRepository(linkedDb).save(Account()..name = 'Común');
    await linked.sync(
        host: '127.0.0.1',
        port: port,
        pollInterval: const Duration(milliseconds: 20));
    expect(await adminDb.accounts.where().count(), 1);

    // Aseguramos que las siguientes ediciones caen tras el watermark.
    await Future<void>.delayed(const Duration(milliseconds: 10));

    // 2) Ambos editan la MISMA cuenta tras el watermark → conflicto real.
    final adminAcc = await adminDb.accounts.where().findFirst();
    await AccountRepository(adminDb).save(adminAcc!..name = 'Admin');
    await AccountRepository(linkedDb)
        .save((await linkedDb.accounts.get(accId))!..name = 'Vinculado');

    // 3) El vinculado sincroniza; el admin debe abrir una revisión pendiente.
    final syncFuture = linked.sync(
        host: '127.0.0.1',
        port: port,
        pollInterval: const Duration(milliseconds: 20));

    ReviewSession? pending;
    while (pending == null) {
      final open = server.debugSessions
          .where((s) => s.status == SyncSessionStatus.pending)
          .toList();
      pending = open.isEmpty ? null : open.first;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(pending.plan.conflicts, hasLength(1));
    expect(pending.plan.additions, isEmpty);

    // El admin resuelve a favor del vinculado; entonces converge.
    await server.finalizeSession(
      pending.id,
      SyncDecisions(conflictChoices: {
        pending.plan.conflicts.first.uuid: ConflictChoice.keepRemote,
      }),
    );
    final outcome = await syncFuture;
    expect(outcome.rejected, isFalse);
    expect(await snapshot(adminEngine), await snapshot(linkedEngine));
    final acc = await adminDb.accounts.where().findFirst();
    expect(acc!.name, 'Vinculado');
  });

  test(
      'un pull vacío del vinculado trae los cambios propios del admin '
      '(bidireccional, sin que nadie confirme nada)', () async {
    final linked =
        LinkedSyncService(linkedDb, linkedEngine, SettingsRepository(linkedDb));
    await linked.pair(host: '127.0.0.1', port: port, pin: '123456');

    // El admin tiene cambios propios que el vinculado aún no vio.
    final accId =
        await AccountRepository(adminDb).save(Account()..name = 'Efectivo');
    await TransactionRepository(adminDb).save(TransactionModel()
      ..concept = 'Cena'
      ..amountCents = 1500
      ..accountId = accId
      ..date = DateTime(2026, 6, 2));

    // El vinculado no tiene nada propio que enviar: solo quiere ponerse al día.
    final outcome = await linked.sync(host: '127.0.0.1', port: port);

    expect(outcome.rejected, isFalse);
    expect(outcome.applied, greaterThan(0));
    expect(await linkedDb.accounts.where().count(), 1);
    expect(await linkedDb.transactions.where().count(), 1);
    // No debe haber quedado ninguna sesión pendiente de revisión en el admin.
    expect(
        server.debugSessions
            .every((s) => s.status != SyncSessionStatus.pending),
        isTrue);
  });

  test('rechaza el emparejamiento con PIN incorrecto', () async {
    final linked =
        LinkedSyncService(linkedDb, linkedEngine, SettingsRepository(linkedDb));
    expect(
      () => linked.pair(host: '127.0.0.1', port: port, pin: '000000'),
      throwsA(isA<LanSyncException>()
          .having((e) => e.statusCode, 'statusCode', 403)),
    );
  });

  test('el vinculado adopta subtotales, informes y pagos con ids locales',
      () async {
    final principal = SettingsRepository(adminDb);
    final destino = SettingsRepository(linkedDb);
    final cuenta =
        await AccountRepository(adminDb).save(Account()..name = 'Banco');
    final categoria =
        await CategoryRepository(adminDb).save(Category()..name = 'Compras');
    // Ocupan los ids del principal con filas distintas en la BD del vinculado.
    await AccountRepository(linkedDb).save(Account()..name = 'Efectivo');
    await CategoryRepository(linkedDb).save(Category()..name = 'Otros');
    final regla =
        const NotificationRule(package: 'com.banco.app', label: 'Banco')
            .encode();
    final ancla = DateTime(2026, 1, 1, 3);
    await principal.update((s) => s
      ..themeMode = 'light'
      ..hideAmounts = true
      ..amoled = false
      ..appLockEnabled = true
      ..syncIsAdmin = true
      ..syncFixedPin = '246810'
      ..webDashboardCards = ['saldo']
      ..totalBalanceAccountIds = [cuenta]
      ..accountsCardIds = [cuenta]
      ..balanceSubtotals = [
        BalanceSubtotal(name: 'Ahorro', accountIds: [cuenta]).encode()
      ]
      ..reportConfig = ReportConfig(
        accountIds: [cuenta],
        categoryIds: [categoria],
        pieChart: true,
      ).encode()
      ..paymentReaderEnabled = true
      ..paymentDefaultAccountId = cuenta
      ..notificationAppRules = [regla]
      ..cardAccountRules = [
        CardAccountRule(card: '••1234', accountId: cuenta).encode()
      ]
      ..paymentProcessedHashes = ['principal']
      ..syncReminderEnabled = true
      ..syncReminderWeekdays = [DateTime.monday]
      ..backupEnabled = true
      ..backupProvider = 'googleDrive'
      ..backupHour = 7
      ..backupMinute = 30
      ..backupProviderConfigs = ['destino del principal']);
    await destino.update((s) => s
      ..themeMode = 'dark'
      ..syncDeviceName = 'Mi vinculado'
      ..paymentProcessedHashes = ['vinculado']
      ..backupAnchorAt = ancla
      ..backupProviderConfigs = ['destino propio']);
    final actualizacionesLector = <bool>[];
    final linked = LinkedSyncService(
      linkedDb,
      linkedEngine,
      destino,
      actualizarLector: (repo) async {
        actualizacionesLector
            .add((await repo.getOrCreate()).paymentReaderEnabled);
      },
    );
    await linked.pair(host: '127.0.0.1', port: port, pin: '123456');

    final primerSync = await linked.sync(host: '127.0.0.1', port: port);
    expect(primerSync.ajustesRecibidos, isTrue);
    final cuentaLocal =
        (await linkedDb.accounts.filter().nameEqualTo('Banco').findFirst())!.id;
    final categoriaLocal =
        (await linkedDb.categories.filter().nameEqualTo('Compras').findFirst())!
            .id;
    expect(cuentaLocal, isNot(cuenta));
    expect(categoriaLocal, isNot(categoria));
    final ajustes = await destino.getOrCreate();
    expect(ajustes.themeMode, 'dark');
    expect(ajustes.amoled, isFalse);
    expect(ajustes.hideAmounts, isTrue);
    expect(ajustes.webDashboardCards, ['saldo']);
    expect(ajustes.appLockEnabled, isFalse);
    expect(ajustes.syncDeviceName, 'Mi vinculado');
    expect(ajustes.syncIsAdmin, isFalse);
    expect(ajustes.syncFixedPin, isEmpty);
    expect(ajustes.totalBalanceAccountIds, [cuentaLocal]);
    expect(ajustes.accountsCardIds, [cuentaLocal]);
    expect(ajustes.subtotals.single.name, 'Ahorro');
    expect(ajustes.subtotals.single.accountIds, [cuentaLocal]);
    final informe = ReportConfig.decode(ajustes.reportConfig);
    expect(informe.accountIds, [cuentaLocal]);
    expect(informe.categoryIds, [categoriaLocal]);
    expect(informe.pieChart, isTrue);
    expect(ajustes.paymentDefaultAccountId, cuentaLocal);
    expect(ajustes.notificationAppRules, [regla]);
    expect(
        CardAccountRule.tryDecode(ajustes.cardAccountRules.single)?.accountId,
        cuentaLocal);
    expect(ajustes.paymentProcessedHashes, ['vinculado']);
    expect(ajustes.syncReminderEnabled, isTrue);
    expect(ajustes.syncReminderWeekdays, [DateTime.monday]);
    expect(ajustes.backupEnabled, isTrue);
    expect(ajustes.backupProvider, 'googleDrive');
    expect(ajustes.backupProviderConfigs, ['destino propio']);
    expect(ajustes.backupAnchorAt, DateTime(2026, 1, 1, 7, 30));
    expect((await principal.getOrCreate()).themeMode, 'light');

    await principal.update((s) => s
      ..balanceSubtotals = []
      ..paymentReaderEnabled = false
      ..paymentDefaultAccountId = 0
      ..notificationAppRules = []
      ..cardAccountRules = []);
    final segundoSync = await linked.sync(host: '127.0.0.1', port: port);
    expect(segundoSync.applied, 0);
    expect(segundoSync.ajustesRecibidos, isTrue);
    final actualizados = await destino.getOrCreate();
    expect(actualizados.balanceSubtotals, isEmpty);
    expect(actualizados.notificationAppRules, isEmpty);
    expect(actualizados.cardAccountRules, isEmpty);
    expect(actualizados.paymentDefaultAccountId, 0);
    expect(actualizacionesLector, [true, false]);
  });

  test('rechaza peticiones de sync sin token válido', () async {
    final client = LanSyncClient(host: '127.0.0.1', port: port, token: 'malo');
    expect(
      () => client.enviar({'deviceId': 'x', 'changes': []}),
      throwsA(isA<LanSyncException>()
          .having((e) => e.statusCode, 'statusCode', 401)),
    );
    client.close();
  });

  test('adopción sustituye solo tras confirmar y permite recuperar lo anterior',
      () async {
    final vinculado =
        LinkedSyncService(linkedDb, linkedEngine, SettingsRepository(linkedDb));
    await AccountRepository(adminDb).save(Account()..name = 'Principal');
    await AccountRepository(linkedDb).save(Account()..name = 'Local');
    await linkedDb.writeTxn(
        () => linkedDb.merchantRules.put(MerchantRule()..merchant = 'pan'));
    await vinculado.pair(
        host: '127.0.0.1',
        port: port,
        pin: '123456',
        confirmar: (antes, d) async {
          expect(antes.datos.cuentas.single.name, 'Local');
          expect(d.recuentos['accounts'], 1);
          expect((await linkedDb.accounts.where().findFirst())!.name, 'Local');
          return true;
        });
    expect(
        (await linkedDb.accounts.where().findAll()).single.name, 'Principal');
    expect(await adminDb.accounts.count(), 1);
    expect(await linkedDb.merchantRules.count(), 0);
    final servicio = BackupService(linkedDb);
    await servicio.restaurar((await servicio.recuperar())!);
    expect((await linkedDb.accounts.where().findAll()).single.name, 'Local');
    expect(await linkedDb.merchantRules.count(), 1);
  });

  for (final motivo in [
    'cancelar',
    'desconectar',
    'editar principal',
    'editar vinculado'
  ]) {
    test('conserva los datos al $motivo durante el emparejamiento', () async {
      final vinculado = LinkedSyncService(
          linkedDb, linkedEngine, SettingsRepository(linkedDb));
      await AccountRepository(linkedDb).save(Account()..name = 'Conservar');
      await expectLater(
          vinculado.pair(
              host: '127.0.0.1',
              port: port,
              pin: '123456',
              confirmar: (antes, d) async {
                if (motivo == 'cancelar') return false;
                if (motivo == 'desconectar') await server.stop();
                if (motivo.startsWith('editar')) {
                  await AccountRepository(
                          motivo == 'editar principal' ? adminDb : linkedDb)
                      .save(Account()..name = 'Nueva');
                }
                return true;
              }),
          throwsA(anything));
      expect((await linkedDb.accounts.where().findFirst())!.name, 'Conservar');
      expect(await vinculado.savedAdminPeers(), isEmpty);
      expect(await BackupService(linkedDb).recuperar(), isNull);
    });
  }
  const host = '127.0.0.1';
  Future<LinkedSyncService> vincular() async {
    final servicio =
        LinkedSyncService(linkedDb, linkedEngine, SettingsRepository(linkedDb));
    await servicio.pair(host: host, port: port, pin: '123456');
    return servicio;
  }

  Future<SyncOutcome> intercambio(LinkedSyncService servicio) => servicio.sync(
      host: host,
      port: port,
      pollInterval: const Duration(milliseconds: 10),
      timeout: const Duration(seconds: 4));

  Future<ReviewSession> revision() async {
    for (var i = 0; i < 200; i++) {
      final sesion = server.debugSessions
          .where((s) => s.status == SyncSessionStatus.pending)
          .firstOrNull;
      if (sesion != null) return sesion;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    throw StateError('No se abrió la revisión.');
  }

  Future<Account> prepararConflicto(LinkedSyncService servicio) async {
    final cuenta = Account()..name = 'Cuenta';
    await AccountRepository(linkedDb).save(cuenta);
    await intercambio(servicio);
    await AccountRepository(adminDb).save(
        (await adminDb.accounts.where().findFirst())!..name = 'Principal');
    await AccountRepository(linkedDb).save(cuenta..name = 'Vinculado');
    return cuenta;
  }

  test(
      'la revisión caduca ante una edición web y conserva el gasto de Wear y la edición posterior del vinculado',
      () async {
    final servicio = await vincular();
    final cuenta = await prepararConflicto(servicio);
    final resultado = intercambio(servicio);
    final previa = await revision();
    await expectLater(intercambio(servicio), throwsStateError);
    final web = WebApiClient(baseUri: Uri.parse('http://$host:$port'));
    addTearDown(web.close);
    await web.pair(pin: '123456', deviceId: 'pc', displayName: 'Web');
    final original = (await web.accounts()).single;
    await web.updateAccount(
        original.id, AccountDto(name: 'Escritorio', type: original.type));
    final decisiones = SyncDecisions(
        conflictChoices: {cuenta.uuid: ConflictChoice.keepRemote});
    await expectLater(
        server.finalizeSession(previa.id, decisiones, revisada: previa),
        throwsStateError);
    final vigente = await revision();
    expect(vigente.plan.conflicts.single.local.data['name'], 'Escritorio');
    await expectLater(
        server.finalizeSession(previa.id, decisiones, revisada: previa),
        throwsStateError);
    await AccountRepository(linkedDb).save(cuenta..name = 'Posterior');
    await WearCommandService(linkedDb).processEncodedCommands([
      jsonEncode({
        'version': 1,
        'commandId': 'pago-1',
        'op': 'create',
        'transaction': {
          'uuid': 'gasto-reloj',
          'type': 'expense',
          'concept': 'Café',
          'amountCents': 245,
          'date': DateTime(2026, 12, 10).toIso8601String(),
          'accountUuid': cuenta.uuid
        }
      })
    ]);
    await server.finalizeSession(vigente.id, decisiones, revisada: vigente);
    expect((await resultado).posteriores, isTrue);
    expect((await linkedDb.accounts.where().findFirst())!.name, 'Posterior');
    expect(
        (await linkedDb.transactions.where().findFirst())!.uuid, 'gasto-reloj');
    expect(await adminDb.transactions.count(), 0);
    await intercambio(servicio);
    expect((await adminDb.transactions.where().findFirst())!.amountCents, 245);
    expect(await snapshot(adminEngine), await snapshot(linkedEngine));
  });

  test(
      'si el principal decide otra versión y el vinculado vuelve a editar, se exige otra revisión',
      () async {
    final servicio = await vincular();
    final cuenta = await prepararConflicto(servicio);
    final resultado = intercambio(servicio);
    final sesion = await revision();
    await AccountRepository(linkedDb).save(cuenta..name = 'Posterior');
    await server.finalizeSession(sesion.id, SyncDecisions());
    expect((await resultado).posteriores, isTrue);
    final segundo = intercambio(servicio);
    final actual = await revision();
    expect(actual.plan.conflicts.single.remote.data['name'], 'Posterior');
    server.rejectSession(actual.id);
    expect((await segundo).rejected, isTrue);
    expect((await linkedDb.accounts.where().findFirst())!.name, 'Posterior');
  });

  test('el resultado guardado sobrevive al reinicio antes de entregarlo',
      () async {
    final servicio = await vincular();
    final cuenta = await prepararConflicto(servicio);
    final corte = LinkedSyncService(
        linkedDb, linkedEngine, SettingsRepository(linkedDb),
        crearCliente: (host, puerto, token) =>
            _AntesDeLeer(host: host, port: puerto, token: token));
    final fallo = expectLater(intercambio(corte), throwsStateError);
    final sesion = await revision();
    await server.finalizeSession(
        sesion.id,
        SyncDecisions(
            conflictChoices: {cuenta.uuid: ConflictChoice.keepRemote}));
    await fallo;
    await server.stop();
    await server.start(port: port);
    final local = (await adminDb.accounts.where().findFirst())!;
    await AccountRepository(adminDb).save(local..name = 'Después de decidir');
    await intercambio(servicio);
    expect(server.debugSessions, isEmpty);
    expect((await adminDb.accounts.where().findFirst())!.name,
        'Después de decidir');
    await intercambio(servicio);
    expect((await linkedDb.accounts.where().findFirst())!.name,
        'Después de decidir');
  });

  test(
      'cambiar la selección durante la revisión no aplica resultados obsoletos',
      () async {
    final servicio = await vincular();
    await prepararConflicto(servicio);
    final fallo = expectLater(intercambio(servicio), throwsStateError);
    final sesion = await revision();
    await SettingsRepository(linkedDb)
        .update((s) => s.syncExclusions = ['account']);
    await server.finalizeSession(sesion.id, SyncDecisions());
    await fallo;
    expect((await linkedDb.accounts.where().findFirst())!.name, 'Vinculado');
    await intercambio(servicio);
    expect((await adminDb.accounts.where().findFirst())!.name, 'Principal');
    expect((await linkedDb.accounts.where().findFirst())!.name, 'Vinculado');
  });

  for (final despues in [false, true]) {
    test(
        'reintento tras perder la conexión ${despues ? "después" : "antes"} del acuse sin repetir la fusión',
        () async {
      final servicio = await vincular();
      final cuenta = Account()..name = 'Cuenta';
      await AccountRepository(linkedDb).save(cuenta);
      await TransactionRepository(linkedDb).save(TransactionModel()
        ..amountCents = 250
        ..date = DateTime(2026)
        ..concept = 'Pan'
        ..accountId = cuenta.id);
      final prueba = LinkedSyncService(
          linkedDb, linkedEngine, SettingsRepository(linkedDb),
          crearCliente: (host, puerto, token) =>
              _Corte(host, puerto, token, despues));
      await expectLater(intercambio(prueba), throwsStateError);
      expect(await adminDb.transactions.count(), 1);
      expect((await adminDb.syncPeers.where().findFirst())!.lastSyncAt != null,
          despues);
      await server.stop();
      await server.start(port: port);
      await AccountRepository(linkedDb).save(cuenta..name = 'Tras el corte');
      await intercambio(servicio);
      await intercambio(servicio);
      expect(await adminDb.transactions.count(), 1);
      expect(
          (await adminDb.accounts.where().findFirst())!.name, 'Tras el corte');
      expect(await snapshot(adminEngine), await snapshot(linkedEngine));
    });
  }

  test(
      'restaurar invalida la revisión, exige reconciliar manualmente y mantiene el vínculo',
      () async {
    final servicio = await vincular();
    await prepararConflicto(servicio);
    final pendiente =
        expectLater(intercambio(servicio), throwsA(isA<LanSyncException>()));
    final sesion = await revision();
    final copias = BackupService(adminDb);
    await copias.importJson(await copias.exportJson());
    await expectLater(
        server.finalizeSession(sesion.id, SyncDecisions()), throwsStateError);
    await pendiente;
    await expectLater(servicio.sync(host: host, port: port, automatica: true),
        throwsStateError);
    final siguiente = intercambio(servicio);
    ReviewSession otra;
    do {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      otra = await revision();
    } while (otra.id == sesion.id);
    expect(otra.completa, isTrue);
    await server.finalizeSession(otra.id, SyncDecisions());
    await siguiente;
    await servicio.sync(host: host, port: port, automatica: true);
    expect(await snapshot(adminEngine), await snapshot(linkedEngine));
  });

  test('pausar conserva la referencia aunque el reloj retroceda', () async {
    final servicio = await vincular();
    final cuenta = Account()..name = 'Inicial';
    await AccountRepository(linkedDb).save(cuenta);
    await intercambio(servicio);
    final ajustes = SettingsRepository(linkedDb);
    await ajustes.update((s) => s.syncExclusions = ['account']);
    await linkedDb.writeTxn(() => linkedDb.accounts.put(cuenta
      ..name = 'En pausa'
      ..updatedAt = DateTime(1965)));
    await intercambio(servicio);
    expect((await adminDb.accounts.where().findFirst())!.name, 'Inicial');
    await ajustes.update((s) => s.syncExclusions = []);
    await intercambio(servicio);
    expect((await adminDb.accounts.where().findFirst())!.name, 'En pausa');
  });

  test(
      'migrar conserva el vínculo, bloquea v1 y revisa UUID divergentes desde el primer intercambio',
      () async {
    final servicio = await vincular();
    final par = (await servicio.savedAdminPeers()).single;
    await linkedDb.writeTxn(() async {
      await linkedDb.syncPeers.put(par..watermark = DateTime(2030));
      await linkedDb.settings
          .put((await linkedDb.settings.get(0))!..dataVersion = 2);
    });
    await runMigrations(linkedDb);
    await runMigrations(linkedDb);
    expect((await servicio.savedAdminPeers()).single.pairToken, par.pairToken);
    final res = await http.get(Uri.parse('http://$host:$port/sync/selection'),
        headers: {'Authorization': 'Bearer ${par.pairToken}'});
    expect(res.statusCode, 426);
    for (final db in [adminDb, linkedDb]) {
      await AccountRepository(db).save(Account()
        ..uuid = 'comun'
        ..name = db.name);
    }
    final resultado = intercambio(servicio);
    final sesion = await revision();
    expect(sesion.completa, isTrue);
    expect(sesion.plan.conflicts.single.uuid, 'comun');
    await server.finalizeSession(sesion.id, SyncDecisions());
    await resultado;
  });
}

class _Corte extends LanSyncClient {
  _Corte(String host, int port, String token, this.despues)
      : super(host: host, port: port, token: token);
  final bool despues;
  @override
  Future<void> confirmar(String id, List<String> revisar) async {
    if (despues) await super.confirmar(id, revisar);
    throw StateError('Conexión interrumpida');
  }
}

class _AntesDeLeer extends LanSyncClient {
  _AntesDeLeer(
      {required super.host, required super.port, required super.token});
  @override
  Future<Map<String, dynamic>> consultar(String id) async {
    final datos = await super.consultar(id);
    if (datos['status'] == 'ready') throw StateError('Conexión interrumpida');
    return datos;
  }
}
