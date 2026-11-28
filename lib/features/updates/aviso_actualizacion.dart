import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'control_actualizaciones.dart';
import 'historial_cambios_screen.dart';
import 'registro_cambios.dart';

/// Observa la comprobación nativa desde cualquier pantalla del móvil.
class AvisoActualizacion extends ConsumerWidget {
  const AvisoActualizacion({
    super.key,
    required this.navegador,
    required this.child,
  });

  final GlobalKey<NavigatorState> navegador;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final control = ref.watch(controlActualizacionesProvider);
    if (control.debeAbrirAviso) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        // El contexto del overlay ya está bajo el Navigator de GoRouter.
        final contexto = navegador.currentState?.overlay?.context;
        if (context.mounted && contexto != null && control.debeAbrirAviso) {
          unawaited(mostrarActualizacion(contexto, control));
        }
      });
    }
    return child;
  }
}

Future<void> mostrarActualizacion(
  BuildContext context,
  ControlActualizaciones control,
) async {
  if (!control.iniciarDialogo()) return;
  try {
    final cerrar = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _DialogoActualizacion(control: control),
    );
    // Volver desde el aviso equivale a pedir el recordatorio, incluso cuando
    // la versión ya se descargó antes de que se mostrara el diálogo.
    final estado = control.estado;
    final version = estado?.availableVersion;
    if (cerrar == null && version != null && estado!.ofreceActualizacion) {
      await control.posponer(version);
    }
  } finally {
    control.cerrarDialogo();
  }
}

class _DialogoActualizacion extends StatefulWidget {
  const _DialogoActualizacion({required this.control});

  final ControlActualizaciones control;

  @override
  State<_DialogoActualizacion> createState() => _DialogoActualizacionState();
}

class _DialogoActualizacionState extends State<_DialogoActualizacion> {
  late final _registro = cargarRegistroCambios();

  @override
  Widget build(BuildContext context) {
    final control = widget.control;
    return ListenableBuilder(
      listenable: control,
      builder: (context, _) {
        final estado = control.estado;
        final version = estado?.availableVersion;
        final descargando = estado?.descargando ?? false;
        final instalable = estado?.canInstall ?? false;
        final puedeDescargar = estado?.puedeDescargar ?? false;
        final puedePosponer = estado?.ofreceActualizacion ?? false;
        final error = control.error ?? estado?.errorComprobacion;
        return PopScope(
          canPop: !control.ocupado,
          child: AlertDialog(
            scrollable: true,
            title: Text(
                version == null ? 'Actualizaciones' : 'Finanzas v$version'),
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(switch (estado?.phase) {
                  'disponible' =>
                    'Nueva versión disponible para descargar por Wi-Fi.',
                  'esperando_wifi' => 'Esperando Wi-Fi para descargar.',
                  'descargando' => 'Descargando la actualización…',
                  'lista' =>
                    'Descarga completa. La actualización está lista para instalar.',
                  _ => estado?.message ?? 'Consulta si hay una versión nueva.',
                }),
                if (descargando || control.ocupado) ...[
                  const SizedBox(height: 12),
                  const LinearProgressIndicator(),
                ],
                if (error != null) ...[
                  const SizedBox(height: 12),
                  Text(error,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
                ],
                if (estado?.errorWear case final errorWear?) ...[
                  const SizedBox(height: 12),
                  Text(errorWear),
                ],
                if (version != null) ...[
                  const SizedBox(height: 16),
                  Text('Qué cambia',
                      style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 8),
                  FutureBuilder<List<CambiosVersion>>(
                    future: _registro,
                    builder: (context, snapshot) {
                      final notas = notasDeActualizacion(
                        snapshot.data ?? const [],
                        version,
                        estado?.notas,
                      );
                      if (notas.isNotEmpty) {
                        return ListaNotasVersion(notas: notas);
                      }
                      if (snapshot.connectionState != ConnectionState.done) {
                        return const Text('Cargando notas…');
                      }
                      return const Text(
                          'Esta versión no tiene notas disponibles.');
                    },
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: control.ocupado
                    ? null
                    : () async {
                        if (puedePosponer && version != null) {
                          await control.posponer(version);
                          if (control.error != null) return;
                        }
                        if (context.mounted) Navigator.of(context).pop(true);
                      },
                child: Text(puedePosponer ? 'Recordar más tarde' : 'Cerrar'),
              ),
              if (instalable && version != null)
                FilledButton(
                  onPressed:
                      control.ocupado ? null : () => control.instalar(version),
                  child: const Text('Instalar'),
                )
              else if (puedeDescargar && version != null)
                FilledButton(
                  onPressed:
                      control.ocupado ? null : () => control.descargar(version),
                  child: Text(
                      estado?.phase == 'error' ? 'Reintentar' : 'Actualizar'),
                )
              else if (!descargando)
                FilledButton(
                  onPressed: control.ocupado ? null : control.buscar,
                  child: const Text('Buscar ahora'),
                ),
            ],
          ),
        );
      },
    );
  }
}
