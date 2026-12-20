/// Lógica pura de nombrado y rotación de copias: cómo se llama una copia, cuáles
/// son nuestras y cuáles sobran. Sin red ni Isar, para poder testear la parte
/// que borra ficheros sin arriesgar ninguno.
library;

import '../../data/models/enums.dart';
import 'cloud_backup_provider.dart';

const _prefix = 'finanzas_backup_';
const _suffix = '.json';

/// Nombre de una copia hecha en [now].
///
/// El timestamp va en **UTC** (sufijo `Z`) a propósito: así el orden
/// lexicográfico de los nombres coincide *siempre* con el orden cronológico. Con
/// hora local, un cambio de horario de verano —o cruzar de zona al viajar— crea
/// nombres que ordenan al revés que los hechos, y la rotación acabaría borrando
/// la copia equivocada sin que salte nada.
String backupFilename(DateTime now) {
  final stamp =
      now.toUtc().toIso8601String().split('.').first.replaceAll(':', '-');
  return '$_prefix${stamp}Z$_suffix';
}

final _nombreAutomatico = RegExp(
    r'^finanzas_backup_(\d{4})-(\d\d)-(\d\d)T(\d\d)-(\d\d)-(\d\d)Z\.json$');

/// Un nombre manual puede compartir el prefijo, pero nunca entra en la rotación.
bool isBackupFilename(String name) {
  final m = _nombreAutomatico.firstMatch(name);
  if (m == null) return false;
  int numero(int i) => int.parse(m[i]!);
  if (numero(1) == 0) return false;
  // El constructor normaliza fechas imposibles, así que exigimos ida y vuelta.
  final fecha = DateTime.utc(
      numero(1), numero(2), numero(3), numero(4), numero(5), numero(6));
  return backupFilename(fecha) == name;
}

/// Si un listado parcial no identifica de forma unívoca la subida, no se
/// toma ninguna decisión de borrado. El orquestador registra el aviso.
List<BackupEntry> entriesToDelete(List<BackupEntry> entries, int keepLast,
    {BackupEntry? protegida}) {
  if (keepLast <= 0) return const [];
  final ids = <String>{};
  final nombres = <String>{};
  final propias = <BackupEntry>[];
  var encontrada = protegida == null;
  for (final entrada in entries) {
    if (entrada.id.trim().isEmpty || !ids.add(entrada.id)) {
      throw const FormatException(
          'Listado con identificadores vacíos o repetidos.');
    }
    if (!isBackupFilename(entrada.name)) continue;
    if (!nombres.add(entrada.name)) {
      throw const FormatException('Hay varias copias con el mismo nombre.');
    }
    if (protegida != null) {
      if (entrada.id == protegida.id && entrada.name == protegida.name) {
        encontrada = true;
      }
      // Un reloj desajustado no debe borrar una subida de otro móvil más
      // reciente ni desplazar nuestra copia fuera de la retención.
      if (entrada.name.compareTo(protegida.name) > 0) continue;
    }
    propias.add(entrada);
  }
  if (!encontrada) {
    throw const FormatException(
        'La copia verificada no aparece en el listado.');
  }
  if (propias.length <= keepLast) return const [];
  propias.sort((a, b) => a.name.compareTo(b.name));
  return propias.sublist(0, propias.length - keepLast);
}

/// Cuánto historial cubre de verdad la retención configurada.
///
/// No es un adorno de la UI: "conservar 10 copias" con frecuencia diaria son
/// **10 días** de historial. Si borras algo por error y lo notas tres semanas
/// después, la copia buena ya no existe. La pantalla de ajustes lo dice con
/// todas las letras para que la cifra no se lea como "10 copias = mucho".
Duration retentionHorizon(BackupFrequency freq, int every, int keepLast) {
  final n = every < 1 ? 1 : every;
  final k = keepLast < 1 ? 1 : keepLast;
  switch (freq) {
    case BackupFrequency.daily:
      return Duration(days: n * k);
    case BackupFrequency.weekly:
      return Duration(days: 7 * n * k);
    case BackupFrequency.monthly:
      // 30 días por mes: es una estimación para enseñar ("≈ 3 meses"), no una
      // fecha con la que se decida nada.
      return Duration(days: 30 * n * k);
  }
}

/// [retentionHorizon] en texto ("≈ 3 meses de historial").
String retentionHorizonLabel(BackupFrequency freq, int every, int keepLast) {
  if (keepLast <= 0) return 'Sin límite de historial';
  final days = retentionHorizon(freq, every, keepLast).inDays;
  if (days < 14) return '≈ $days ${days == 1 ? 'día' : 'días'} de historial';
  if (days < 60) {
    final weeks = (days / 7).round();
    return '≈ $weeks ${weeks == 1 ? 'semana' : 'semanas'} de historial';
  }
  if (days < 730) {
    final months = (days / 30).round();
    return '≈ $months ${months == 1 ? 'mes' : 'meses'} de historial';
  }
  final years = (days / 365).round();
  return '≈ $years ${years == 1 ? 'año' : 'años'} de historial';
}
