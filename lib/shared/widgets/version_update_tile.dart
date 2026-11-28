import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/platform/app_updates.dart';
import '../../features/updates/aviso_actualizacion.dart';
import '../../features/updates/control_actualizaciones.dart';

/// El estado de Android también está disponible sin permiso de notificaciones.
class VersionUpdateTile extends ConsumerWidget {
  const VersionUpdateTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final control = ref.watch(controlActualizacionesProvider);
    final estado = control.estado;
    final version = estado?.installedVersion;
    final verActualizacion = estado?.availableVersion != null;
    final detalle = [
      _estadoVisible(estado),
      if (control.error case final error?) error,
      if (estado?.errorComprobacion case final error?)
        'Última búsqueda: $error',
      if (estado?.errorWear case final error?) error,
    ].join('\n');

    void verCambios() => mostrarActualizacion(context, control);

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 24),
      leading: const Icon(Icons.system_update_outlined),
      title: Text(version == null ? 'Finanzas' : 'Finanzas · v$version'),
      subtitle: Text(detalle),
      onTap: verActualizacion && !control.ocupado ? verCambios : null,
      trailing: control.buscando
          ? const SizedBox.square(
              dimension: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : TextButton(
              onPressed: control.ocupado ? null : control.buscar,
              child: const Text('Buscar ahora'),
            ),
    );
  }

  String _estadoVisible(AppUpdateStatus? estado) {
    if (estado == null) return 'Consultando versión…';
    final version = estado.availableVersion;
    final fecha = estado.lastCheckedAt == null
        ? ''
        : ' · ${DateFormat('d MMM, HH:mm', 'es_ES').format(estado.lastCheckedAt!)}';
    final descripcion = switch (estado.phase) {
      'disponible' => 'v$version disponible · Ver cambios',
      'esperando_wifi' => 'v$version esperando Wi-Fi · Ver cambios',
      'descargando' => 'Descargando v$version · Ver cambios',
      'lista' => 'v$version lista para instalar · Ver cambios',
      'error' => estado.message ?? 'Falló la actualización',
      _ => estado.message ?? 'Finanzas está actualizada',
    };
    return '$descripcion$fecha';
  }
}
