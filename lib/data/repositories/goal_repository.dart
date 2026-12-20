import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isar_community/isar.dart';

import '../../core/db/isar_provider.dart';
import '../../core/sync/sync_stamp.dart';
import '../revision_registro.dart';
import '../models/goal.dart';
import '../models/account.dart';
import 'account_repository.dart';

class GoalRepository {
  GoalRepository(this._isar);
  final Isar _isar;

  Future<List<Goal>> all() async {
    final goals = await _isar.goals
        .filter()
        .deletedAtIsNull()
        .sortBySortOrder()
        .findAll();
    final accounts = AccountRepository(_isar);
    for (final g in goals) {
      final uuid = g.savingsAccountUuid;
      if (uuid == null) continue;
      final a = await accounts.getByUuid(uuid);
      g.currentCents = a == null || a.deletedAt != null
          ? 0
          : await accounts.balanceCents(a.id);
    }
    return goals;
  }

  Stream<List<Goal>> watchAll() =>
      _isar.goals.watchLazy(fireImmediately: true).asyncMap((_) => all());

  Future<int> save(Goal goal, {bool createAccount = false, String? revision}) {
    return _isar.writeTxn(() async {
      final previous = await _isar.goals.get(goal.id);
      comprobarRevision(previous, revision);
      if (previous?.deletedAt != null) throw StateError('Objetivo eliminado');
      goal.savingsAccountUuid = previous?.savingsAccountUuid;
      if (createAccount && goal.savingsAccountUuid == null) {
        final account = Account()
          ..name = 'Objetivo · ${goal.name}'
          ..initialBalanceCents = goal.currentCents
          ..iconName = goal.iconName
          ..colorValue = goal.colorValue;
        stampForSave(account);
        await _isar.accounts.put(account);
        goal.savingsAccountUuid = account.uuid;
      }
      // El saldo calculado nunca viaja como una modificación del objetivo.
      if (goal.savingsAccountUuid != null) goal.currentCents = 0;
      stampForSave(goal);
      return _isar.goals.put(goal);
    });
  }

  /// Borrado lógico (tombstone) para que se propague en la sincronización.
  Future<void> delete(int id, {String? revision}) {
    return _isar.writeTxn(() async {
      final g = await _isar.goals.get(id);
      comprobarRevision(g, revision);
      if (g == null) return;
      stampForDelete(g);
      await _isar.goals.put(g);
    });
  }
}

final goalRepositoryProvider = Provider<GoalRepository>(
  (ref) => GoalRepository(ref.watch(isarProvider)),
);

final goalsProvider = StreamProvider<List<Goal>>(
  (ref) {
    ref.watch(transactionsChangedProvider);
    ref.watch(accountsProvider);
    return ref.watch(goalRepositoryProvider).watchAll();
  },
);
