import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/settings_repository.dart';
import 'seleccion_sync.dart';

class SeleccionSyncScreen extends ConsumerStatefulWidget {
  const SeleccionSyncScreen({super.key, required this.excluidas});
  final List<String> excluidas;

  @override
  ConsumerState<SeleccionSyncScreen> createState() =>
      _SeleccionSyncScreenState();
}

class _SeleccionSyncScreenState extends ConsumerState<SeleccionSyncScreen> {
  late final _excluidas = widget.excluidas.toSet();
  bool _guardando = false;

  void _marcar(Iterable<String> claves, bool activar) {
    setState(() {
      if (activar) {
        _excluidas.removeAll(claves);
      } else {
        _excluidas.addAll(claves);
      }
    });
  }

  Future<void> _guardar() async {
    setState(() => _guardando = true);
    try {
      final valores = _excluidas.toList();
      await ref
          .read(settingsRepositoryProvider)
          .update((s) => s.syncExclusions = valores);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      setState(() => _guardando = false);
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo guardar la selección. $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final seleccion = SeleccionSync(_excluidas);
    final todas = seccionesSync.values.expand((s) => s.keys);
    return Scaffold(
      appBar: AppBar(title: const Text('Qué sincronizar')),
      body: AbsorbPointer(
        absorbing: _guardando,
        child: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            const Text(
                'Solo se sincroniza lo que permitan ambos móviles. Los datos viajan en ambos sentidos y los ajustes los envía el principal.'),
            const SizedBox(height: 8),
            const Text(
                'Los cambios se aplican en la próxima sesión. Desmarcar una opción conserva los datos locales. Al reactivarla se recuperan los cambios pendientes.'),
            Wrap(alignment: WrapAlignment.end, children: [
              TextButton(
                  onPressed: () => _marcar(todas, true),
                  child: const Text('Marcar todo')),
              TextButton(
                  onPressed: () => _marcar(todas, false),
                  child: const Text('Desmarcar todo')),
            ]),
            for (final seccion in seccionesSync.entries)
              _seccion(seccion.key, seccion.value, seleccion),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.all(12),
        child: FilledButton(
            onPressed: _guardando ? null : _guardar,
            child: const Text('Guardar selección')),
      ),
    );
  }

  Widget _seccion(
      String nombre, Map<String, String> opciones, SeleccionSync seleccion) {
    final marcadas = opciones.keys.where((k) => !_excluidas.contains(k)).length;
    final activas = opciones.keys.where(seleccion.permite).length;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        initiallyExpanded: nombre == 'Datos',
        leading: Checkbox(
          semanticLabel: nombre,
          tristate: true,
          value: marcadas == 0
              ? false
              : marcadas == opciones.length
                  ? true
                  : null,
          onChanged: (_) => _marcar(opciones.keys, marcadas != opciones.length),
        ),
        title: Text(nombre),
        subtitle: Text('$activas de ${opciones.length} activas'),
        children: [
          for (final opcion in opciones.entries)
            CheckboxListTile(
              title: Text(opcion.value),
              subtitle: seleccion.bloqueada(opcion.key)
                  ? Text('En pausa. Activa ${seleccion.requisito(opcion.key)}.')
                  : null,
              value: !_excluidas.contains(opcion.key),
              onChanged: (v) => _marcar([opcion.key], v!),
            ),
        ],
      ),
    );
  }
}
