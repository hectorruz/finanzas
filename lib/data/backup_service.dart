import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isar_community/isar.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../core/db/isar_provider.dart';
import '../core/sync/syncable.dart';
import 'validacion_copia.dart';
import 'almacen_local.dart';
import 'models/bloque_local.dart';
import 'models/sync_peer.dart';
import 'models/account.dart';
import 'models/app_settings.dart';
import 'models/category.dart';
import 'models/enums.dart';
import 'models/goal.dart';
import 'models/merchant_rule.dart';
import 'models/receipt.dart';
import 'models/recurring_rule.dart';
import 'models/transaction.dart';

/// Exporta e importa todos los datos de la app en formato JSON.
class BackupService {
  BackupService(this._isar, {AlmacenLocal? almacen})
      : _almacen = almacen ?? AlmacenLocal(_isar);
  final AlmacenLocal _almacen;
  final Isar _isar;

  /// v2 añade los campos de sincronización (uuid/updatedAt/deletedAt) y v3 el
  /// ajuste/fecha de cobro aplazado. Los backups anteriores se importan con
  /// defaults tolerantes: `_withSync` genera uuid y los cobros quedan nulos.
  static const int _version = 3;

  /// Serializa toda la base de datos a un JSON legible.
  Future<String> exportJson() => _isar.txn(_exportar);

  Future<String> _exportar({DateTime? instante, bool privada = false}) async {
    final data = <String, dynamic>{
      'version': _version,
      'exportedAt': (instante ?? DateTime.now()).toIso8601String(),
      if (privada)
        'comercios': [
          for (final m in await _isar.merchantRules.where().findAll())
            {
              'id': m.id,
              'merchant': m.merchant,
              'categoryId': m.categoryId,
              'hits': m.hits,
              'updatedAt': m.updatedAt.toIso8601String()
            }
        ],
      'accounts':
          (await _isar.accounts.where().findAll()).map(_accountToMap).toList(),
      'categories': (await _isar.categories.where().findAll())
          .map(_categoryToMap)
          .toList(),
      'transactions': (await _isar.transactions.where().findAll())
          .map(_transactionToMap)
          .toList(),
      'recurringRules': (await _isar.recurringRules.where().findAll())
          .map(_recurringToMap)
          .toList(),
      'receipts':
          (await _isar.receipts.where().findAll()).map(_receiptToMap).toList(),
      'goals': (await _isar.goals.where().findAll()).map(_goalToMap).toList(),
      'settings': _settingsToMap(await _isar.settings.get(0)),
    };
    return const JsonEncoder.withIndent('  ').convert(data);
  }

  /// Escribe el export a un fichero temporal y devuelve su ruta (para compartir).
  Future<File> exportToFile() async {
    final dir = await getTemporaryDirectory();
    final stamp = DateTime.now().toIso8601String().replaceAll(':', '-');
    final file = File('${dir.path}/finanzas_backup_$stamp.json');
    await file.writeAsString(await exportJson());
    return file;
  }

  Future<void> importJson(String jsonStr) async {
    await restaurar(await previsualizar(jsonStr));
  }

  Future<Restauracion> previsualizar(String contenido) async =>
      Restauracion._(await capturar(), preparar(contenido), null);

  Future<InstantaneaLocal> capturar() => _isar.txn(() async {
        final hora = DateTime.now();
        final json = await _exportar(instante: hora, privada: true);
        return InstantaneaLocal._(hora, json, preparar(json));
      });

  Future<Restauracion?> recuperar() async {
    final json = await _almacen.leer(AlmacenLocal.respaldo);
    if (json == null) return null;
    final comercios = _list(jsonDecode(json)['comercios'])
        .map((m) => MerchantRule()
          ..id = m['id'] as int
          ..merchant = m['merchant'] as String
          ..categoryId = m['categoryId'] as int
          ..hits = m['hits'] as int
          ..updatedAt = fechaCopia(m['updatedAt']))
        .toList();
    return Restauracion._(await capturar(), preparar(json), comercios);
  }

  Future<void> borrarRespaldo() =>
      _isar.writeTxn(() => _almacen.borrar(AlmacenLocal.respaldo));

