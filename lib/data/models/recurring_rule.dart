import 'package:isar_community/isar.dart';

import '../../core/planning/calendario_recurrente.dart';
import '../../core/sync/syncable.dart';
import 'enums.dart';

part 'recurring_rule.g.dart';

/// Plantilla de movimiento recurrente (suscripciones, sueldos, etc.).
///
/// Un servicio "materializa" las ocurrencias pendientes generando
/// [TransactionModel] reales hasta la fecha actual cada vez que se abre la app.
@Collection(accessor: 'recurringRules')
class RecurringRule implements Syncable {
  Id id = Isar.autoIncrement;

  /// Metadatos de sincronización (ver [Syncable]).
  @override
  @Index()
  String uuid = '';
  @override
  DateTime updatedAt = DateTime.fromMillisecondsSinceEpoch(0);
  @override
  DateTime? deletedAt;

  late String name;

  @Enumerated(EnumType.name)
  TransactionType type = TransactionType.expense;

  int amountCents = 0;

  String concept = '';

  @Enumerated(EnumType.name)
  RecurringFrequency frequency = RecurringFrequency.monthly;

  /// Cada cuántas unidades de [frequency] se repite (p. ej. cada 2 meses).
  int interval = 1;

  /// Próxima fecha en la que debe generarse una ocurrencia.
  DateTime nextDate = DateTime.now();

  /// Día original de una regla mensual o anual. Las anteriores usan nextDate.
  int? diaPreferido;

  /// Fecha de fin opcional; si es null, no caduca.
  DateTime? endDate;

  bool active = true;
  String? motivoPausa;

  /// Permite resolver el origen si su cuenta llega en una sesión posterior.
  String? origenPendienteUuid;

  int accountId = 0;

  /// Identidad estable del destino para transferencias periódicas.
  String? destinationUuid;
  int? categoryId;

  // --- Aviso (notificación local) ---

  /// Si se programa una notificación local para esta regla.
  bool notifyEnabled = false;

  /// Días de antelación del aviso: 0 = el mismo día, 1 = el día antes, N = a
  /// medida. El aviso es **pasivo** (solo informa): el cargo se materializa
  /// siempre automáticamente vía `materializeDue`, sin confirmación.
  int notifyDaysBefore = 0;

  /// Hora local del aviso (0-23) y minuto (0-59).
  int notifyHour = 9;
  int notifyMinute = 0;

  RecurringRule();

  /// Calcula la siguiente fecha a partir de [from] según frecuencia e intervalo.
  DateTime advance(DateTime from) => siguienteOcurrencia(
        from,
        frequency,
        interval,
        diaPreferido: diaPreferido ?? nextDate.day,
      );
}
