import 'package:flutter/material.dart';

import 'registro_cambios.dart';

class HistorialCambiosScreen extends StatefulWidget {
  const HistorialCambiosScreen({super.key});

  @override
  State<HistorialCambiosScreen> createState() => _HistorialCambiosScreenState();
}

class _HistorialCambiosScreenState extends State<HistorialCambiosScreen> {
  late final _registro = cargarRegistroCambios();

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Registro de cambios')),
        body: FutureBuilder<List<CambiosVersion>>(
          future: _registro,
          builder: (context, snapshot) {
            final versiones = snapshot.data;
            if (snapshot.hasError) {
              return const Center(
                  child: Text('No se pudo cargar el registro de cambios.'));
            }
            if (versiones == null) {
              return const Center(child: CircularProgressIndicator());
            }
            if (versiones.isEmpty) {
              return const Center(
                  child: Text('El registro de cambios está vacío.'));
            }
            return ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: versiones.length,
              separatorBuilder: (context, index) => const Divider(height: 32),
              itemBuilder: (context, index) {
                final entrada = versiones[index];
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('v${entrada.version}',
                        style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 8),
                    ListaNotasVersion(notas: entrada.notas),
                  ],
                );
              },
            );
          },
        ),
      );
}

class ListaNotasVersion extends StatelessWidget {
  const ListaNotasVersion({super.key, required this.notas});

  final List<String> notas;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final nota in notas)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(right: 8),
                    child: Text('•'),
                  ),
                  Expanded(child: Text(nota)),
                ],
              ),
            ),
        ],
      );
}