  Future<void> restaurar(Restauracion operacion) =>
      sustituir(operacion.anterior, () async {
        await _aplicar(operacion.nueva);
        if (operacion.comercios != null) {
          await _isar.merchantRules.clear();
          await _isar.merchantRules.putAll(operacion.comercios!);
        }
      });

  /// La misma transacción protege la sustitución, el respaldo y la invalidación
  /// de respuestas LAN que todavía se refieran a los datos anteriores.
  Future<void> sustituir(
      InstantaneaLocal anterior, Future<void> Function() aplicar) {
    return _isar.writeTxn(() async {
      if (await _exportar(instante: anterior.fecha, privada: true) !=
          anterior._json) {
        throw StateError(
            'Los datos han cambiado. Revisa la comparación de nuevo.');
      }
      await _almacen.guardar(AlmacenLocal.respaldo, anterior._json);
      if (await _almacen.leer(AlmacenLocal.respaldo) != anterior._json) {
        throw StateError('No se pudo verificar el respaldo local.');
      }
      await _almacen.invalidarSesiones(_uuid.v4());
      final pares = await _isar.syncPeers.where().findAll();
      for (final par in pares) {
        par.watermark = DateTime.fromMillisecondsSinceEpoch(0);
        par.syncPausedAt = null;
        par.lastSyncAt = null;
      }
      await _isar.syncPeers.putAll(pares);
      await aplicar();
    });
  }

  CopiaPreparada preparar(String contenido) {
    final data = validarCopia(contenido);
    try {
      final ajustes = data['settings'] as Registro?;
      if (ajustes != null) _applySettingsFromMap(AppSettings(), ajustes);
      return CopiaPreparada._(
        data['exportedAt'] == null ? null : fechaCopia(data['exportedAt']),
        _list(data['accounts']).map(_accountFromMap).toList(),
        _list(data['categories']).map(_categoryFromMap).toList(),
        _list(data['transactions']).map(_transactionFromMap).toList(),
        _list(data['recurringRules']).map(_recurringFromMap).toList(),
        _list(data['receipts']).map(_receiptFromMap).toList(),
        _list(data['goals']).map(_goalFromMap).toList(),
        ajustes,
      );
    } on TypeError {
      throw const FormatException(
          'Copia no válida. Hay campos de tipo incorrecto.');
    }
  }

  Future<void> _aplicar(CopiaPreparada copia) async {
    await _vaciarDatos();
    await _isar.accounts.putAll(copia.cuentas);
    await _isar.categories.putAll(copia.categorias);
    await _isar.transactions.putAll(copia.movimientos);
    await _isar.recurringRules.putAll(copia.reglas);
    await _isar.receipts.putAll(copia.tickets);
    await _isar.goals.putAll(copia.objetivos);
    if (copia.ajustes != null) {
      final current = await _isar.settings.get(0) ?? AppSettings();
      _applySettingsFromMap(current, copia.ajustes!);
      await _isar.settings.put(current..id = 0);
    }
  }

  Future<void> _vaciarDatos() async {
    await _isar.accounts.clear();
    await _isar.categories.clear();
    await _isar.transactions.clear();
    await _isar.recurringRules.clear();
    await _isar.receipts.clear();
    await _isar.goals.clear();
  }

  /// Borra todos los datos de la app.
  Future<void> wipe() async {
    await _isar.writeTxn(() async {
      await _isar.accounts.clear();
      await _isar.categories.clear();
      await _isar.transactions.clear();
      await _isar.recurringRules.clear();
      await _isar.receipts.clear();
      await _isar.goals.clear();
      await _isar.settings.clear();
      await _isar.merchantRules.clear();
      await _isar.syncPeers.clear();
      await _isar.bloquesLocales.clear();
    });
  }

