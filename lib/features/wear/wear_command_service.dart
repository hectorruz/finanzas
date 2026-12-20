import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:isar_community/isar.dart';

import '../../data/models/account.dart';
import '../../data/models/app_settings.dart';
import '../../data/models/category.dart';
import '../../data/models/enums.dart';
import '../../data/models/transaction.dart';
import '../../data/repositories/account_repository.dart';
import '../../data/repositories/category_repository.dart';
import '../../data/repositories/transaction_repository.dart';
import 'wear_protocol.dart';

/// Aplica comandos del reloj sobre la BD autoritativa del móvil.
///
/// Cada comando devuelve un resultado visible. Los errores temporales se
/// distinguen de los definitivos para que el puente nativo conserve el comando
/// y pueda reintentarlo al recuperar la conexión.
class WearCommandService {
  WearCommandService(this._isar)
      : _accounts = AccountRepository(_isar),
        _categories = CategoryRepository(_isar),
        _transactions = TransactionRepository(_isar);

  final Isar _isar;
  final AccountRepository _accounts;
  final CategoryRepository _categories;
  final TransactionRepository _transactions;

  Future<List<WearCommandResult>> processEncodedCommands(
    Iterable<String> encoded,
  ) async {
    final results = <WearCommandResult>[];
    for (final raw in encoded) {
      String commandId = '';
      String transactionUuid = '';
      try {
        final decoded = jsonDecode(raw);
        if (decoded is! Map) {
          throw const FormatException('JSON no es un objeto');
        }
        final json = Map<String, dynamic>.from(decoded);
        commandId = json['commandId'] as String? ?? '';
        final txJson = json['transaction'];
        if (txJson is Map) {
          transactionUuid = txJson['uuid'] as String? ?? '';
        }
        final command = WearCommand.fromJson(json);
        results.add(await process(command));
      } on FormatException catch (error) {
        results.add(WearCommandResult(
          commandId: commandId,
          transactionUuid: transactionUuid,
          status: WearResultStatus.invalid,
          message: error.message,
        ));
      } catch (error, stack) {
        debugPrint('WearCommandService: $error\n$stack');
        results.add(WearCommandResult(
          commandId: commandId,
          transactionUuid: transactionUuid,
          status: WearResultStatus.retryableError,
          message: 'No se pudo procesar el movimiento; se reintentará',
        ));
      }
    }
    return results;
  }

  Future<WearCommandResult> process(WearCommand command) async {
    final input = command.transaction;
    if (input.uuid.isEmpty) return _invalid(command, 'Falta el UUID');

    if (command.operation == WearOperation.delete) {
      return _delete(command);
    }

    final resolved = await _resolve(input);
    if (resolved.error != null) return _invalid(command, resolved.error!);
    final existing = await _transactions.getByUuid(input.uuid);
    final desired = _DesiredTransaction(
      fecha: fechaEdicionWear(input.date,
          command.operation == WearOperation.update ? existing?.date : null),
      input: input,
      accountId: resolved.account!.id,
      toAccountId: resolved.toAccount?.id,
      categoryId: resolved.category?.id,
    );

    if (command.operation == WearOperation.create) {
      if (existing != null) {
        if (existing.deletedAt == null && desired.equals(existing)) {
          return _applied(command, 'El movimiento ya estaba guardado');
        }
        return _conflict(command, 'Ya existe otro movimiento con ese UUID');
      }
      final transaction = TransactionModel()..uuid = input.uuid;
      desired.applyTo(transaction);
      await _transactions.save(transaction);
      return _applied(command, 'Movimiento guardado');
    }

    if (existing == null || existing.deletedAt != null) {
      return _notFound(command);
    }
    // Un reintento cuyo primer resultado se perdió no debe convertirse en
    // conflicto solo porque save() ya actualizó updatedAt.
    if (desired.equals(existing)) {
      return _applied(command, 'El cambio ya estaba aplicado');
    }
    if (!_sameInstant(existing.updatedAt, command.baseUpdatedAt!)) {
      return _conflict(
        command,
        'El movimiento cambió en el móvil; actualiza antes de editarlo',
      );
    }
    desired.applyTo(existing);
    await _transactions.save(existing);
    return _applied(command, 'Movimiento actualizado');
  }

