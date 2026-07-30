import 'package:flutter/services.dart';

/// Estado persistido por el actualizador nativo. La descarga, JobScheduler y el
/// instalador viven en Android para seguir funcionando con Flutter cerrado.
class AppUpdateStatus {
  const AppUpdateStatus({
    required this.installedVersion,
    required this.phase,
    this.availableVersion,
    this.lastCheckedAt,
    this.message,
    this.pendingPath,
  });

  final String installedVersion;
  final String phase;
  final String? availableVersion;
  final DateTime? lastCheckedAt;
  final String? message;
  final String? pendingPath;

  bool get canInstall => pendingPath?.isNotEmpty == true;

  factory AppUpdateStatus.fromMap(Map<Object?, Object?> map) {
    final millis = map['ultimaComprobacion'] as int?;
    return AppUpdateStatus(
      installedVersion: map['versionInstalada'] as String? ?? '1.0.0',
      phase: map['fase'] as String? ?? 'actualizada',
      availableVersion: map['versionDisponible'] as String?,
      lastCheckedAt:
          millis == null ? null : DateTime.fromMillisecondsSinceEpoch(millis),
      message: map['mensaje'] as String?,
      pendingPath: map['rutaPendiente'] as String?,
    );
  }
}

class AppUpdates {
  static const _channel = MethodChannel('com.example.finanzas/updates');

  static Future<AppUpdateStatus> status() async {
    final raw = await _channel.invokeMapMethod<Object?, Object?>('getStatus');
    return AppUpdateStatus.fromMap(raw ?? const {});
  }

  static Future<AppUpdateStatus> checkNow() async {
    final raw = await _channel.invokeMapMethod<Object?, Object?>('checkNow');
    return AppUpdateStatus.fromMap(raw ?? const {});
  }

  static Future<bool> installPending() async =>
      await _channel.invokeMethod<bool>('installPending') ?? false;
}
