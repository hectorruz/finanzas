import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isar_community/isar.dart';

import '../../core/db/isar_provider.dart';
import '../../core/planning/charge_date_planner.dart';
import '../../core/sync/sync_stamp.dart';
import '../revision_registro.dart';
import '../models/account.dart';
import '../models/enums.dart';
import '../models/transaction.dart';
import 'account_repository.dart';
import 'lookups.dart';

/// Criterios de filtrado y ordenación de movimientos (filtros "tipo Excel").
class TransactionFilter {
  final DateTime? from;
  final DateTime? to;
  final Set<TransactionType> types;
  final Set<int> accountIds;
  final Set<int> categoryIds;
  final int? minCents;
  final int? maxCents;
  final String query;
  final TransactionSort sort;

  const TransactionFilter({
    this.from,
    this.to,
    this.types = const {},
    this.accountIds = const {},
    this.categoryIds = const {},
    this.minCents,
    this.maxCents,
    this.query = '',
    this.sort = TransactionSort.dateDesc,
  });

  bool get isEmpty =>
      from == null &&
      to == null &&
      types.isEmpty &&
      accountIds.isEmpty &&
      categoryIds.isEmpty &&
      minCents == null &&
      maxCents == null &&
      query.trim().isEmpty;

  static const _sinCambios = Object();

  TransactionFilter copyWith({
    DateTime? from,
    DateTime? to,
    Set<TransactionType>? types,
    Set<int>? accountIds,
    Set<int>? categoryIds,
    Object? minCents = _sinCambios,
    Object? maxCents = _sinCambios,
    String? query,
    TransactionSort? sort,
    bool clearDates = false,
    bool clearAmounts = false,
  }) {
    return TransactionFilter(
      from: clearDates ? null : (from ?? this.from),
      to: clearDates ? null : (to ?? this.to),
      types: types ?? this.types,
      accountIds: accountIds ?? this.accountIds,
      categoryIds: categoryIds ?? this.categoryIds,
      minCents: clearAmounts
          ? null
          : (minCents == _sinCambios ? this.minCents : minCents as int?),
      maxCents: clearAmounts
          ? null
          : (maxCents == _sinCambios ? this.maxCents : maxCents as int?),
      query: query ?? this.query,
      sort: sort ?? this.sort,
    );
  }
}

enum TransactionSort { dateDesc, dateAsc, amountDesc, amountAsc }

class LoteInvalido extends StateError {
  LoteInvalido(String motivo, this.ids)
      : super('$motivo Movimientos: ${ids.join(", ")}.');
  final List<int> ids;
}

List<int> transferenciasCirculares(
        Iterable<TransactionModel> filas, int cuenta) =>
    [
      for (final t in filas)
        if (t.type == TransactionType.transfer && t.toAccountId == cuenta) t.id,
    ];

class TransactionRepository {
  TransactionRepository(this._isar);
  final Isar _isar;

  Stream<void> get changes =>
      _isar.transactions.watchLazy(fireImmediately: true);

  Future<TransactionModel?> getById(int id) => _isar.transactions.get(id);

  /// Busca también tombstones: los reintentos de borrado desde Wear OS deben
  /// poder reconocer que el comando ya se aplicó.
  Future<TransactionModel?> getByUuid(String uuid) =>
      _isar.transactions.filter().uuidEqualTo(uuid).findFirst();

  Future<int> save(TransactionModel txn, {String? revision}) =>
      _isar.writeTxn(() => guardarEnTxn(txn, revision: revision));

  Future<int> guardarEnTxn(TransactionModel txn, {String? revision}) async {
    if (revision != null) {
      comprobarRevision(await _isar.transactions.get(txn.id), revision);
    }
    final previous = txn.id == Isar.autoIncrement
        ? null
        : await _isar.transactions.get(txn.id);
    final relevantChange = previous == null ||
        previous.type != txn.type ||
        previous.accountId != txn.accountId ||
        previous.date.millisecondsSinceEpoch != txn.date.millisecondsSinceEpoch;

    // No recalcular al editar concepto/importe/categoría/nota: así activar el
    // ajuste de una cuenta nunca altera gastos históricos de forma indirecta.
    if (relevantChange) {
      txn.chargeDate = await _plannedChargeDate(txn);
    } else {
      txn.chargeDate = previous.chargeDate;
    }
    stampForSave(txn);
    return _isar.transactions.put(txn);
  }

