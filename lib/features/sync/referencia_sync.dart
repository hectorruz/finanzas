import 'dart:convert';
import 'package:isar_community/isar.dart';
import '../../data/almacen_local.dart';
import '../../data/models/app_settings.dart';
import '../../data/models/sync_peer.dart';
import 'descarga_inicial.dart';
import 'model/entity_change.dart';
import 'model/sync_plan.dart';

typedef JsonSync = Map<String, dynamic>;

String claveSync(EntityChange c) => '${c.collection.name}:${c.uuid}';

/// Los vínculos que una selección parcial omite tienen su propia huella.
/// Así pausar tickets no equivale a quitar el ticket de cada movimiento.
JsonSync huellasEntidad(EntityChange c) {
  final datos = Map.of(c.data);
  final partes = <String, dynamic>{};
  for (final campo in [
    'receiptUuid',
    'recurringRuleUuid',
    'transactionUuid',
    'savingsAccountUuid'
  ]) {
    if (datos.containsKey(campo)) {
      partes[campo] = huellaJson([datos.remove(campo)]);
    }
  }
  partes['datos'] = huellaJson([
    c.isDeleted,
    {for (final k in datos.keys.toList()..sort()) k: datos[k]}
  ]);
  return partes;
}

JsonSync huellas(Iterable<EntityChange> cambios) =>
    {for (final c in cambios) claveSync(c): huellasEntidad(c)};

bool coincide(JsonSync referencia, EntityChange c) {
  final previa = referencia[claveSync(c)] as JsonSync?;
  return previa != null &&
      huellasEntidad(c).entries.every((e) => previa[e.key] == e.value);
}

JsonSync avanzarReferencia(
    JsonSync base, Iterable<EntityChange> cambios, Set<String> revisar) {
  final siguiente = Map.of(base);
  for (final c in cambios) {
    final k = claveSync(c);
    if (revisar.contains(k)) {
      siguiente.remove(k);
    } else {
      siguiente[k] = {...?base[k] as JsonSync?, ...huellasEntidad(c)};
    }
  }
  return siguiente;
}

SyncPlan compararConReferencia(
    List<EntityChange> remotos, List<EntityChange> locales, JsonSync base) {
  final indice = {for (final c in locales) claveSync(c): c};
  final altas = <EntityChange>[], limpios = <EntityChange>[];
  final conflictos = <SyncConflict>[];
  for (final remoto in remotos) {
    final local = indice[claveSync(remoto)];
    if (local == null) {
      altas.add(remoto);
    } else if (!coincide(huellas([local]), remoto)) {
      if (coincide(base, local)) {
        limpios.add(remoto);
      } else {
        conflictos.add(SyncConflict(local: local, remote: remoto));
      }
    }
  }
  return SyncPlan(
      additions: altas, cleanUpdates: limpios, conflicts: conflictos);
}

/// Una fila lógica por par. Solo se confirma la nueva referencia tras el acuse.
/// El resultado del principal y el envío del vinculado sobreviven al reinicio.
class EstadoPar {
  EstadoPar(this.db, this.par, this.datos, this.generacion, this.excluidas);
  final Isar db;
  final SyncPeer par;
  final JsonSync datos;
  final String? generacion;
  final List<String> excluidas;
  JsonSync get base => datos['base'] as JsonSync? ?? {};
  String? get confirmado => datos['confirmado'] as String?;
  JsonSync? get envio => datos['envio'] as JsonSync?;
  JsonSync? get resultado => datos['resultado'] as JsonSync?;
  JsonSync? get acuse => datos['acuse'] as JsonSync?;
  bool get requiereManual => generacion != null && confirmado == null;
  static String clave(int id) => '${AlmacenLocal.prefijoSync}$id';

  static Future<EstadoPar> leer(Isar db, SyncPeer esperado) async {
    final par = await db.syncPeers.get(esperado.id);
    if (par == null ||
        par.deviceId != esperado.deviceId ||
        par.pairToken != esperado.pairToken) {
      throw StateError('El vínculo ha cambiado. Vuelve a conectar.');
    }
    final almacen = AlmacenLocal(db);
    final raw = await almacen.leer(clave(par.id));
    final datos =
        raw == null ? <String, dynamic>{} : jsonDecode(raw) as JsonSync;
    final seleccion =
        (await db.settings.get(0))?.syncExclusions.toList() ?? <String>[];
    return EstadoPar(db, par, datos,
        await almacen.leer(AlmacenLocal.generacion), seleccion..sort());
  }

  Future<void> guardar() =>
      AlmacenLocal(db).guardar(clave(par.id), jsonEncode(datos));

  JsonSync get oferta => {
        'excluded': excluidas,
        'baseId': confirmado,
        'generation': generacion,
        'pendingId': resultado?['sessionId'],
        'manual': requiereManual,
      };

  Future<void> confirmar(String id, List<EntityChange> cambios,
      Set<String> revisar, bool reiniciar,
      {bool posteriores = false}) async {
    // Una nueva selección puede requerir reenviar todo lo visible sin
    // invalidar las referencias de las colecciones que siguen en pausa.
    datos['base'] = avanzarReferencia(reiniciar ? {} : base, cambios, revisar);
    datos['posteriores'] = posteriores;
    datos['confirmado'] = id;
    datos.remove('resultado');
    datos.remove('envio');
    datos.remove('acuse');
    par.lastSyncAt = DateTime.now();
    await db.syncPeers.put(par);
    await guardar();
  }
}
