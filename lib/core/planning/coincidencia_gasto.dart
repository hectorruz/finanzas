import 'dart:convert';
import 'package:crypto/crypto.dart';

String normalizarComercio(String texto) =>
    texto.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

/// Un aviso reflejado en el reloj conserva la app de origen y la publicación.
/// La cuenta asignada puede cambiar si se edita una regla entre reintentos.
String huellaAviso(String paquete, DateTime fecha, int importe, String comercio,
        String tarjeta) =>
    sha256
        .convert(utf8.encode(jsonEncode([
          paquete,
          fecha.millisecondsSinceEpoch,
          importe,
          normalizarComercio(comercio),
          tarjeta.replaceAll(RegExp(r'\D'), '')
        ])))
        .toString();

/// Solo sirve para proponer una revisión. La igualdad de dos compras nunca
/// acredita por sí sola que sean la misma notificación.
bool posibleMismoGasto({
  required int importe,
  required DateTime fecha,
  required String comercio,
  required int? cuenta,
  required int importePrevio,
  required DateTime fechaPrevia,
  required String concepto,
  required int cuentaPrevia,
  String? tarjeta,
  String notaPrevia = '',
  bool esTicket = false,
}) {
  if (importe != importePrevio || cuenta != null && cuenta != cuentaPrevia) {
    return false;
  }
  final a = normalizarComercio(comercio);
  final b = normalizarComercio(concepto);
  if (a.isNotEmpty && b.isNotEmpty && !a.contains(b) && !b.contains(a)) {
    return false;
  }
  if (tarjeta != null) {
    final anterior = RegExp(r'^Tarjeta \D*(\d{4})$').firstMatch(notaPrevia);
    if (anterior != null &&
        tarjeta.isNotEmpty &&
        anterior.group(1) != tarjeta.replaceAll(RegExp(r'\D'), '')) {
      return false;
    }
    if (!esTicket &&
        fechaPrevia !=
            DateTime(fechaPrevia.year, fechaPrevia.month, fechaPrevia.day)) {
      return fecha.difference(fechaPrevia).abs() <= const Duration(minutes: 5);
    }
  }
  // Los tickets pueden tener solo fecha civil. Evitar el salto de hora local.
  DateTime dia(DateTime f) => DateTime.utc(f.year, f.month, f.day);
  return dia(fecha).difference(dia(fechaPrevia)).inDays.abs() <= 1;
}
