import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../../core/planning/coincidencia_gasto.dart';
import '../../data/almacen_local.dart';
import '../../data/models/bloque_local.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:isar_community/isar.dart';

import '../../core/money/money.dart';
import '../../core/notifications/local_notifications.dart';
import '../../core/platform/payment_notifications.dart';
import '../../data/models/app_settings.dart';
import '../../data/models/enums.dart';
import '../../data/models/transaction.dart';
import '../../data/repositories/account_repository.dart';
import '../../data/repositories/category_repository.dart';
import '../../data/repositories/merchant_rule_repository.dart';
import '../../data/repositories/settings_repository.dart';
import '../../data/repositories/transaction_repository.dart';
import '../receipts/duplicate_detector.dart';
import '../receipts/receipt_parser.dart';
import 'card_account_rule.dart';
import 'known_supermarkets.dart';
import 'notification_parser.dart';

/// Drena el buffer nativo de notificaciones de pago, interpreta cada pago con la
/// regla de su app (`notification_parser.dart`), resuelve categoría y cuenta y
/// **crea el gasto automáticamente** con detección de duplicados. Avisa con una
/// notificación tocable para editar/deshacer.
///
/// Se construye con la instancia cruda de Isar y se llama al abrir/reanudar la
/// app (el buffer nativo persiste con la app cerrada; se procesa al volver).
class PaymentIngestService {
  PaymentIngestService(this._isar);
  final Isar _isar;

  /// Base de id de notificación (disjunta de recurrentes —id de regla— y del
  /// recordatorio de sync —`900000000`—). Se le suma `(txnId ?? 0) % 1000000`.
  static const _notifBase = 810000000;

  static const _channel = AndroidNotificationDetails(
    'payments',
    'Gastos por notificación',
    channelDescription:
        'Avisos de gastos detectados en las notificaciones de pago',
    importance: Importance.defaultImportance,
  );

  SettingsRepository get _settings => SettingsRepository(_isar);

  /// Procesa lo capturado desde la última vez. Devuelve cuántos gastos creó.
  /// No hace nada si el lector está desactivado.
  Future<int> drainAndProcess() async {
    final s = await _settings.getOrCreate();
    if (!s.paymentReaderEnabled) {
      debugPrint('PaymentIngest: lector desactivado en los ajustes');
      return 0;
    }

    final capturas = await PaymentNotifications.pendientes();
    var creados = 0;
    for (final n in capturas) {
      final resultado = await _isar.writeTxn(() async {
        final actuales = await _isar.settings.get(SettingsRepository.idAjustes);
        if (actuales == null || !actuales.paymentReaderEnabled) return null;
        final pago = parseWithRules(
            package: n.package,
            title: n.title,
            text: n.text,
            postedAt: n.postedAt,
            rules: _decodeRules(actuales.notificationAppRules));
        if (pago == null) return null;
        final huella = huellaAviso(
            n.package, pago.date, pago.cents, pago.merchant, pago.card);
        final historial = actuales.paymentProcessedHashes;
        if (historial.contains(huella)) return null;
        final pendientes = await leerPendientes();
        if (pendientes.any((p) => p.huella == huella)) return null;
        final cuenta = await _resolveAccountId(
            actuales, pago.card, _decodeCardRules(actuales.cardAccountRules));
        final repo = TransactionRepository(_isar);
        final candidatos = cuenta == null
            ? <TransactionModel>[]
            : await repo.query(TransactionFilter(
                from: pago.date.subtract(const Duration(days: 3)),
                to: pago.date.add(const Duration(days: 3))));
        final otro = findPossibleDuplicate(candidatos,
            cents: pago.cents,
            date: pago.date,
            merchant: canonicalSupermarket(pago.merchant) ?? pago.merchant,
            cuenta: cuenta,
            tarjeta: pago.card);
        int? id;
        if (otro != null || cuenta == null) {
          final origen = cuenta == null
              ? null
              : await AccountRepository(_isar).getById(cuenta);
          pendientes.add(PagoPendiente(
              huella, pago, origen?.uuid, otro?.uuid, otro?.date));
          await _guardarPendientes(pendientes);
        } else {
          id = await _crear(pago, cuenta);
        }
        // El sello y su efecto deben sobrevivir juntos a la caída del engine.
        actuales.paymentProcessedHashes = [
          ...historial
              .skip(historial.length >= 300 ? historial.length - 299 : 0),
          huella
        ];
        await _isar.settings.put(actuales);
        return (id: id, pago: pago, ocultar: actuales.hideAmounts);
      });
      await PaymentNotifications.confirmar(n.id);
      if (resultado == null) continue;
      if (resultado.id != null) creados++;
      await _notify(resultado.id, resultado.pago.cents, resultado.pago.merchant,
          resultado.ocultar);
    }
    return creados;
  }

