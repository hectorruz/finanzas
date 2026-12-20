import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals, mapEquals;
import 'package:isar_community/isar.dart';
import 'package:uuid/uuid.dart';

import '../../data/models/sync_peer.dart';
import 'descarga_inicial.dart';
import 'model/entity_change.dart';
import 'net/lan_sync_client.dart';
import 'net/sync_protocol.dart';
import 'referencia_sync.dart';
import 'seleccion_sync.dart';
import 'sync_engine.dart';

class SyncOutcome {
  const SyncOutcome({
    required this.applied,
    this.rejected = false,
    this.ajustesRecibidos = false,
    this.posteriores = false,
  });
  final int applied;
  final bool rejected;
  final bool ajustesRecibidos;
  final bool posteriores;
}

/// Una petición y un acuse duraderos por par. Nunca mantenemos una
/// transacción abierta mientras esperamos al principal o a la persona.
class SesionVinculada {
  SesionVinculada(this.db, this.motor, this.par, this.cliente, this.informar);
  final Isar db;
  final SyncEngine motor;
  final SyncPeer par;
  final LanSyncClient cliente;
  final void Function(String?)? informar;

  Future<SyncOutcome> ejecutar(
      String dispositivo,
      bool automatica,
      Duration tiempo,
      Duration intervalo,
      Future<bool> Function() bloqueo) async {
    final oferta = await cliente.oferta();
    final paso = await db.writeTxn(() async {
      final estado = await EstadoPar.leer(db, par);
      final acuse = estado.acuse;
      final pendiente = oferta['pendingId'];
      if (acuse != null &&
          (acuse['sessionId'] == pendiente ||
              acuse['sessionId'] == oferta['baseId'])) {
        return acuse;
      }
      final distinta = estado.confirmado != oferta['baseId'];
      if (automatica &&
          (estado.requiereManual || oferta['manual'] == true || distinta)) {
        throw StateError(
            'Requiere revisión. Sincroniza manualmente después de restaurar.');
      }
      final admin = (oferta['excluded'] as List).cast<String>();
      final anterior = estado.envio;
      if (anterior != null) {
        final peticion = anterior['wire'] as JsonSync;
        if ((pendiente == null || pendiente == peticion['sessionId']) &&
            peticion['baseId'] == oferta['baseId'] &&
            peticion['generation'] == oferta['generation'] &&
            listEquals(
                admin, (peticion['adminExcluded'] as List).cast<String>()) &&
            listEquals(estado.excluidas,
                (anterior['localExcluded'] as List).cast<String>())) {
          return anterior;
        }
      }
      final completa = distinta ||
          estado.confirmado == null ||
          pendiente != null ||
          acuse != null;
      final seleccion = SeleccionSync({...estado.excluidas, ...admin});
      final todos = await motor.instantanea(seleccion);
      final envio = <String, dynamic>{
        'localExcluded': estado.excluidas,
        'foto': huellas(todos),
        'ajustes': huellaJson(await motor.ajustesEnTxn(seleccion)),
        'wire': {
          'protocol': SyncProtocol.version,
          'sessionId': const Uuid().v4(),
          'adminExcluded': admin,
          'excluded': seleccion.excluidas.toList()..sort(),
          'generation': oferta['generation'],
          'baseId': oferta['baseId'],
          'full': completa,
          'reset': distinta || estado.confirmado == null,
          if (pendiente != null) 'replace': pendiente,
          ...encodeChangelogRequest(
              deviceId: dispositivo,
              changes: completa
                  ? todos
                  : todos.where((c) => !coincide(estado.base, c)).toList()),
        },
      };
      estado.datos.remove('acuse');
      estado.datos['envio'] = envio;
      await estado.guardar();
      return envio;
    });
    if (paso['wire'] == null) return _confirmar(paso);
    final cuerpo = paso['wire'] as JsonSync;
    final id = cuerpo['sessionId'] as String;
    await cliente.enviar(cuerpo);
    final limite = DateTime.now().add(tiempo);
    while (DateTime.now().isBefore(limite)) {
      final respuesta = await cliente.consultar(id);
      switch (respuesta['status']) {
        case 'rejected':
          await db.writeTxn(() async {
            final estado = await EstadoPar.leer(db, par);
            if (estado.envio?['wire']['sessionId'] == id) {
              estado.datos.remove('envio');
              await estado.guardar();
            }
          });
          return const SyncOutcome(applied: 0, rejected: true);
        case 'pending':
          informar?.call('Requiere revisión en el principal.');
          await Future<void>.delayed(intervalo);
        case 'ready':
          if (respuesta['request'] != huellaJson(cuerpo) ||
              respuesta['full'] != cuerpo['full'] ||
              respuesta['reset'] != cuerpo['reset'] ||
              !listEquals(respuesta['adminExcluded'] as List,
                  cuerpo['adminExcluded'] as List)) {
            throw StateError(
                'El resultado no coincide con la petición enviada.');
          }
          final admite = respuesta['settings']['appLockEnabled'] == true &&
              await bloqueo();
          final acuse = await _aplicar(paso, respuesta, admite);
          return _confirmar(acuse);
        default:
          throw const FormatException(
              'Respuesta de sincronización desconocida.');
      }
    }
    throw TimeoutException(
        'Sincronización pendiente de revisión en el principal.');
  }

