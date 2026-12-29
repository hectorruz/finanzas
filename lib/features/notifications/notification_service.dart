import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isar_community/isar.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../core/db/isar_provider.dart';
import '../../core/notifications/local_notifications.dart';
import '../../core/planning/recurring_occurrence_identity.dart';
import '../../data/models/recurring_rule.dart';
import '../../data/models/transaction.dart';
import 'notification_planner.dart';

/// Programa las notificaciones locales de las reglas recurrentes.
///
/// Los avisos son **pasivos** (solo informan); el cargo se materializa siempre
/// vía `materializeDue`. Se reprograma todo al arrancar la app y al guardar o
/// borrar una regla — como los ids de notificación son los ids de regla,
/// reprogramar sustituye lo anterior sin duplicados.
class RecurringNotificationService {
  RecurringNotificationService(this._isar);

  final Isar _isar;
  final _idsConocidos = <int>{};
  Future<void>? _enCurso;

  /// Isar avisa tras confirmar cualquier escritura, incluida API, sync y copias.
  Stream<void> observarCambios() => _isar.recurringRules
      .watchLazy(fireImmediately: true)
      .asyncMap((_) => rescheduleAll());

  static const _channel = AndroidNotificationDetails(
    'recurring',
    'Cargos recurrentes',
    channelDescription: 'Avisos de próximos cargos e ingresos recurrentes',
    importance: Importance.defaultImportance,
  );

  /// Cancela y vuelve a programar el próximo aviso de cada regla habilitada.
  ///
  /// Cancela **solo** los ids de regla (nunca `cancelAll()`): el recordatorio
  /// de sincronización (`SyncReminderService`) usa el mismo plugin/canal
  /// nativo con sus propios ids y no debe perder su programación cada vez que
  /// esto se reprograma.
  Future<void> rescheduleAll({Iterable<int> anteriores = const []}) {
    final actual = _enCurso;
    final siguiente = actual == null
        ? _programar(anteriores)
        : actual.then(
            (_) => _programar(anteriores),
            onError: (Object _, StackTrace __) => _programar(anteriores),
          );
    _enCurso = siguiente;
    return siguiente.whenComplete(() {
      if (identical(_enCurso, siguiente)) _enCurso = null;
    });
  }

  Future<void> _programar(Iterable<int> anteriores) async {
    if (!await ensureNotificationsInitialized()) {
      if (defaultTargetPlatform == TargetPlatform.android) {
        throw StateError('No se pudieron inicializar las notificaciones.');
      }
      return;
    }
    final allRules = await _isar.recurringRules.where().findAll();
    final actuales = allRules.map((regla) => regla.id).toSet();
    _idsConocidos.addAll([...anteriores, ...actuales]);
    for (final id in _idsConocidos) {
      await localNotificationsPlugin.cancel(id: id);
    }
    _idsConocidos.retainAll(actuales);

    final ahora = DateTime.now();
    final anotados = <int, int>{};
    for (final regla in allRules) {
      if (!regla.active ||
          !regla.notifyEnabled ||
          regla.deletedAt != null ||
          regla.notifyDaysBefore != 0 ||
          !computeNotifyTime(regla, ahora).isAfter(ahora)) {
        continue;
      }
      final uuid = recurringOccurrenceUuid(
          recurringRuleUuid: regla.uuid, occurrence: ahora);
      final movimiento = await _isar.transactions
          .filter()
          .uuidEqualTo(uuid)
          .deletedAtIsNull()
          .findFirst();
      if (movimiento != null) anotados[regla.id] = movimiento.amountCents;
    }
    for (final plan in planNotifications(allRules,
        now: ahora, importesAnotadosHoy: anotados)) {
      if (!plan.when.isAfter(DateTime.now())) continue;
      await localNotificationsPlugin.zonedSchedule(
        id: plan.id,
        title: plan.title,
        body: plan.body,
        scheduledDate: tz.TZDateTime.from(plan.when, tz.local),
        notificationDetails: const NotificationDetails(android: _channel),
        // Inexacta: para un aviso informativo no hace falta alarma exacta y así
        // no exigimos el permiso SCHEDULE_EXACT_ALARM (restringido en A14+).
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  }
}

final recurringNotificationServiceProvider =
    Provider<RecurringNotificationService>(
  (ref) => RecurringNotificationService(ref.watch(isarProvider)),
);
