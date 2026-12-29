import 'package:flutter/services.dart';

class CambiosVersion {
  const CambiosVersion(this.version, this.notas);

  final String version;
  final List<String> notas;
}

/// Solo las secciones numeradas corresponden a versiones publicadas.
List<CambiosVersion> leerRegistroCambios(String texto) {
  final versiones = <CambiosVersion>[];
  final cabecera = RegExp(r'^v(\d+\.\d+\.\d+(?:-beta\.[1-9]\d*)?)$');
  final secciones = texto.split(RegExp(r'^## ', multiLine: true));
  for (final seccion in secciones.skip(1)) {
    final lineas = seccion.trim().split('\n');
    final version = cabecera.firstMatch(lineas.first.trimRight())?.group(1);
    if (version == null) continue;
    final notas = lineas
        .skip(1)
        .map((linea) => linea.trim())
        .where((linea) => linea.startsWith('- '))
        .map((linea) => linea.substring(2))
        .toList();
    if (notas.isNotEmpty) versiones.add(CambiosVersion(version, notas));
  }
  return versiones;
}

Future<List<CambiosVersion>> cargarRegistroCambios() async =>
    leerRegistroCambios(await rootBundle.loadString('CHANGELOG.md'));

List<String> notasDeActualizacion(
  List<CambiosVersion> registro,
  String? version,
  String? notasGitHub,
) {
  for (final entrada in registro) {
    if (entrada.version == version) return entrada.notas;
  }
  if (notasGitHub == null) return const [];
  return notasGitHub
      .split('\n')
      .map((linea) => linea.trim())
      .where((linea) => linea.isNotEmpty)
      .map((linea) => linea.replaceFirst(RegExp(r'^(?:[-*]|#+)\s+'), ''))
      .toList();
}