  /// Borra **solo** los datos sincronizables (las 6 colecciones de dominio y la
  /// memoria local de comercios), preservando `settings` (identidad/config de
  /// este dispositivo) y `syncPeers` (los emparejamientos). Se usa al emparejar
  /// con la opción "borrar datos de este dispositivo": deja el móvil limpio para
  /// adoptar los datos del principal sin duplicar los defaults sembrados.
  Future<void> wipeSyncableData() async {
    await _isar.writeTxn(() async {
      await _isar.accounts.clear();
      await _isar.categories.clear();
      await _isar.transactions.clear();
      await _isar.recurringRules.clear();
      await _isar.receipts.clear();
      await _isar.goals.clear();
      await _isar.merchantRules.clear();
    });
  }

  // --- Mapeos (toMap / fromMap) ---

  List<Map<String, dynamic>> _list(dynamic raw) =>
      (raw as List).cast<Registro>();

  static const Uuid _uuid = Uuid();

  /// Campos de sincronización comunes a toda entidad [Syncable], para mezclar
  /// (`...`) en cada `toMap`.
  Map<String, dynamic> _syncToMap(Syncable e) => {
        'uuid': e.uuid,
        'updatedAt': e.updatedAt.toIso8601String(),
        'deletedAt': e.deletedAt?.toIso8601String(),
      };

  /// Rellena los campos de sincronización de [e] desde el mapa [m] y devuelve la
  /// propia entidad (para encadenar en los `fromMap` con cuerpo de flecha).
  /// Si el backup es v1 (sin `uuid`), genera uno para no perder la identidad.
  T _withSync<T extends Syncable>(T e, Map<String, dynamic> m) {
    final uuid = m['uuid'] as String?;
    e.uuid = (uuid == null || uuid.isEmpty) ? _uuid.v4() : uuid;
    final updated = m['updatedAt'] as String?;
    e.updatedAt = updated == null
        ? DateTime.fromMillisecondsSinceEpoch(0)
        : DateTime.parse(updated);
    final deleted = m['deletedAt'] as String?;
    e.deletedAt = deleted == null ? null : DateTime.parse(deleted);
    return e;
  }

  /// Parseo tolerante de una fecha opcional (para campos nullable como los del
  /// depósito): null/vacío/ilegible → null, en vez de lanzar.
  static DateTime? _parseDate(String? s) =>
      (s == null || s.isEmpty) ? null : DateTime.tryParse(s);

  Map<String, dynamic> _accountToMap(Account a) => {
        'id': a.id,
        ..._syncToMap(a),
        'name': a.name,
        'type': a.type.name,
        'initialBalanceCents': a.initialBalanceCents,
        'currency': a.currency,
        'iconName': a.iconName,
        'colorValue': a.colorValue,
        'archived': a.archived,
        'includeInTotal': a.includeInTotal,
        'chargeExpensesNextBusinessDay': a.chargeExpensesNextBusinessDay,
        'note': a.note,
        'parentId': a.parentId,
        'bankAccountId': a.bankAccountId,
        'sortOrder': a.sortOrder,
        'depositRateBps': a.depositRateBps,
        'depositStartDate': a.depositStartDate?.toIso8601String(),
        'depositEndDate': a.depositEndDate?.toIso8601String(),
        'depositPayout': a.depositPayout.name,
        'depositAutoRenew': a.depositAutoRenew,
        'nominalCents': a.nominalCents,
      };

  Account _accountFromMap(Map<String, dynamic> m) => _withSync(
      Account()
        ..id = m['id'] as int
        ..name = m['name'] as String
        ..type = enumByName(
            AccountType.values, m['type'] as String?, AccountType.bank)
        ..initialBalanceCents = m['initialBalanceCents'] as int? ?? 0
        ..currency = m['currency'] as String? ?? 'EUR'
        ..iconName = m['iconName'] as String? ?? 'account_balance'
        ..colorValue = m['colorValue'] as int? ?? 0xFF1976D2
        ..archived = m['archived'] as bool? ?? false
        ..includeInTotal = m['includeInTotal'] as bool? ?? true
        ..chargeExpensesNextBusinessDay =
            m['chargeExpensesNextBusinessDay'] as bool? ?? false
        ..note = m['note'] as String? ?? ''
        ..parentId = m['parentId'] as int?
        ..bankAccountId = m['bankAccountId'] as int?
        ..sortOrder = m['sortOrder'] as int? ?? 0
        ..depositRateBps = m['depositRateBps'] as int?
        ..depositStartDate = _parseDate(m['depositStartDate'] as String?)
        ..depositEndDate = _parseDate(m['depositEndDate'] as String?)
        ..depositPayout = enumByName(DepositPayout.values,
            m['depositPayout'] as String?, DepositPayout.atMaturity)
        ..depositAutoRenew = m['depositAutoRenew'] as bool? ?? false
        ..nominalCents = m['nominalCents'] as int?,
      m);