  Future<JsonSync> _aplicar(JsonSync envio, JsonSync respuesta, bool bloqueo) =>
      db.writeTxn(() async {
        final estado = await EstadoPar.leer(db, par);
        final id = respuesta['sessionId'] as String;
        if (estado.envio?['wire']['sessionId'] != id ||
            !listEquals(estado.excluidas,
                (envio['localExcluded'] as List).cast<String>())) {
          throw StateError(
              'Cambió la sesión o la selección. Vuelve a sincronizar.');
        }
        final seleccion = SeleccionSync(
            (envio['wire']['excluded'] as List).cast<String>().toSet());
        final foto = envio['foto'] as JsonSync;
        final ahora = huellas(await motor.instantanea(seleccion));
        final aplicar = <EntityChange>[];
        final revisar = <String>[];
        final claves = <String>{};
        for (final c in decodeChanges(respuesta['authoritative'])) {
          final clave = claveSync(c);
          if (!seleccion.permite(c.collection.name) || !claves.add(clave)) {
            throw const FormatException(
                'Resultado con datos excluidos o repetidos.');
          }
          if (mapEquals(foto[clave] as JsonSync?, ahora[clave] as JsonSync?)) {
            aplicar.add(c);
          } else if (!coincide(foto, c) && !coincide(ahora, c)) {
            // Cambiaron los dos extremos. No dar por aceptada la versión del
            // principal como base de la siguiente edición del vinculado.
            revisar.add(clave);
          }
        }
        if (!claves.containsAll(
            decodeChanges(envio['wire']['changes']).map(claveSync))) {
          throw const FormatException(
              'Faltan registros en el resultado del principal.');
        }
        final ajustesCambiados =
            envio['ajustes'] != huellaJson(await motor.ajustesEnTxn(seleccion));
        final ajustes =
            ajustesCambiados ? null : respuesta['settings'] as JsonSync;
        await motor.adoptarEnTxn(aplicar, ajustes, bloqueo);
        final acuse = <String, dynamic>{
          'sessionId': id,
          'review': revisar,
          'reset': respuesta['reset'],
          'authoritative': respuesta['authoritative'],
          'applied': aplicar.length,
          'settings': ajustes?.isNotEmpty ?? false,
          'later': ajustesCambiados ||
              foto.length != ahora.length ||
              ahora.keys.any((k) =>
                  !mapEquals(foto[k] as JsonSync?, ahora[k] as JsonSync?)),
        };
        estado.datos.remove('envio');
        estado.datos['acuse'] = acuse;
        await estado.guardar();
        return acuse;
      });

  Future<SyncOutcome> _confirmar(JsonSync acuse) async {
    final id = acuse['sessionId'] as String;
    final revisar = (acuse['review'] as List).cast<String>();
    await cliente.confirmar(id, revisar);
    await db.writeTxn(() async {
      final estado = await EstadoPar.leer(db, par);
      if (estado.acuse?['sessionId'] != id) {
        throw StateError('El acuse ya no corresponde a la sesión actual.');
      }
      await estado.confirmar(id, decodeChanges(acuse['authoritative']),
          revisar.toSet(), acuse['reset'] == true,
          posteriores: acuse['later'] == true);
    });
    return SyncOutcome(
        applied: acuse['applied'] as int,
        ajustesRecibidos: acuse['settings'] == true,
        posteriores: acuse['later'] == true);
  }
}
