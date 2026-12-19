import 'dart:convert';
import 'dart:io';
import 'package:isar_community/isar.dart';
import 'models/bloque_local.dart';

/// Las operaciones se ejecutan dentro de la transacción del llamador.
/// Al abortarla también se recupera el respaldo anterior.
class AlmacenLocal {
  AlmacenLocal(this.db);
  final Isar db;
  static const respaldo = 'recuperacion';
  static const prefijoSync = 'sync/';
  static const generacion = 'generacion';

  Future<void> borrar(String clave) async {
    await db.bloquesLocales.filter().claveEqualTo(clave).deleteAll();
  }

  Future<String?> leer(String clave) async {
    final partes = await db.bloquesLocales
        .filter()
        .claveEqualTo(clave)
        .sortByOrden()
        .findAll();
    if (partes.isEmpty) return null;
    final bytes = partes.expand((p) => p.contenido).toList();
    return utf8.decode(gzip.decode(bytes));
  }

  Future<void> guardar(String clave, String contenido) async {
    final bytes = gzip.encode(utf8.encode(contenido));
    const tamano = 256 * 1024;
    await borrar(clave);
    for (var i = 0; i < bytes.length; i += tamano) {
      await db.bloquesLocales.put(BloqueLocal()
        ..clave = clave
        ..orden = i
        ..contenido = bytes.sublist(i, (i + tamano).clamp(0, bytes.length)));
    }
  }

  Future<void> invalidarSesiones(String nuevaGeneracion) async {
    await db.bloquesLocales.filter().claveStartsWith(prefijoSync).deleteAll();
    await guardar(generacion, nuevaGeneracion);
  }
}
