import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isar_community/isar.dart';

import '../../core/db/isar_provider.dart';
import '../../core/planning/fechas_civiles.dart';
import '../../core/planning/charge_date_planner.dart';
import '../../core/planning/recurring_occurrence_identity.dart';
import '../../core/sync/sync_stamp.dart';
import '../revision_registro.dart';
import '../../core/planning/goal_planning.dart';
import '../models/goal.dart';
import 'account_repository.dart';
import 'validez_recurrentes.dart';
import '../models/account.dart';
import '../models/enums.dart';
import '../models/recurring_rule.dart';
import '../models/transaction.dart';

class RecurringRepository {
  RecurringRepository(this._isar);
  final Isar _isar;

  Stream<List<RecurringRule>> watchAll() {
    return _isar.recurringRules
        .filter()
        .deletedAtIsNull()
        .sortByNextDate()
        .watch(fireImmediately: true);
  }

  Future<int> save(RecurringRule rule,
      {String? revision, bool fechaRevisada = false}) {
    stampForSave(rule);
    return _isar.writeTxn(() async {
      if (revision != null) {
        comprobarRevision(await _isar.recurringRules.get(rule.id), revision);
      }
      final previa = await _isar.recurringRules.get(rule.id);
      if (rule.active) {
        final origen = await _isar.accounts.get(rule.accountId);
        final destino = rule.destinationUuid == null
            ? null
            : await _isar.accounts
                .filter()
                .uuidEqualTo(rule.destinationUuid!)
                .findFirst();
        final motivo = motivoRegla(rule, origen, destino);
        if (motivo != null) throw StateError(motivo);
        if (previa?.motivoPausa != null && !fechaRevisada) {
          throw StateError(
              'Revisa la próxima fecha antes de reactivar la regla.');
        }
        rule.motivoPausa = null;
      } else {
        rule.motivoPausa = previa?.motivoPausa;
      }
      rule.diaPreferido = previa == null ||
              diasEntre(previa.nextDate, rule.nextDate) != 0 ||
              previa.frequency != rule.frequency
          ? rule.nextDate.day
          : previa.diaPreferido ?? previa.nextDate.day;
      rule.origenPendienteUuid = null;
      return _isar.recurringRules.put(rule);
    });
  }

  /// Borrado lógico (tombstone) para que se propague en la sincronización.
  Future<void> delete(int id, {String? revision}) {
    return _isar.writeTxn(() async {
      final rule = await _isar.recurringRules.get(id);
      comprobarRevision(rule, revision);
      if (rule == null) return;
      stampForDelete(rule);
      await _isar.recurringRules.put(rule);
    });
  }

  /// Genera los movimientos pendientes de todas las reglas activas hasta [now].
  ///
  /// Devuelve cuántos movimientos se crearon. Es idempotente: cada llamada solo
  /// genera las ocurrencias cuya `nextDate` ya ha pasado, avanzando la regla.
  Future<int> materializeDue([DateTime? now]) async {
    final today = now ?? DateTime.now();
    var created = 0;

    await _isar.writeTxn(() async {
      await revisarReglasEnTxn(_isar);
      final rules = await _isar.recurringRules
          .filter()
          .deletedAtIsNull()
          .activeEqualTo(true)
          .findAll();
      final accounts = {
        for (final account in await _isar.accounts.where().findAll())
          account.id: account,
      };

      final destinos = {
        for (final a in accounts.values)
          if (a.deletedAt == null && !a.archived) a.uuid: a
      };
      final objetivos = {
        for (final g in await _isar.goals.filter().deletedAtIsNull().findAll())
          if (g.savingsAccountUuid != null) g.savingsAccountUuid!: g
      };
      final saldos = AccountRepository(_isar);
      for (final rule in rules) {
        if (rule.origenPendienteUuid != null) continue;
        final transferencia = rule.type == TransactionType.transfer;
        final destino = transferencia ? destinos[rule.destinationUuid] : null;
        if (transferencia && destino == null && rule.destinationUuid != null) {
          continue;
        }
        final objetivo = transferencia ? objetivos[rule.destinationUuid] : null;
        final origen = accounts[rule.accountId];
        // Una sincronización parcial puede traer la regla antes que la meta.
        // No propagar una pausa por una referencia todavía no recibida.
        if (transferencia && rule.destinationUuid != null && objetivo == null) {
          final eliminada = await _isar.goals
              .filter()
              .savingsAccountUuidEqualTo(rule.destinationUuid)
              .deletedAtIsNotNull()
              .findFirst();
          if (eliminada == null && destino != null) continue;
        }
        if (transferencia &&
            (destino == null ||
                objetivo == null ||
                origen == null ||
                origen.deletedAt != null ||
                origen.archived ||
                destino.id == origen.id ||
                rule.amountCents <= 0 ||
                rule.interval <= 0)) {
          rule
            ..active = false
            ..motivoPausa = objetivo == null
                ? 'Objetivo no disponible'
                : 'Transferencia inválida';
        }
        var next = rule.nextDate;
        // Límite de seguridad para evitar bucles infinitos por datos erróneos.
        var guard = 0;
        while (rule.active && diasEntre(next, today) >= 0 && guard < 1000) {
          final fin = rule.endDate;
          if (fin != null && diasEntre(fin, next) > 0) break;
          rule.diaPreferido ??= rule.nextDate.day;

          final occurrenceUuid = recurringOccurrenceUuid(
            recurringRuleUuid: rule.uuid,
            occurrence: next,
          );
          final alreadyMaterialized = await _isar.transactions
              .filter()
              .uuidEqualTo(occurrenceUuid)
              .findFirst();
          if (alreadyMaterialized != null) {
            next = rule.advance(next);
            guard++;
            continue;
          }

          var importe = rule.amountCents;
          if (destino != null && objetivo != null) {
            final saldo = await saldos.balanceCents(destino.id, asOf: today);
            importe = aporteObjetivo(importe, saldo, objetivo.targetCents);
            if (saldo + importe >= objetivo.targetCents) rule.active = false;
            if (importe == 0) break;
          }
          final txn = TransactionModel()
            ..uuid = occurrenceUuid
            ..type = rule.type
            ..amountCents = importe
            ..toAccountId = destino?.id
            ..concept = rule.concept.isEmpty ? rule.name : rule.concept
            ..date = next
            ..accountId = rule.accountId
            ..categoryId = rule.categoryId
            ..recurringRuleId = rule.id;
          final account = accounts[rule.accountId];
          txn.chargeDate = plannedChargeDate(
            type: txn.type,
            expenseDate: txn.date,
            accountType: account?.type ?? AccountType.bank,
            chargeExpensesNextCalendarDay:
                account?.chargeExpensesNextBusinessDay ?? false,
          );
          // Movimiento auto-creado: sellar como el resto para que entre en sync.
          stampForSave(txn, now: today);
          await _isar.transactions.put(txn);
          created++;

          next = rule.advance(next);
          guard++;
        }
        if (!rule.active || next != rule.nextDate) {
          rule.nextDate = next;
          stampForSave(rule, now: today);
          await _isar.recurringRules.put(rule);
        }
      }
    });

    return created;
  }
}

final recurringRepositoryProvider = Provider<RecurringRepository>(
  (ref) => RecurringRepository(ref.watch(isarProvider)),
);

final recurringRulesProvider = StreamProvider<List<RecurringRule>>(
  (ref) => ref.watch(recurringRepositoryProvider).watchAll(),
);
