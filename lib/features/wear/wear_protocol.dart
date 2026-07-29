import '../../data/models/enums.dart';

const int kWearProtocolVersion = 1;
const int kWearSnapshotMovementLimit = 20;

enum WearOperation { create, update, delete }

enum WearResultStatus {
  applied,
  conflict,
  invalid,
  notFound,
  retryableError,
}

extension WearResultStatusWire on WearResultStatus {
  String get wireName => switch (this) {
        WearResultStatus.applied => 'applied',
        WearResultStatus.conflict => 'conflict',
        WearResultStatus.invalid => 'invalid',
        WearResultStatus.notFound => 'not_found',
        WearResultStatus.retryableError => 'retryable_error',
      };
}

/// Datos completos de un movimiento tal como viajan por Wear Data Layer.
///
/// Las referencias son UUID, nunca ids autoincrementales de Isar.
class WearTransactionInput {
  const WearTransactionInput({
    required this.uuid,
    required this.type,
    required this.amountCents,
    required this.concept,
    required this.date,
    required this.note,
    required this.accountUuid,
    this.toAccountUuid,
    this.categoryUuid,
  });

  final String uuid;
  final TransactionType type;
  final int amountCents;
  final String concept;
  final DateTime date;
  final String note;
  final String accountUuid;
  final String? toAccountUuid;
  final String? categoryUuid;

  factory WearTransactionInput.fromJson(Map<String, dynamic> json) {
    final typeName = json['type'] as String?;
    final type = TransactionType.values
        .where((value) => value.name == typeName)
        .firstOrNull;
    if (type == null) throw const FormatException('Tipo desconocido');

    final rawDate = json['date'] as String?;
    final date = rawDate == null ? null : DateTime.tryParse(rawDate);
    if (date == null) throw const FormatException('Fecha inválida');

    return WearTransactionInput(
      uuid: (json['uuid'] as String? ?? '').trim(),
      type: type,
      amountCents: json['amountCents'] as int? ?? 0,
      concept: (json['concept'] as String? ?? '').trim(),
      date: date,
      note: (json['note'] as String? ?? '').trim(),
      accountUuid: (json['accountUuid'] as String? ?? '').trim(),
      toAccountUuid: _nullableString(json['toAccountUuid']),
      categoryUuid: _nullableString(json['categoryUuid']),
    );
  }
}

String? _nullableString(Object? value) {
  final text = value as String?;
  if (text == null || text.trim().isEmpty) return null;
  return text.trim();
}

class WearCommand {
  const WearCommand({
    required this.commandId,
    required this.operation,
    required this.transaction,
    this.baseUpdatedAt,
  });

  final String commandId;
  final WearOperation operation;
  final WearTransactionInput transaction;
  final DateTime? baseUpdatedAt;

  factory WearCommand.fromJson(Map<String, dynamic> json) {
    if (json['version'] != kWearProtocolVersion) {
      throw const FormatException('Versión de protocolo no compatible');
    }
    final commandId = (json['commandId'] as String? ?? '').trim();
    if (commandId.isEmpty) {
      throw const FormatException('Falta commandId');
    }
    final operationName = json['op'] as String?;
    final operation = WearOperation.values
        .where((value) => value.name == operationName)
        .firstOrNull;
    if (operation == null) {
      throw const FormatException('Operación desconocida');
    }
    final rawTransaction = json['transaction'];
    if (rawTransaction is! Map) {
      throw const FormatException('Falta el movimiento');
    }
    final baseText = json['baseUpdatedAt'] as String?;
    final baseUpdatedAt = baseText == null ? null : DateTime.tryParse(baseText);
    if (operation != WearOperation.create && baseUpdatedAt == null) {
      throw const FormatException('Falta baseUpdatedAt');
    }
    return WearCommand(
      commandId: commandId,
      operation: operation,
      transaction: WearTransactionInput.fromJson(
        Map<String, dynamic>.from(rawTransaction),
      ),
      baseUpdatedAt: baseUpdatedAt,
    );
  }
}

class WearCommandResult {
  const WearCommandResult({
    required this.commandId,
    required this.transactionUuid,
    required this.status,
    required this.message,
  });

  final String commandId;
  final String transactionUuid;
  final WearResultStatus status;
  final String message;

  Map<String, dynamic> toJson() => {
        'version': kWearProtocolVersion,
        'commandId': commandId,
        'transactionUuid': transactionUuid,
        'status': status.wireName,
        'message': message,
      };
}