  Map<String, dynamic> _categoryToMap(Category c) => {
        'id': c.id,
        ..._syncToMap(c),
        'name': c.name,
        'kind': c.kind.name,
        'iconName': c.iconName,
        'colorValue': c.colorValue,
        'isDefault': c.isDefault,
        'parentId': c.parentId,
        'sortOrder': c.sortOrder,
      };

  Category _categoryFromMap(Map<String, dynamic> m) => _withSync(
      Category()
        ..id = m['id'] as int
        ..name = m['name'] as String
        ..kind = enumByName(
            CategoryKind.values, m['kind'] as String?, CategoryKind.expense)
        ..iconName = m['iconName'] as String? ?? 'category'
        ..colorValue = m['colorValue'] as int? ?? 0xFF9E9E9E
        ..isDefault = m['isDefault'] as bool? ?? false
        ..parentId = m['parentId'] as int?
        ..sortOrder = m['sortOrder'] as int? ?? 0,
      m);

  Map<String, dynamic> _transactionToMap(TransactionModel t) => {
        'id': t.id,
        ..._syncToMap(t),
        'type': t.type.name,
        'amountCents': t.amountCents,
        'concept': t.concept,
        'date': t.date.toIso8601String(),
        'chargeDate': t.chargeDate?.toIso8601String(),
        'note': t.note,
        'accountId': t.accountId,
        'toAccountId': t.toAccountId,
        'categoryId': t.categoryId,
        'recurringRuleId': t.recurringRuleId,
        'receiptId': t.receiptId,
      };

  TransactionModel _transactionFromMap(Map<String, dynamic> m) => _withSync(
      TransactionModel()
        ..id = m['id'] as int
        ..type = enumByName(TransactionType.values, m['type'] as String?,
            TransactionType.expense)
        ..amountCents = m['amountCents'] as int? ?? 0
        ..concept = m['concept'] as String? ?? ''
        ..date = DateTime.parse(m['date'] as String)
        ..chargeDate = _parseDate(m['chargeDate'] as String?)
        ..note = m['note'] as String? ?? ''
        ..accountId = m['accountId'] as int? ?? 0
        ..toAccountId = m['toAccountId'] as int?
        ..categoryId = m['categoryId'] as int?
        ..recurringRuleId = m['recurringRuleId'] as int?
        ..receiptId = m['receiptId'] as int?,
      m);

  Map<String, dynamic> _recurringToMap(RecurringRule r) => {
        'id': r.id,
        ..._syncToMap(r),
        'name': r.name,
        'type': r.type.name,
        'amountCents': r.amountCents,
        'concept': r.concept,
        'frequency': r.frequency.name,
        'interval': r.interval,
        'nextDate': r.nextDate.toIso8601String(),
        'endDate': r.endDate?.toIso8601String(),
        'active': r.active,
        'notifyEnabled': r.notifyEnabled,
        'notifyDaysBefore': r.notifyDaysBefore,
        'destinationUuid': r.destinationUuid,
        'notifyHour': r.notifyHour,
        'notifyMinute': r.notifyMinute,
        'accountId': r.accountId,
        'categoryId': r.categoryId,
      };