  Future<DateTime?> _plannedChargeDate(TransactionModel txn) async {
    final account = await _isar.accounts.get(txn.accountId);
    return plannedChargeDate(
      type: txn.type,
      expenseDate: txn.date,
      accountType: account?.type ?? AccountType.bank,
      chargeExpensesNextCalendarDay:
          account?.chargeExpensesNextBusinessDay ?? false,
    );
  }

  /// Borrado lógico (tombstone): marca [deletedAt] en vez de borrar físicamente,
  /// para que el borrado se propague en la sincronización y no "resucite".
  Future<void> delete(int id, {String? revision}) {
    return _isar.writeTxn(() async {
      final t = await _isar.transactions.get(id);
      comprobarRevision(t, revision);
      if (t == null) return;
      stampForDelete(t);
      await _isar.transactions.put(t);
    });
  }

  Future<void> deleteMany(List<int> ids, {Map<String, dynamic>? revisiones}) {
    return _isar.writeTxn(() async {
      final now = DateTime.now();
      for (final id in ids) {
        final t = await _isar.transactions.get(id);
        comprobarRevision(t, revisiones?['$id'] as String?);
        if (t == null) continue;
        stampForDelete(t, now: now);
        await _isar.transactions.put(t);
      }
    });
  }

  /// Actualiza en lote la categoría de varios movimientos (edición tipo Excel).
  Future<void> bulkSetCategory(List<int> ids, int? categoryId,
      {Map<String, dynamic>? revisiones}) async {
    await _isar.writeTxn(() async {
      final now = DateTime.now();
      for (final id in ids) {
        final t = await _isar.transactions.get(id);
        comprobarRevision(t, revisiones?['$id'] as String?);
        if (t == null) continue;
        t.categoryId = categoryId;
        stampForSave(t, now: now);
        await _isar.transactions.put(t);
      }
    });
  }

  /// Mueve en lote varios movimientos a otra cuenta.
  Future<void> bulkSetAccount(List<int> ids, int accountId,
      {Map<String, dynamic>? revisiones}) async {
    await _isar.writeTxn(() async {
      final account = await _isar.accounts.get(accountId);
      if (account == null || account.deletedAt != null || account.archived) {
        throw LoteInvalido('La cuenta elegida ya no está disponible.', ids);
      }
      final filas = <TransactionModel>[];
      for (final id in ids.toSet()) {
        final t = await _isar.transactions.get(id);
        comprobarRevision(t, revisiones?['$id'] as String?);
        if (t == null || t.deletedAt != null) {
          throw LoteInvalido('El movimiento ya no existe.', [id]);
        }
        filas.add(t);
      }
      final invalidas = transferenciasCirculares(filas, accountId);
      if (invalidas.isNotEmpty) {
        throw LoteInvalido('Origen y destino deben ser distintos.', invalidas);
      }
      final now = DateTime.now();
      for (final t in filas) {
        if (t.accountId == accountId) continue;
        t.accountId = accountId;
        t.chargeDate = plannedChargeDate(
          type: t.type,
          expenseDate: t.date,
          accountType: account.type,
          chargeExpensesNextCalendarDay: account.chargeExpensesNextBusinessDay,
        );
        stampForSave(t, now: now);
        await _isar.transactions.put(t);
      }
    });
  }

  Future<List<TransactionModel>> recent({int limit = 10}) async {
    final all = await _isar.transactions.filter().deletedAtIsNull().findAll();
    all.sort((a, b) => b.effectiveDate.compareTo(a.effectiveDate));
    return all.take(limit).toList();
  }