  Future<WearCommandResult> _delete(WearCommand command) async {
    final existing = await _transactions.getByUuid(command.transaction.uuid);
    if (existing == null) return _notFound(command);
    if (existing.deletedAt != null) {
      return _applied(command, 'El movimiento ya estaba borrado');
    }
    if (!_sameInstant(existing.updatedAt, command.baseUpdatedAt!)) {
      return _conflict(
        command,
        'El movimiento cambió en el móvil; actualiza antes de borrarlo',
      );
    }
    await _transactions.delete(existing.id);
    return _applied(command, 'Movimiento borrado');
  }

  Future<_ResolvedReferences> _resolve(WearTransactionInput input) async {
    if (input.amountCents <= 0) {
      return const _ResolvedReferences(error: 'El importe debe ser positivo');
    }
    if (input.accountUuid.isEmpty) {
      return const _ResolvedReferences(error: 'Selecciona una cuenta');
    }
    final account = await _accounts.getByUuid(input.accountUuid);
    if (account == null || account.deletedAt != null) {
      return const _ResolvedReferences(error: 'La cuenta ya no existe');
    }

    Account? toAccount;
    Category? category;
    if (input.type == TransactionType.transfer) {
      final toUuid = input.toAccountUuid;
      if (toUuid == null) {
        return const _ResolvedReferences(
          error: 'Selecciona una cuenta destino',
        );
      }
      toAccount = await _accounts.getByUuid(toUuid);
      if (toAccount == null || toAccount.deletedAt != null) {
        return const _ResolvedReferences(
          error: 'La cuenta destino ya no existe',
        );
      }
      if (toAccount.id == account.id) {
        return const _ResolvedReferences(
          error: 'Las cuentas de una transferencia deben ser distintas',
        );
      }
    } else if (input.categoryUuid != null) {
      category = await _categories.getByUuid(input.categoryUuid!);
      if (category == null || category.deletedAt != null) {
        return const _ResolvedReferences(error: 'La categoría ya no existe');
      }
      final expected = input.type == TransactionType.income
          ? CategoryKind.income
          : CategoryKind.expense;
      if (category.kind != expected) {
        return const _ResolvedReferences(
          error: 'La categoría no corresponde al tipo de movimiento',
        );
      }
    }
    return _ResolvedReferences(
      account: account,
      toAccount: toAccount,
      category: category,
    );
  }

  /// Snapshot autocontenido para que el reloj no dependa de ids locales.
  Future<Map<String, dynamic>> buildSnapshot() async {
    final accounts = await _accounts.all(includeArchived: true);
    final categories = await _isar.categories
        .filter()
        .deletedAtIsNull()
        .sortBySortOrder()
        .findAll();
    final transactions = await _transactions.recent(
      limit: kWearSnapshotMovementLimit,
    );
    final settings = await _isar.settings.get(0) ?? AppSettings();

    final accountById = {for (final account in accounts) account.id: account};
    final categoryById = {
      for (final category in categories) category.id: category
    };

    return {
      'version': kWearProtocolVersion,
      'generatedAt': DateTime.now().toUtc().toIso8601String(),
      'appearance': {
        'seedColorValue': settings.seedColorValue,
        'dynamicColor': settings.dynamicColor,
        'amoled': settings.amoled,
        'themeMode': settings.themeMode,
      },
      'accounts': [
        for (final account in accounts)
          {
            'uuid': account.uuid,
            'name': account.name,
            'currency': account.currency,
            'archived': account.archived,
            'sortOrder': account.sortOrder,
          },
      ],
      'categories': [
        for (final category in categories)
          {
            'uuid': category.uuid,
            'name': categoryFullName(category.id, categoryById),
            'kind': category.kind.name,
            'sortOrder': category.sortOrder,
          },
      ],
      'transactions': [
        for (final transaction in transactions)
          _transactionJson(transaction, accountById, categoryById),
      ],
    };
  }

