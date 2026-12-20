import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

Future<bool> revisarReactivacion(
        BuildContext context, String motivo, DateTime fecha) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reactivar recurrente'),
        content: Text(
            '$motivo. La próxima fecha es el ${DateFormat("dd/MM/yyyy").format(fecha)}. '
            'Se generarán también los vencimientos pendientes desde esa fecha.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Revisar fecha')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Reactivar')),
        ],
      ),
    ) ??
    false;