  RecurringRule _recurringFromMap(Map<String, dynamic> m) => _withSync(
      RecurringRule()
        ..id = m['id'] as int
        ..name = m['name'] as String? ?? ''
        ..type = enumByName(TransactionType.values, m['type'] as String?,
            TransactionType.expense)
        ..amountCents = m['amountCents'] as int? ?? 0
        ..concept = m['concept'] as String? ?? ''
        ..frequency = enumByName(RecurringFrequency.values,
            m['frequency'] as String?, RecurringFrequency.monthly)
        ..interval = m['interval'] as int? ?? 1
        ..nextDate = DateTime.parse(m['nextDate'] as String)
        ..endDate =
            m['endDate'] == null ? null : DateTime.parse(m['endDate'] as String)
        ..active = m['active'] as bool? ?? true
        ..notifyEnabled = m['notifyEnabled'] as bool? ?? false
        ..destinationUuid = m['destinationUuid'] as String?
        ..notifyDaysBefore = m['notifyDaysBefore'] as int? ?? 0
        ..notifyHour = m['notifyHour'] as int? ?? 9
        ..notifyMinute = m['notifyMinute'] as int? ?? 0
        ..accountId = m['accountId'] as int? ?? 0
        ..categoryId = m['categoryId'] as int?,
      m);

  Map<String, dynamic> _receiptToMap(Receipt r) => {
        'id': r.id,
        ..._syncToMap(r),
        'imagePath': r.imagePath,
        'merchant': r.merchant,
        'totalCents': r.totalCents,
        'date': r.date.toIso8601String(),
        'rawText': r.rawText,
        'categoryId': r.categoryId,
        'accountId': r.accountId,
        'transactionId': r.transactionId,
      };

  Receipt _receiptFromMap(Map<String, dynamic> m) => _withSync(
      Receipt()
        ..id = m['id'] as int
        ..imagePath = m['imagePath'] as String? ?? ''
        ..merchant = m['merchant'] as String? ?? ''
        ..totalCents = m['totalCents'] as int? ?? 0
        ..date = DateTime.parse(m['date'] as String)
        ..rawText = m['rawText'] as String? ?? ''
        ..categoryId = m['categoryId'] as int?
        ..accountId = m['accountId'] as int?
        ..transactionId = m['transactionId'] as int?,
      m);

  Map<String, dynamic> _goalToMap(Goal g) => {
        'id': g.id,
        ..._syncToMap(g),
        'name': g.name,
        'targetCents': g.targetCents,
        'currentCents': g.currentCents,
        'savingsAccountUuid': g.savingsAccountUuid,
        'iconName': g.iconName,
        'colorValue': g.colorValue,
        'deadline': g.deadline?.toIso8601String(),
        'monthlyContributionCents': g.monthlyContributionCents,
        'planMode': g.planMode,
        'sortOrder': g.sortOrder,
      };

  Goal _goalFromMap(Map<String, dynamic> m) => _withSync(
      Goal()
        ..id = m['id'] as int
        ..name = m['name'] as String? ?? ''
        ..targetCents = m['targetCents'] as int? ?? 0
        ..savingsAccountUuid = m['savingsAccountUuid'] as String?
        ..currentCents = m['currentCents'] as int? ?? 0
        ..iconName = m['iconName'] as String? ?? 'flag'
        ..colorValue = m['colorValue'] as int? ?? 0xFF4CAF50
        ..deadline = m['deadline'] == null
            ? null
            : DateTime.parse(m['deadline'] as String)
        ..monthlyContributionCents = m['monthlyContributionCents'] as int? ?? 0
        ..planMode = m['planMode'] as String? ?? 'contribution'
        ..sortOrder = m['sortOrder'] as int? ?? 0,
      m);

  Map<String, dynamic>? _settingsToMap(AppSettings? s) {
    if (s == null) return null;
    return {
      'themeMode': s.themeMode,
      'dynamicColor': s.dynamicColor,
      'amoled': s.amoled,
      'seedColorValue': s.seedColorValue,
      'enabledModules': s.enabledModules,
      'dashboardCards': s.dashboardCards,
      'totalBalanceAccountIds': s.totalBalanceAccountIds,
      'accountsCardIds': s.accountsCardIds,
      'balanceSubtotals': s.balanceSubtotals,
      'navSections': s.navSections,
      'alwaysShowNavLabels': s.alwaysShowNavLabels,
      'hideAmounts': s.hideAmounts,
      'dataVersion': s.dataVersion,
    };
  }