  static const _clave = 'pagos/pendientes';
  Future<List<PagoPendiente>> leerPendientes() async {
    final raw = await AlmacenLocal(_isar).leer(_clave);
    return (jsonDecode(raw ?? '[]') as List)
        .map((m) => PagoPendiente.desdeJson(m as Map<String, dynamic>))
        .toList();
  }

  Stream<List<PagoPendiente>> observarPendientes() => _isar.bloquesLocales
      .filter()
      .claveEqualTo(_clave)
      .watchLazy(fireImmediately: true)
      .asyncMap((_) => leerPendientes());

  Future<void> _guardarPendientes(List<PagoPendiente> lista) async {
    final almacen = AlmacenLocal(_isar);
    if (lista.isEmpty) return almacen.borrar(_clave);
    await almacen.guardar(_clave, jsonEncode(lista));
  }

  Future<void> resolver(String huella,
          {required bool crear, String? cuentaUuid}) =>
      _isar.writeTxn(() async {
        final lista = await leerPendientes();
        final indice = lista.indexWhere((p) => p.huella == huella);
        if (indice < 0) return;
        final pendiente = lista.removeAt(indice);
        if (crear) {
          final cuenta = await AccountRepository(_isar)
              .getByUuid(cuentaUuid ?? pendiente.cuentaUuid ?? '');
          if (cuenta == null || cuenta.archived || cuenta.deletedAt != null) {
            throw StateError('Selecciona una cuenta activa para este pago.');
          }
          await _crear(pendiente.pago, cuenta.id);
        } else if (pendiente.movimientoUuid != null) {
          final otro = await TransactionRepository(_isar)
              .getByUuid(pendiente.movimientoUuid!);
          if (otro == null ||
              otro.deletedAt != null ||
              otro.type != TransactionType.expense ||
              otro.amountCents != pendiente.pago.cents) {
            throw StateError(
                'El gasto original ya no coincide. Revisa el pago antes de crearlo.');
          }
        }
        await _guardarPendientes(lista);
      });

  Future<int> _crear(ParsedPayment p, int accountId) async {
    final merchant = p.merchant;
    var concept = merchant.isEmpty ? 'Pago con tarjeta' : merchant;
    int? categoryId;
    var reliableCategory = false;

    // 1) Regla de usuario tienda → categoría (memoria compartida con el OCR).
    categoryId = await MerchantRuleRepository(_isar).categoryFor(merchant);
    if (categoryId != null) {
      reliableCategory = true;
    } else {
      // 2) Supermercado conocido → "Alimentación" + nombre canónico.
      final superName = canonicalSupermarket(merchant);
      if (superName != null) {
        concept = superName;
        categoryId = await _categoryIdByName(kAlimentacionCategory);
        reliableCategory = categoryId != null;
      } else {
        // 3) Sugerencia por palabras clave (la misma que el OCR de tickets).
        final suggested = ReceiptParser.suggestCategory(merchant);
        if (suggested != null) categoryId = await _categoryIdByName(suggested);
      }
    }

    final txn = TransactionModel()
      ..type = TransactionType.expense
      ..amountCents = p.cents
      ..concept = concept
      ..note = p.card.isEmpty ? '' : 'Tarjeta ${p.card}'
      ..date = p.date
      ..accountId = accountId
      ..categoryId = categoryId;
    final id = await TransactionRepository(_isar).guardarEnTxn(txn);

    // Refuerza la memoria tienda → categoría cuando la categoría es fiable.
    if (categoryId != null && reliableCategory && merchant.isNotEmpty) {
      await MerchantRuleRepository(_isar).recordarEnTxn(merchant, categoryId);
    }

    return id;
  }