  /// Aplica un [TransactionFilter]. El rango de fechas, tipo e importe se
  /// resuelven en Isar; búsqueda de texto, cuenta y categoría se afinan en
  /// memoria (el conjunto de datos personal es pequeño).
  ///
  /// La búsqueda de texto ([TransactionFilter.query]) coincide con el concepto y
  /// la nota, y —si se pasan [accountNames]/[categoryNames] (mapas id → nombre)—
  /// también con el nombre de la cuenta (origen o destino) y de la categoría.
  Future<List<TransactionModel>> query(
    TransactionFilter f, {
    Map<int, String> accountNames = const {},
    Map<int, String> categoryNames = const {},
  }) async {
    final all = await _isar.transactions.filter().deletedAtIsNull().findAll();
    final query = f.query.trim().toLowerCase();

    bool matchesText(TransactionModel t) {
      if (t.concept.toLowerCase().contains(query)) return true;
      if (t.note.toLowerCase().contains(query)) return true;
      final cat = t.categoryId == null ? null : categoryNames[t.categoryId];
      if (cat != null && cat.toLowerCase().contains(query)) return true;
      final acc = accountNames[t.accountId];
      if (acc != null && acc.toLowerCase().contains(query)) return true;
      final toAcc = t.toAccountId == null ? null : accountNames[t.toAccountId];
      if (toAcc != null && toAcc.toLowerCase().contains(query)) return true;
      return false;
    }

    final filtered = all.where((t) {
      if (f.from != null && t.effectiveDate.isBefore(f.from!)) return false;
      if (f.to != null && t.effectiveDate.isAfter(f.to!)) return false;
      if (f.types.isNotEmpty && !f.types.contains(t.type)) return false;
      if (f.accountIds.isNotEmpty &&
          !f.accountIds.contains(t.accountId) &&
          !(t.toAccountId != null && f.accountIds.contains(t.toAccountId))) {
        return false;
      }
      if (f.categoryIds.isNotEmpty &&
          (t.categoryId == null || !f.categoryIds.contains(t.categoryId))) {
        return false;
      }
      if (f.minCents != null && t.amountCents < f.minCents!) return false;
      if (f.maxCents != null && t.amountCents > f.maxCents!) return false;
      if (query.isNotEmpty && !matchesText(t)) return false;
      return true;
    }).toList();

    switch (f.sort) {
      case TransactionSort.dateDesc:
        filtered.sort((a, b) => b.effectiveDate.compareTo(a.effectiveDate));
      case TransactionSort.dateAsc:
        filtered.sort((a, b) => a.effectiveDate.compareTo(b.effectiveDate));
      case TransactionSort.amountDesc:
        filtered.sort((a, b) => b.amountCents.compareTo(a.amountCents));
      case TransactionSort.amountAsc:
        filtered.sort((a, b) => a.amountCents.compareTo(b.amountCents));
    }
    return filtered;
  }

  /// Suma los movimientos en el rango [from, to), para comparativas.
  Future<({int income, int expense})> totalsBetween(
    DateTime from,
    DateTime to,
  ) async {
    final txns = (await _isar.transactions.filter().deletedAtIsNull().findAll())
        .where((t) =>
            !t.effectiveDate.isBefore(from) && t.effectiveDate.isBefore(to));
    var income = 0;
    var expense = 0;
    for (final t in txns) {
      if (t.type == TransactionType.income) income += t.amountCents;
      if (t.type == TransactionType.expense) expense += t.amountCents;
    }
    return (income: income, expense: expense);
  }
}

final transactionRepositoryProvider = Provider<TransactionRepository>(
  (ref) => TransactionRepository(ref.watch(isarProvider)),
);

/// Filtro activo de la pantalla de movimientos.
final transactionFilterProvider =
    StateProvider<TransactionFilter>((ref) => const TransactionFilter());

/// Lista de movimientos filtrada y reactiva.
final filteredTransactionsProvider =
    FutureProvider<List<TransactionModel>>((ref) async {
  ref.watch(transactionsChangedProvider);
  final filter = ref.watch(transactionFilterProvider);
  // Mapas id → nombre para que la búsqueda de texto también coincida con el
  // nombre de la cuenta/categoría (reactivo a renombrados vía los lookups).
  final accountNames = {
    for (final e in ref.watch(accountsByIdProvider).entries) e.key: e.value.name
  };
  final categoryNames = {
    for (final e in ref.watch(categoriesByIdProvider).entries)
      e.key: e.value.name
  };
  return ref.watch(transactionRepositoryProvider).query(
        filter,
        accountNames: accountNames,
        categoryNames: categoryNames,
      );
});

/// Últimos movimientos para el dashboard.
final recentTransactionsProvider =
    FutureProvider<List<TransactionModel>>((ref) async {
  ref.watch(transactionsChangedProvider);
  return ref.watch(transactionRepositoryProvider).recent(limit: 8);
});

/// Movimiento individual por id, reactivo (se refresca al volver del editor).
final transactionByIdProvider =
    FutureProvider.family<TransactionModel?, int>((ref, id) async {
  ref.watch(transactionsChangedProvider);
  return ref.watch(transactionRepositoryProvider).getById(id);
});