  /// Aplica los ajustes del backup **sobre la fila existente**, tocando SOLO las
  /// claves que exporta `_settingsToMap`. Es deliberado: los ajustes locales que
  /// no viajan en el backup (identidad de sync `syncDeviceId`, config del
  /// servidor, reglas de pago, credenciales y estado de las copias en la nube…)
  /// deben sobrevivir a una importación. Construir un `AppSettings()` nuevo los
  /// reseteaba a sus valores por defecto en silencio: perder `syncDeviceId`
  /// reasignaba la identidad frente a los peers, y una restauración desde la
  /// nube llegaba a apagar las propias copias y borrar la contraseña de
  /// Nextcloud justo cuando más se confía en ellas.
  void _applySettingsFromMap(AppSettings s, Map<String, dynamic> m) {
    s
      ..themeMode = m['themeMode'] as String? ?? 'system'
      ..dynamicColor = m['dynamicColor'] as bool? ?? true
      ..amoled = m['amoled'] as bool? ?? true
      ..seedColorValue = m['seedColorValue'] as int? ?? 0xFF2196F3
      ..enabledModules =
          (m['enabledModules'] as List<dynamic>? ?? []).cast<String>().toList()
      ..dashboardCards =
          (m['dashboardCards'] as List<dynamic>? ?? []).cast<String>().toList()
      ..totalBalanceAccountIds =
          (m['totalBalanceAccountIds'] as List<dynamic>? ?? [])
              .cast<int>()
              .toList()
      ..accountsCardIds =
          (m['accountsCardIds'] as List<dynamic>? ?? []).cast<int>().toList()
      ..balanceSubtotals = (m['balanceSubtotals'] as List<dynamic>? ?? [])
          .cast<String>()
          .toList()
      ..alwaysShowNavLabels = m['alwaysShowNavLabels'] as bool? ?? false
      ..hideAmounts = m['hideAmounts'] as bool? ?? false;
    final nav = (m['navSections'] as List<dynamic>?)?.cast<String>().toList();
    if (nav != null && nav.isNotEmpty) s.navSections = nav;
  }
}

final backupServiceProvider = Provider<BackupService>(
  (ref) => BackupService(ref.watch(isarProvider)),
);

class CopiaPreparada {
  CopiaPreparada._(this.fecha, this.cuentas, this.categorias, this.movimientos,
      this.reglas, this.tickets, this.objetivos, this.ajustes);
  final DateTime? fecha;
  final List<Account> cuentas;
  final List<Category> categorias;
  final List<TransactionModel> movimientos;
  final List<RecurringRule> reglas;
  final List<Receipt> tickets;
  final List<Goal> objetivos;
  final Registro? ajustes;

  Map<String, int> get recuentos => {
        'accounts': cuentas.where((e) => e.deletedAt == null).length,
        'categories': categorias.where((e) => e.deletedAt == null).length,
        'transactions': movimientos.where((e) => e.deletedAt == null).length,
        'recurringRules': reglas.where((e) => e.deletedAt == null).length,
        'receipts': tickets.where((e) => e.deletedAt == null).length,
        'goals': objetivos.where((e) => e.deletedAt == null).length,
      };
}

class InstantaneaLocal {
  InstantaneaLocal._(this.fecha, this._json, this.datos);
  final DateTime fecha;
  final String _json;
  final CopiaPreparada datos;
}

class Restauracion {
  Restauracion._(this.anterior, this.nueva, this.comercios);
  final InstantaneaLocal anterior;
  final CopiaPreparada nueva;
  final List<MerchantRule>? comercios;
}

final recuperacionProvider = StreamProvider<CopiaPreparada?>((ref) {
  final db = ref.watch(isarProvider);
  final servicio = ref.watch(backupServiceProvider);
  return db.bloquesLocales
      .filter()
      .claveEqualTo(AlmacenLocal.respaldo)
      .watchLazy(fireImmediately: true)
      .asyncMap((_) async {
    final json = await AlmacenLocal(db).leer(AlmacenLocal.respaldo);
    return json == null ? null : servicio.preparar(json);
  });
});
