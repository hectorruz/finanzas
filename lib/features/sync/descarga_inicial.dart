import 'dart:convert';
import 'package:crypto/crypto.dart';

import '../../data/validacion_copia.dart';
import 'model/entity_change.dart';

const nombresCopia = {
  SyncCollection.account: 'accounts',
  SyncCollection.category: 'categories',
  SyncCollection.transaction: 'transactions',
  SyncCollection.recurringRule: 'recurringRules',
  SyncCollection.receipt: 'receipts',
  SyncCollection.goal: 'goals',
};

String huellaJson(Object datos) =>
    sha256.convert(utf8.encode(jsonEncode(datos))).toString();

/// La descarga viaja por UUID. Los índices provisionales permiten validar el
/// mismo contrato de datos que al restaurar sin asignar ids en la BD local.
class DescargaInicial {
  DescargaInicial(
      this.sesion, this.fecha, this.cambios, this.ajustes, this.principal);
  final String sesion;
  final DateTime fecha;
  final List<EntityChange> cambios;
  final Registro ajustes;
  final String principal;

  Map<String, int> get recuentos => {
        for (final grupo in nombresCopia.entries)
          grupo.value: cambios
              .where((e) => e.collection == grupo.key && !e.isDeleted)
              .length,
      };

  factory DescargaInicial.leer(Registro trama) {
    final cambios = <EntityChange>[];
    final ids = <String, Map<String, int>>{};
    final copia = <String, dynamic>{'version': 3};
    final grupos = trama['groups'] as Registro;
    for (final tipo in nombresCopia.keys) {
      final indice = ids[tipo.name] = {};
      final lista = grupos[tipo.name] as List;
      for (final valor in lista) {
        final cambio = EntityChange.fromJson(valor as Registro);
        if (cambio.collection != tipo || indice.containsKey(cambio.uuid)) {
          throw const FormatException('Descarga duplicada o mal clasificada.');
        }
        indice[cambio.uuid] = indice.length + 1;
        cambios.add(cambio);
      }
      copia[nombresCopia[tipo]!] = <Registro>[];
    }
    for (final c in cambios) {
      final d = c.data;
      final cuenta = ids['account']!;
      for (final enlace in {
        'categoryUuid': 'category',
        'receiptUuid': 'receipt',
        'accountUuid': 'account',
        'toAccountUuid': 'account',
        'transactionUuid': 'transaction',
        'bankUuid': 'account',
        'parentUuid': c.collection.name,
        'recurringRuleUuid': 'recurringRule',
        'savingsAccountUuid': 'account',
        'destinationUuid': 'account',
      }.entries) {
        if (d[enlace.key] != null &&
            !ids[enlace.value]!.containsKey(d[enlace.key])) {
          throw FormatException(
              'La descarga contiene una referencia ausente en ${enlace.key}.');
        }
      }
      (copia[nombresCopia[c.collection]] as List).add({
        ...d,
        'id': ids[c.collection.name]![c.uuid],
        'uuid': c.uuid,
        'updatedAt': c.updatedAt.toIso8601String(),
        'deletedAt': c.deletedAt?.toIso8601String(),
        'accountId': cuenta[d['accountUuid']],
        'toAccountId': cuenta[d['toAccountUuid']],
        'parentId': ids[c.collection.name]![d['parentUuid']],
      });
    }
    validarCopia(jsonEncode(copia));
    return DescargaInicial(
        trama['sessionId'] as String,
        fechaCopia(trama['date']),
        cambios,
        trama['settings'] as Registro,
        trama['deviceId'] as String);
  }
}