  List<NotificationRule> _decodeRules(List<String> raw) {
    final result = <NotificationRule>[];
    for (final r in raw) {
      final rule = NotificationRule.tryDecode(r);
      if (rule != null) result.add(rule);
    }
    return result;
  }

  List<CardAccountRule> _decodeCardRules(List<String> raw) {
    final result = <CardAccountRule>[];
    for (final r in raw) {
      final rule = CardAccountRule.tryDecode(r);
      if (rule != null) result.add(rule);
    }
    return result;
  }

  Future<int?> _categoryIdByName(String name) async {
    final cats = await CategoryRepository(_isar).byKind(CategoryKind.expense);
    for (final c in cats) {
      if (c.name.toLowerCase() == name.toLowerCase()) return c.id;
    }
    return null;
  }

  /// Cuenta destino: 1) la de la regla tarjeta → cuenta que case; 2) la
  /// configurada por defecto si sigue activa; 3) la primera cuenta activa.
  Future<int?> _resolveAccountId(
      AppSettings s, String card, List<CardAccountRule> cardRules) async {
    final repo = AccountRepository(_isar);
    if (card.isNotEmpty) {
      for (final r in cardRules) {
        if (r.matches(card)) {
          final acc = await repo.getById(r.accountId);
          if (acc != null && acc.deletedAt == null && !acc.archived) {
            return acc.id;
          }
        }
      }
    }
    if (s.paymentDefaultAccountId != 0) {
      final acc = await repo.getById(s.paymentDefaultAccountId);
      if (acc != null && acc.deletedAt == null && !acc.archived) return acc.id;
    }
    final active = await repo.all();
    return active.isEmpty ? null : active.first.id;
  }

  Future<void> _notify(
      int? txnId, int cents, String concept, bool ocultar) async {
    if (!await ensureNotificationsInitialized()) return;
    await localNotificationsPlugin.show(
      id: _notifBase + ((txnId ?? 0) % 1000000),
      title: txnId == null ? 'Pago pendiente de revisión' : 'Gasto detectado',
      body: txnId == null
          ? 'Revísalo en Ajustes → Notificaciones de pago'
          : ocultar
              ? 'Importe oculto'
              : '${Money(cents).format()} · $concept',
      notificationDetails: const NotificationDetails(android: _channel),
      payload: txnId == null ? null : 'payment:$txnId',
    );
  }
}

/// Solo conserva referencias estables, incluso si se restaura otra copia local.
class PagoPendiente {
  const PagoPendiente(this.huella, this.pago, this.cuentaUuid,
      this.movimientoUuid, this.fechaAnterior);
  final String huella;
  final ParsedPayment pago;
  final String? cuentaUuid, movimientoUuid;
  final DateTime? fechaAnterior;

  Map<String, dynamic> toJson() => {
        'huella': huella,
        'cuenta': cuentaUuid,
        'movimiento': movimientoUuid,
        'anterior': fechaAnterior?.millisecondsSinceEpoch,
        'fecha': pago.date.millisecondsSinceEpoch,
        'importe': pago.cents,
        'comercio': pago.merchant,
        'tarjeta': pago.card
      };
  factory PagoPendiente.desdeJson(Map<String, dynamic> m) => PagoPendiente(
      m['huella'] as String,
      ParsedPayment(
          cents: m['importe'] as int,
          merchant: m['comercio'] as String,
          card: m['tarjeta'] as String,
          date: DateTime.fromMillisecondsSinceEpoch(m['fecha'] as int)),
      m['cuenta'] as String?,
      m['movimiento'] as String?,
      m['anterior'] == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(m['anterior'] as int));
}
