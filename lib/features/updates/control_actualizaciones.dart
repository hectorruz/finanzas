import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/platform/app_updates.dart';

final controlActualizacionesProvider =
    ChangeNotifierProvider.autoDispose<ControlActualizaciones>((ref) {
  return ControlActualizaciones(AppUpdates());
});

class ControlActualizaciones extends ChangeNotifier
    with WidgetsBindingObserver {
  ControlActualizaciones(this._app) {
    WidgetsBinding.instance.addObserver(this);
    _cambios = _app.cambios().listen((_) => consultar());
    unawaited(consultar());
  }

  final AppUpdates _app;
  late final StreamSubscription<void> _cambios;
  Timer? _temporizador;
  bool _cerrado = false;
  bool _enPrimerPlano = true;
  bool _consultaEnCurso = false;
  bool _consultaPendiente = false;
  bool _ocupado = false;
  bool _buscando = false;
  bool _dialogoAbierto = false;
  bool _aperturaSolicitada = false;
  AppUpdateStatus? _estado;
  String? _error;

  AppUpdateStatus? get estado => _estado;
  String? get error => _error;
  bool get ocupado => _ocupado;
  bool get buscando => _buscando;
  bool get debeAbrirAviso =>
      _enPrimerPlano &&
      !_dialogoAbierto &&
      !_ocupado &&
      (_aperturaSolicitada ||
          (_estado?.avisoPendiente(DateTime.now()) ?? false));

  bool iniciarDialogo() {
    if (_dialogoAbierto || _cerrado) return false;
    _dialogoAbierto = true;
    _aperturaSolicitada = false;
    return true;
  }

  void cerrarDialogo() {
    _dialogoAbierto = false;
    if (!_cerrado) notifyListeners();
  }

  Future<void> buscar() => _accion(() async {
        _buscando = true;
        final estado = await _app.checkNow();
        _actualizar(estado);
        _aperturaSolicitada |=
            !_dialogoAbierto && estado.availableVersion != null;
      });

  Future<void> descargar(String version) =>
      _accion(() async => _actualizar(await _app.descargar(version)));

  Future<void> posponer(String version) =>
      _accion(() async => _actualizar(await _app.posponer(version)));

  Future<void> instalar(String version) => _accion(() async {
        if (!await _app.installPending(version)) {
          throw StateError('El APK verificado ya no está disponible.');
        }
      });

  Future<void> consultar() async {
    if (_cerrado || !_enPrimerPlano) return;
    if (_consultaEnCurso || _ocupado) {
      _consultaPendiente = true;
      return;
    }
    _consultaEnCurso = true;
    try {
      final estado = await _app.status();
      if (!_cerrado && !_ocupado) _actualizar(estado);
      if (!_cerrado && !_dialogoAbierto) {
        _aperturaSolicitada |= estado.abrirActualizaciones;
      }
    } catch (error) {
      if (!_cerrado && !_ocupado) _error = 'No se pudo leer el estado. $error';
    } finally {
      _consultaEnCurso = false;
      _notificarYReprogramar();
    }
  }

  Future<void> _accion(Future<void> Function() ejecutar) async {
    if (_ocupado || _cerrado) return;
    _ocupado = true;
    _error = null;
    try {
      final operacion = ejecutar();
      notifyListeners();
      await operacion;
    } catch (error) {
      if (!_cerrado) _error = 'No se pudo actualizar. $error';
    } finally {
      _ocupado = false;
      _buscando = false;
      _notificarYReprogramar();
    }
  }

  void _actualizar(AppUpdateStatus estado) {
    if (_cerrado) return;
    _estado = estado;
  }

  void _notificarYReprogramar() {
    if (_cerrado) return;
    notifyListeners();
    _temporizador?.cancel();
    if (!_enPrimerPlano || _ocupado) return;
    if (_consultaPendiente && !_consultaEnCurso) {
      _consultaPendiente = false;
      unawaited(consultar());
      return;
    }
    if (_estado?.descargando ?? false) {
      _temporizador = Timer(const Duration(seconds: 2), consultar);
    } else if (_estado?.pospuestaHasta case final fecha?) {
      final espera = fecha.difference(DateTime.now());
      if (espera > Duration.zero) _temporizador = Timer(espera, consultar);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _enPrimerPlano = state == AppLifecycleState.resumed;
    if (_enPrimerPlano) {
      unawaited(consultar());
    } else {
      _temporizador?.cancel();
    }
  }

  @override
  void dispose() {
    _cerrado = true;
    _temporizador?.cancel();
    unawaited(_cambios.cancel());
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
