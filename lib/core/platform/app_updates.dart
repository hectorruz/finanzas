import 'dart:async';

import 'package:flutter/services.dart';

/// La descarga y el instalador viven en Android y sobreviven al cierre de Flutter.
class AppUpdateStatus {
  const AppUpdateStatus({
    required this.installedVersion,
    required this.phase,
    this.availableVersion,
    this.lastCheckedAt,
    this.message,
    this.pendingPath,
    this.notas,
    this.pospuestaHasta,
    this.errorComprobacion,
    this.errorWear,
    this.puedeDescargar = false,
    this.abrirActualizaciones = false,
  });

  final String installedVersion;
  final String phase;
  final String? availableVersion;
  final DateTime? lastCheckedAt;
  final String? message;
  final String? pendingPath;
  final String? notas;
  final DateTime? pospuestaHasta;
  final String? errorComprobacion;
  final String? errorWear;
  final bool puedeDescargar;
  final bool abrirActualizaciones;

  bool get canInstall => pendingPath?.isNotEmpty == true;
  bool get descargando => phase == 'esperando_wifi' || phase == 'descargando';
  bool get ofreceActualizacion =>
      availableVersion != null && (phase == 'disponible' || canInstall);

  bool avisoPendiente(DateTime ahora) =>
      ofreceActualizacion && !(pospuestaHasta?.isAfter(ahora) ?? false);

  factory AppUpdateStatus.fromMap(Map<Object?, Object?> map) {
    DateTime? fecha(String clave) {
      final millis = map[clave] as int?;
      return millis == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(millis);
    }

    return AppUpdateStatus(
      installedVersion: map['versionInstalada'] as String? ?? '1.0.0',
      phase: map['fase'] as String? ?? 'actualizada',
      availableVersion: map['versionDisponible'] as String?,
      lastCheckedAt: fecha('ultimaComprobacion'),
      message: map['mensaje'] as String?,
      pendingPath: map['rutaPendiente'] as String?,
      notas: map['notas'] as String?,
      pospuestaHasta: fecha('pospuestaHasta'),
      errorComprobacion: map['errorComprobacion'] as String?,
      errorWear: map['errorWear'] as String?,
      puedeDescargar: map['puedeDescargar'] == true,
      abrirActualizaciones: map['abrirActualizaciones'] == true,
    );
  }
}

class AppUpdates {
  static const _channel = MethodChannel('com.example.finanzas/updates');

  Stream<void> cambios() {
    late final StreamController<void> eventos;
    eventos = StreamController<void>(
      onListen: () => _channel.setMethodCallHandler((call) async {
        if (call.method == 'estadoCambiado') eventos.add(null);
      }),
      onCancel: () => _channel.setMethodCallHandler(null),
    );
    return eventos.stream;
  }

  Future<AppUpdateStatus> status() => _estado('getStatus');

  Future<AppUpdateStatus> checkNow() => _estado('checkNow');

  Future<AppUpdateStatus> descargar(String version) =>
      _estado('download', version);

  Future<AppUpdateStatus> posponer(String version) =>
      _estado('remindLater', version);

  Future<bool> installPending(String version) async =>
      await _channel.invokeMethod<bool>('installPending', version) ?? false;

  Future<AppUpdateStatus> _estado(String metodo, [String? version]) async {
    final raw =
        await _channel.invokeMapMethod<Object?, Object?>(metodo, version);
    return AppUpdateStatus.fromMap(raw ?? const {});
  }
}
