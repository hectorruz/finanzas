import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/backup_service.dart';
import '../../data/validacion_copia.dart';
import '../../data/repositories/receipt_repository.dart';
import '../../data/repositories/recurring_repository.dart';
import '../dashboard/dashboard_providers.dart';
import '../sync/sync_service.dart';
import '../notifications/notification_service.dart';

String _fecha(DateTime? fecha) => fecha == null
    ? 'Fecha desconocida'
    : DateFormat('d MMM yyyy · HH:mm', 'es').format(fecha.toLocal());

Future<bool> compararDatos(
    BuildContext context, InstantaneaLocal anterior, Map<String, int> nuevos,
    {required String origen, DateTime? fecha, bool emparejar = false}) async {
  final actuales = anterior.datos.recuentos;
  final diferencia = actuales['transactions']! - nuevos['transactions']!;
  return await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
                title: Text(emparejar
                    ? 'Adoptar datos del principal'
                    : 'Restaurar copia de seguridad'),
                content: SingleChildScrollView(
                    child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text(origen),
                      Text(_fecha(fecha)),
                      const SizedBox(height: 16),
                      Table(columnWidths: const {
                        0: FlexColumnWidth(2),
                        1: FlexColumnWidth(),
                        2: FlexColumnWidth()
                      }, children: [
                        TableRow(children: [
                          const Text('Datos'),
                          const Text('Actual', textAlign: TextAlign.end),
                          Text(emparejar ? 'Nuevo' : 'Copia',
                              textAlign: TextAlign.end)
                        ]),
                        for (final e in coleccionesCopia.entries)
                          TableRow(children: [
                            Text(e.value),
                            Text('${actuales[e.key]}',
                                textAlign: TextAlign.end),
                            Text('${nuevos[e.key]}', textAlign: TextAlign.end)
                          ]),
                      ]),
                      if (diferencia > 0)
                        Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Text(
                                'Se incluirán $diferencia ${diferencia == 1 ? 'movimiento menos' : 'movimientos menos'}.',
                                style: TextStyle(
                                    color: Theme.of(ctx).colorScheme.error))),
                      const SizedBox(height: 12),
                      const Text(
                          'Se reemplazarán los datos del móvil. Se guardará un único respaldo local de los datos actuales, sin copiar las fotos.'),
                    ])),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Cancelar')),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: Text(
                          emparejar ? 'Adoptar datos' : 'Restaurar copia')),
                ],
              )) ??
      false;
}

Future<void> confirmarRestauracion(BuildContext context, WidgetRef ref,
    Restauracion operacion, String origen) async {
  final servicio = ref.read(backupServiceProvider);
  final reglas = ref.read(recurringRepositoryProvider);
  final avisos = ref.read(recurringNotificationServiceProvider);
  final mensajes = ScaffoldMessenger.of(context);
  if (!await compararDatos(
      context, operacion.anterior, operacion.nueva.recuentos,
      origen: origen, fecha: operacion.nueva.fecha)) {
    return;
  }
  await servicio.restaurar(operacion);
  if (context.mounted) {
    ref.read(syncServerControllerProvider.notifier).invalidarRevisiones();
    ref.invalidate(estadoSincronizacionProvider);
    ref.invalidate(merchantStatsProvider);
    ref.invalidate(totalBalanceProvider);
    ref.invalidate(balanceSubtotalsProvider);
  }
  var mensaje =
      'Datos restaurados. Puedes recuperar los anteriores en Copias de seguridad.';
  try {
    await reglas.materializeDue();
    await avisos.rescheduleAll(
        anteriores: operacion.anterior.datos.reglas.map((r) => r.id));
  } catch (e) {
    mensaje =
        'Datos restaurados. No se pudieron actualizar las recurrentes o sus avisos. $e';
  }
  if (mensajes.mounted) mensajes.showSnackBar(SnackBar(content: Text(mensaje)));
}

class RecuperacionLocal extends ConsumerWidget {
  const RecuperacionLocal({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final respaldo = ref.watch(recuperacionProvider);
    return respaldo.when(
      loading: () => const LinearProgressIndicator(),
      error: (e, _) =>
          ListTile(title: Text('No se puede leer el respaldo. $e')),
      data: (copia) {
        if (copia == null) {
          return const ListTile(
              title: Text('Sin respaldo local'),
              subtitle: Text(
                  'Se creará al restaurar o adoptar datos de otro móvil.'));
        }
        final totales = copia.recuentos;
        return ListTile(
          title: Text(_fecha(copia.fecha)),
          subtitle: Text(coleccionesCopia.entries
              .map((e) => '${e.value} · ${totales[e.key]}')
              .join('\n')),
          trailing: IconButton(
              tooltip: 'Eliminar respaldo',
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                final servicio = ref.read(backupServiceProvider);
                final borrar = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                            title: const Text('¿Eliminar el respaldo local?'),
                            content: const Text(
                                'Se conservarán los datos actuales y las copias de la nube.'),
                            actions: [
                              TextButton(
                                  onPressed: () => Navigator.pop(ctx, false),
                                  child: const Text('Cancelar')),
                              FilledButton(
                                  onPressed: () => Navigator.pop(ctx, true),
                                  child: const Text('Eliminar'))
                            ]));
                if (borrar == true) {
                  try {
                    await servicio.borrarRespaldo();
                  } catch (e) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                          content: Text('No se pudo borrar el respaldo. $e')));
                    }
                  }
                }
              }),
          onTap: () async {
            try {
              final operacion =
                  await ref.read(backupServiceProvider).recuperar();
              if (context.mounted && operacion != null) {
                await confirmarRestauracion(
                    context, ref, operacion, 'Recuperación local');
              }
            } catch (e) {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text('No se pudo recuperar el respaldo. $e')));
              }
            }
          },
        );
      },
    );
  }
}
