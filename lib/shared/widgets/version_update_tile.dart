import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/platform/app_updates.dart';

typedef CargarEstadoActualizacion = Future<AppUpdateStatus> Function();
typedef AbrirActualizacion = Future<bool> Function();

/// Pie de Ajustes que refleja el estado nativo incluso si las notificaciones
/// están desactivadas.
class VersionUpdateTile extends StatefulWidget {
  const VersionUpdateTile({
    super.key,
    this.cargarEstado,
    this.buscarAhora,
    this.instalar,
  });

  final CargarEstadoActualizacion? cargarEstado;
  final CargarEstadoActualizacion? buscarAhora;
  final AbrirActualizacion? instalar;

  @override
  State<VersionUpdateTile> createState() => _VersionUpdateTileState();
}

class _VersionUpdateTileState extends State<VersionUpdateTile> {
  AppUpdateStatus? _status;
  Object? _error;
  bool _checking = false;

  CargarEstadoActualizacion get _cargar =>
      widget.cargarEstado ?? AppUpdates.status;
  CargarEstadoActualizacion get _buscar =>
      widget.buscarAhora ?? AppUpdates.checkNow;
  AbrirActualizacion get _instalar =>
      widget.instalar ?? AppUpdates.installPending;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final status = await _cargar();
      if (mounted) {
        setState(() {
          _status = status;
          _error = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  Future<void> _check() async {
    setState(() {
      _checking = true;
      _error = null;
    });
    try {
      final status = await _buscar();
      if (mounted) setState(() => _status = status);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _install() async {
    final opened = await _instalar();
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('El APK verificado ya no está disponible.'),
        ),
      );
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    final version = status?.installedVersion ?? '1.0.0';
    final detail = _error == null
        ? _statusText(status)
        : 'No se pudo leer el estado: $_error';
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 24),
      leading: const Icon(Icons.system_update_outlined),
      title: Text('Finanzas · v$version'),
      subtitle: Text(detail),
      onTap:
          status?.canInstall == true ? _install : (_checking ? null : _check),
      trailing: _checking
          ? const SizedBox.square(
              dimension: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : status?.canInstall == true
              ? FilledButton.tonal(
                  onPressed: _install,
                  child: const Text('Instalar'),
                )
              : TextButton.icon(
                  onPressed: _check,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Buscar ahora'),
                ),
    );
  }

  String _statusText(AppUpdateStatus? status) {
    if (status == null) return 'Consultando versión…';
    final checked = status.lastCheckedAt == null
        ? ''
        : ' · ${DateFormat('d MMM, HH:mm', 'es_ES').format(status.lastCheckedAt!)}';
    return switch (status.phase) {
      'esperando_wifi' =>
        'v${status.availableVersion} disponible; esperando Wi-Fi$checked',
      'descargando' => 'Descargando v${status.availableVersion}$checked',
      'lista' => 'v${status.availableVersion} lista para instalar$checked',
      'error' => '${status.message ?? 'Falló la actualización'}$checked',
      _ => '${status.message ?? 'Finanzas está actualizada'}$checked',
    };
  }
}
