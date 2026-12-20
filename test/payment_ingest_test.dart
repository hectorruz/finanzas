import 'dart:convert';

import 'package:finanzas/core/db/isar_service.dart';
import 'package:finanzas/features/receipts/receipt_save_service.dart';
import 'package:finanzas/data/models/account.dart';
import 'package:finanzas/data/models/enums.dart';
import 'package:finanzas/data/repositories/account_repository.dart';
import 'package:finanzas/data/repositories/settings_repository.dart';
import 'package:finanzas/data/repositories/transaction_repository.dart';
import 'package:finanzas/features/payments/payment_ingest_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';

import 'support/test_isar.dart';

/// Ingesta de pagos: el camino que recorre el engine headless con la app
/// cerrada (drenar el buffer nativo → parsear → crear el gasto).
///
/// El canal nativo se simula: aquí solo se comprueba la lógica Dart. `_notify`
/// se desactiva solo (sin plugin, `ensureNotificationsInitialized()` da false).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initTestIsarCore);

  const channel = MethodChannel('com.example.finanzas/payments');

  late Isar db;
  late PaymentIngestService service;
  late int accountId;

  /// Lo que devolverá el `pendingBuffer` simulado en la próxima llamada.
  List<Map<String, dynamic>> buffer = [];

  /// Cuántas veces se ha drenado (el acuse retira cada captura).
  var drains = 0;
  var fallarAcuse = false;
  var secuencia = 0;

  setUp(() async {
    db = await openTestIsar();
    service = PaymentIngestService(db);
    buffer = [];
    fallarAcuse = false;
    drains = 0;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'pendingBuffer':
          drains++;
          return jsonEncode(buffer);
        case 'ackPayment':
          if (fallarAcuse) throw PlatformException(code: 'fallo');
          buffer.removeWhere((m) => m['id'] == call.arguments);
          return null;
        case 'peekBuffer':
          return jsonEncode(buffer);
        default:
          return null;
      }
    });

    final account = Account()
      ..name = 'Cuenta principal'
      ..type = AccountType.bank;
    accountId = await AccountRepository(db).save(account);
    await SettingsRepository(db).update((s) {
      s.paymentReaderEnabled = true;
      s.paymentDefaultAccountId = accountId;
    });
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    await db.close(deleteFromDisk: true);
  });

  Map<String, dynamic> walletPayment({
    required String title,
    required String text,
    DateTime? at,
  }) =>
      {
        'id': '${secuencia++}',
        'package': 'com.google.android.apps.walletnfcrel',
        'title': title,
        'text': text,
        'postedAt': (at ?? DateTime(2026, 7, 16, 12)).millisecondsSinceEpoch,
      };

  test('crea el gasto de un pago de Wallet', () async {
    buffer = [walletPayment(title: 'MERCADONA', text: '23,45 € · Visa ••1234')];

    expect(await service.drainAndProcess(), 1);

    final txns = await TransactionRepository(db).query(TransactionFilter());
    expect(txns, hasLength(1));
    expect(txns.first.amountCents, 2345);
    expect(txns.first.concept, 'Mercadona'); // supermercado conocido: canónico
    expect(txns.first.type, TransactionType.expense);
    expect(txns.first.accountId, accountId);
    expect(txns.first.note, 'Tarjeta ••1234');
  });

  test('no duplica si la misma notificación se procesa dos veces', () async {
    final payment =
        walletPayment(title: 'MERCADONA', text: '23,45 € · Visa ••1234');
    buffer = [payment];
    expect(await service.drainAndProcess(), 1);

    // El nativo vuelve a capturar el mismo pago (p. ej. Wallet actualiza la
    // notificación y el engine se dispara otra vez).
    buffer = [payment];
    expect(await service.drainAndProcess(), 0,
        reason: 'la huella ya procesada debe frenarlo');

    final txns = await TransactionRepository(db).query(TransactionFilter());
    expect(txns, hasLength(1));
  });

  test('con el lector apagado no crea nada ni toca el buffer', () async {
    await SettingsRepository(db).update((s) => s.paymentReaderEnabled = false);
    buffer = [walletPayment(title: 'MERCADONA', text: '23,45 €')];

    expect(await service.drainAndProcess(), 0);
    expect(drains, 0, reason: 'ni siquiera debe drenar');
    expect(await TransactionRepository(db).query(TransactionFilter()), isEmpty);
  });

  test('ignora una notificación que no es un pago', () async {
    buffer = [
      walletPayment(title: 'Google Wallet', text: 'Añade una tarjeta nueva'),
    ];

    expect(await service.drainAndProcess(), 0);
    expect(await TransactionRepository(db).query(TransactionFilter()), isEmpty);
  });

  test('procesa varios pagos capturados de una tacada', () async {
    buffer = [
      walletPayment(title: 'MERCADONA', text: '23,45 €'),
      walletPayment(title: 'LIDL', text: '9,99 €'),
    ];

    expect(await service.drainAndProcess(), 2);
    expect(await TransactionRepository(db).query(TransactionFilter()),
        hasLength(2));
  });

  test('dos compras iguales independientes y un reflejo móvil/reloj', () async {
    final uno = walletPayment(
        title: 'Tienda',
        text: '23,45 € · Visa ••1234',
        at: DateTime(2026, 1, 31, 8));
    buffer = [
      uno,
      {...uno, 'id': 'wear'},
      walletPayment(
          title: 'Tienda',
          text: '23,45 € · Visa ••5678',
          at: DateTime(2026, 1, 31, 17))
    ];
    expect(await service.drainAndProcess(), 2);
    expect(await AccountRepository(db).balanceCents(accountId), -4690);
    expect(await service.leerPendientes(), isEmpty);
    expect(buffer, isEmpty);
  });

  for (final crear in [true, false]) {
    test('revisión persistente, decisión crear=$crear e idempotencia',
        () async {
      buffer = [
        for (final min in [0, 1])
          walletPayment(
              title: 'Tienda',
              text: '23,45 €',
              at: DateTime(2026, 1, 31, 8, min))
      ];
      expect(await service.drainAndProcess(), 1);
      final directorio = db.directory!;
      final nombre = db.name;
      await db.close();
      db = await Isar.open(kIsarSchemas,
          directory: directorio, name: nombre, inspector: false);
      service = PaymentIngestService(db);
      final otro = PaymentIngestService(db);
      final p = (await otro.leerPendientes()).single;
      expect(await AccountRepository(db).balanceCents(accountId), -2345);
      await Future.wait([
        otro.resolver(p.huella, crear: crear),
        service.resolver(p.huella, crear: crear)
      ]);
      expect(await service.leerPendientes(), isEmpty);
      expect(await AccountRepository(db).balanceCents(accountId),
          crear ? -4690 : -2345);
    });
  }

  test(
      'un ticket de la cuenta se revisa sin duplicar, otra cuenta no interfiere',
      () async {
    final segunda =
        await AccountRepository(db).save(Account()..name = 'Secundaria');
    final dia = DateTime(2026, 1, 31);
    for (final cuenta in [segunda, accountId]) {
      await ReceiptSaveService(db).save(
          merchant: 'Tienda', totalCents: 2345, date: dia, accountId: cuenta);
    }
    buffer = [
      walletPayment(
          title: 'Tienda', text: '23,45 €', at: DateTime(2026, 1, 31, 17))
    ];
    expect(await service.drainAndProcess(), 0);
    final pendiente = (await service.leerPendientes()).single;
    final original =
        await TransactionRepository(db).getByUuid(pendiente.movimientoUuid!);
    expect(original!.accountId, accountId);
    expect(await AccountRepository(db).balanceCents(accountId), -2345);
    expect(await AccountRepository(db).balanceCents(segunda), -2345);
  });

  test('compras cercanas con tarjetas distintas e ingesta concurrente',
      () async {
    buffer = [
      for (final tarjeta in ['1234', '5678'])
        walletPayment(title: 'Tienda', text: '23,45 € · Visa ••$tarjeta')
    ];
    await Future.wait([
      service.drainAndProcess(),
      PaymentIngestService(db).drainAndProcess()
    ]);
    expect(await AccountRepository(db).balanceCents(accountId), -4690);
    expect(await service.leerPendientes(), isEmpty);
  });

  test('si el acuse falla se reintenta sin gastar dos veces', () async {
    buffer = [walletPayment(title: 'Tienda', text: '23,45 €')];
    fallarAcuse = true;
    await expectLater(
        service.drainAndProcess(), throwsA(isA<PlatformException>()));
    expect(buffer, hasLength(1));
    fallarAcuse = false;
    expect(await service.drainAndProcess(), 0);
    expect(buffer, isEmpty);
    expect(await AccountRepository(db).balanceCents(accountId), -2345);
  });
}
