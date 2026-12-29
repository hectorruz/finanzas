import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'fechas_civiles.dart';

/// Emite al llegar la medianoche o al volver de una suspensión que la cruzó.
final diaCivilProvider = StreamProvider.autoDispose<DateTime>((ref) {
  final dias = StreamController<DateTime>();
  DateTime? ultimo;
  Timer? reloj;
  void actualizar() {
    reloj?.cancel();
    final ahora = DateTime.now();
    final hoy = inicioDia(ahora);
    if (hoy != ultimo) {
      ultimo = hoy;
      dias.add(hoy);
    }
    reloj = Timer(desplazarDias(hoy, 1).difference(ahora), actualizar);
  }

  final ciclo = AppLifecycleListener(onResume: actualizar);
  actualizar();
  ref.onDispose(() {
    ciclo.dispose();
    reloj?.cancel();
    unawaited(dias.close());
  });
  return dias.stream;
});
