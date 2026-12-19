import 'package:flutter/material.dart';

/// La conversión es explícita porque el saldo inicial suma al patrimonio.
class CuentaObjetivo extends StatelessWidget {
  const CuentaObjetivo(
      {super.key,
      required this.vinculada,
      required this.crear,
      required this.onChanged});
  final bool vinculada;
  final bool crear;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    if (vinculada) {
      return const ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(Icons.savings_outlined),
        title: Text('Cuenta independiente'),
        subtitle: Text(
            'Usa Transferencia en Movimientos o elige Objetivo en Recurrentes. Al borrar la meta se conserva la cuenta.'),
      );
    }
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: const Text('Crear cuenta independiente'),
      subtitle: Text(crear
          ? 'El ahorro inicial se sumará al saldo total. Si ya está en otra cuenta, empieza en cero y haz una transferencia.'
          : 'Actualiza el progreso con transferencias puntuales o periódicas.'),
      value: crear,
      onChanged: onChanged,
    );
  }
}

class DestinoObjetivo extends StatelessWidget {
  const DestinoObjetivo(
      {super.key,
      required this.destinos,
      required this.valor,
      required this.onChanged});
  final Map<String, String> destinos;
  final String? valor;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String>(
        key: ValueKey((valor, destinos.containsKey(valor))),
        initialValue: destinos.containsKey(valor) ? valor : null,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: 'Objetivo de destino',
          helperMaxLines: 3,
          helperText: destinos.isEmpty
              ? 'Crea un objetivo con cuenta independiente y elige otra cuenta de origen.'
              : 'La última cuota se ajustará al importe pendiente y la regla se pausará al llegar a la meta.',
        ),
        items: [
          for (final e in destinos.entries)
            DropdownMenuItem(
                value: e.key,
                child: Text(e.value, overflow: TextOverflow.ellipsis))
        ],
        onChanged: onChanged,
        validator: (v) =>
            destinos.containsKey(v) ? null : 'Selecciona un objetivo',
      );
}