  Map<String, dynamic> _transactionJson(
    TransactionModel transaction,
    Map<int, Account> accounts,
    Map<int, Category> categories,
  ) {
    final account = accounts[transaction.accountId];
    final toAccount = accounts[transaction.toAccountId];
    final category = categories[transaction.categoryId];
    return {
      'uuid': transaction.uuid,
      'updatedAt': transaction.updatedAt.toUtc().toIso8601String(),
      'type': transaction.type.name,
      'amountCents': transaction.amountCents,
      'concept': transaction.concept,
      'date': transaction.date.toUtc().toIso8601String(),
      'chargeDate': transaction.chargeDate?.toUtc().toIso8601String(),
      'note': transaction.note,
      'accountUuid': account?.uuid ?? '',
      'accountName': account?.name ?? 'Cuenta no disponible',
      'currency': account?.currency ?? 'EUR',
      'toAccountUuid': toAccount?.uuid,
      'toAccountName': toAccount?.name,
      'categoryUuid': category?.uuid,
      'categoryName':
          category == null ? null : categoryFullName(category.id, categories),
    };
  }

  bool _sameInstant(DateTime a, DateTime b) =>
      a.millisecondsSinceEpoch == b.millisecondsSinceEpoch;

  WearCommandResult _applied(WearCommand c, String message) =>
      _result(c, WearResultStatus.applied, message);
  WearCommandResult _invalid(WearCommand c, String message) =>
      _result(c, WearResultStatus.invalid, message);
  WearCommandResult _conflict(WearCommand c, String message) =>
      _result(c, WearResultStatus.conflict, message);
  WearCommandResult _notFound(WearCommand c) =>
      _result(c, WearResultStatus.notFound, 'El movimiento ya no existe');

  WearCommandResult _result(
    WearCommand command,
    WearResultStatus status,
    String message,
  ) =>
      WearCommandResult(
        commandId: command.commandId,
        transactionUuid: command.transaction.uuid,
        status: status,
        message: message,
      );
}

class _ResolvedReferences {
  const _ResolvedReferences({
    this.account,
    this.toAccount,
    this.category,
    this.error,
  });

  final Account? account;
  final Account? toAccount;
  final Category? category;
  final String? error;
}

/// Los relojes v1 anteriores siempre enviaban la medianoche local. El editor
/// permite cambiar el día, pero no la hora.
DateTime fechaEdicionWear(DateTime recibida, DateTime? anterior) {
  if (anterior == null) return recibida;
  final dia = recibida.toLocal();
  final original = anterior.toLocal();
  if (dia.year == original.year &&
      dia.month == original.month &&
      dia.day == original.day) {
    return anterior;
  }
  if (dia == DateTime(dia.year, dia.month, dia.day)) {
    return DateTime(
        dia.year,
        dia.month,
        dia.day,
        original.hour,
        original.minute,
        original.second,
        original.millisecond,
        original.microsecond);
  }
  return recibida;
}

class _DesiredTransaction {
  final DateTime fecha;
  const _DesiredTransaction({
    required this.fecha,
    required this.input,
    required this.accountId,
    required this.toAccountId,
    required this.categoryId,
  });

  final WearTransactionInput input;
  final int accountId;
  final int? toAccountId;
  final int? categoryId;

  void applyTo(TransactionModel target) {
    target
      ..type = input.type
      ..amountCents = input.amountCents
      ..concept = input.concept
      ..date = fecha
      ..note = input.note
      ..accountId = accountId
      ..toAccountId =
          input.type == TransactionType.transfer ? toAccountId : null
      ..categoryId = input.type == TransactionType.transfer ? null : categoryId;
  }

  bool equals(TransactionModel target) =>
      target.type == input.type &&
      target.amountCents == input.amountCents &&
      target.concept == input.concept &&
      target.date.millisecondsSinceEpoch == fecha.millisecondsSinceEpoch &&
      target.note == input.note &&
      target.accountId == accountId &&
      target.toAccountId ==
          (input.type == TransactionType.transfer ? toAccountId : null) &&
      target.categoryId ==
          (input.type == TransactionType.transfer ? null : categoryId);
}
