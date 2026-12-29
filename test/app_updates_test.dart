import 'dart:async';
import 'dart:io';

import 'package:finanzas/core/platform/app_updates.dart';
import 'package:finanzas/features/updates/aviso_actualizacion.dart';
import 'package:finanzas/features/updates/control_actualizaciones.dart';
import 'package:finanzas/features/updates/historial_cambios_screen.dart';
import 'package:finanzas/features/updates/registro_cambios.dart';
import 'package:finanzas/shared/widgets/version_update_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _actual =
    AppUpdateStatus(installedVersion: '1.2.4', phase: 'actualizada');
const _notas = '- Las notas siguen visibles durante la descarga.';
const _disponible = AppUpdateStatus(
  installedVersion: '1.2.4',
  availableVersion: '1.3.0',
  phase: 'disponible',
  notas: _notas,
  puedeDescargar: true,
);

class _ActualizadorPruebas extends AppUpdates {
  final eventos = StreamController<void>.broadcast();
  AppUpdateStatus estado = _actual;
  int busquedas = 0;
  int descargas = 0;
  int instalaciones = 0;
  int recordatorios = 0;

  @override
  Stream<void> cambios() => eventos.stream;

  @override
  Future<AppUpdateStatus> status() async => estado;

  @override
  Future<AppUpdateStatus> checkNow() async {
    busquedas++;
    return estado;
  }

  @override
  Future<AppUpdateStatus> descargar(String version) async {
    expect(version, _disponible.availableVersion);
    descargas++;
    return estado = const AppUpdateStatus(
      installedVersion: '1.2.4',
      availableVersion: '1.3.0',
      phase: 'en_espera',
      notas: _notas,
    );
  }

  @override
  Future<AppUpdateStatus> posponer(String version) async {
    expect(version, _disponible.availableVersion);
    recordatorios++;
    return estado = AppUpdateStatus(
      installedVersion: '1.2.4',
      availableVersion: version,
      phase: 'disponible',
      puedeDescargar: true,
      notas: _notas,
      pospuestaHasta: DateTime.now().add(const Duration(hours: 24)),
    );
  }

  @override
  Future<bool> installPending(String version) async {
    expect(version, _disponible.availableVersion);
    instalaciones++;
    return true;
  }

  void publicar(AppUpdateStatus nuevo) {
    estado = nuevo;
    eventos.add(null);
  }
}

Future<void> _montar(
  WidgetTester tester,
  _ActualizadorPruebas actualizador,
) async {
  final navigator = GlobalKey<NavigatorState>();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        controlActualizacionesProvider.overrideWith(
          (_) => ControlActualizaciones(actualizador),
        ),
      ],
      child: MaterialApp(
        navigatorKey: navigator,
        builder: (_, child) => AvisoActualizacion(
          navegador: navigator,
          child: child!,
        ),
        home: const Scaffold(body: VersionUpdateTile()),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('convierte el estado nativo, incluidas notas y hora del recordatorio',
      () {
    final status = AppUpdateStatus.fromMap({
      'versionInstalada': '1.0.0',
      'fase': 'lista',
      'versionDisponible': '1.0.1',
      'ultimaComprobacion': 1234,
      'mensaje': 'Lista para instalar',
      'rutaPendiente': '/tmp/finanzas-v1.0.1.apk',
      'notas': '- Un cambio',
      'pospuestaHasta': 2345,
    });

    expect(status.installedVersion, '1.0.0');
    expect(status.availableVersion, '1.0.1');
    expect(status.phase, 'lista');
    expect(status.lastCheckedAt?.millisecondsSinceEpoch, 1234);
    expect(status.notas, '- Un cambio');
    expect(status.canInstall, isTrue);
    expect(status.avisoPendiente(DateTime.fromMillisecondsSinceEpoch(2344)),
        isFalse);
    expect(status.avisoPendiente(DateTime.fromMillisecondsSinceEpoch(2345)),
        isTrue);
  });

  test('tolera un mapa vacío mientras Android inicializa', () {
    final status = AppUpdateStatus.fromMap(const {});
    expect(status.installedVersion, '1.0.0');
    expect(status.phase, 'actualizada');
    expect(status.canInstall, isFalse);
  });

  test('distingue en el historial las notas de la beta y de la estable', () {
    final registro = leerRegistroCambios('''
## v1.8.0
- Versión final.
## v1.8.0-beta.1
- Versión de prueba.
## v1.8.0-beta.01
- Número inválido.
''');
    expect(registro.map((e) => e.version), ['1.8.0', '1.8.0-beta.1']);
    expect(notasDeActualizacion(registro, '1.8.0-beta.1', null),
        ['Versión de prueba.']);
  });

  test('usa el historial empaquetado y las notas remotas de versiones nuevas',
      () {
    final registro = leerRegistroCambios('''
# Registro de cambios

## Sin publicar
- Cambios en curso.

## v1.2.4
- Cambios de informes.

## v1.2.3
- Gastos diferidos.
''');
    expect(registro.map((entrada) => entrada.version), ['1.2.4', '1.2.3']);
    expect(notasDeActualizacion(registro, '1.2.4', 'Otro texto'),
        ['Cambios de informes.']);
    expect(
        notasDeActualizacion(
            registro, '1.3.0', '- Primera nota\r\n- Segunda nota'),
        ['Primera nota', 'Segunda nota']);
    expect(notasDeActualizacion(registro, '1.3.0', null), isEmpty);
  });

  testWidgets('muestra la versión instalada y el error de una búsqueda manual',
      (tester) async {
    final actualizador = _ActualizadorPruebas();
    addTearDown(actualizador.eventos.close);
    await _montar(tester, actualizador);
    expect(find.text('Finanzas · v1.2.4'), findsOneWidget);

    actualizador.estado = const AppUpdateStatus(
      installedVersion: '1.2.4',
      phase: 'actualizada',
      errorComprobacion: 'GitHub no está disponible',
    );
    await tester.tap(find.text('Buscar ahora'));
    await tester.pumpAndSettle();

    expect(actualizador.busquedas, 1);
    expect(find.textContaining('GitHub no está disponible'), findsOneWidget);
  });

  testWidgets('posponer no descarga y el aviso sigue accesible desde Ajustes',
      (tester) async {
    final actualizador = _ActualizadorPruebas();
    addTearDown(actualizador.eventos.close);
    await _montar(tester, actualizador);

    actualizador.publicar(_disponible);
    await tester.pumpAndSettle();
    expect(find.text('Finanzas v1.3.0'), findsOneWidget);
    expect(actualizador.descargas, 0);

    await tester.tap(find.text('Recordar más tarde'));
    await tester.pumpAndSettle();
    expect(actualizador.recordatorios, 1);
    expect(actualizador.descargas, 0);
    expect(find.byType(AlertDialog), findsNothing);

    actualizador.eventos.add(null);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    await tester.tap(find.text('Finanzas · v1.2.4'));
    await tester.pumpAndSettle();
    expect(find.text('Actualizar'), findsOneWidget);
  });

  testWidgets(
      'conserva las notas al descargar y ofrece instalar solo al terminar',
      (tester) async {
    final actualizador = _ActualizadorPruebas()..estado = _disponible;
    addTearDown(actualizador.eventos.close);
    await _montar(tester, actualizador);

    await tester.tap(find.text('Actualizar'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(actualizador.descargas, 1);
    expect(find.text('Descarga en espera.'), findsOneWidget);
    expect(find.text('Las notas siguen visibles durante la descarga.'),
        findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.text('Instalar'), findsNothing);

    actualizador.publicar(const AppUpdateStatus(
      installedVersion: '1.2.4',
      availableVersion: '1.3.0',
      phase: 'lista',
      pendingPath: '/apk/finanzas-v1.3.0.apk',
      notas: _notas,
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Instalar'));
    await tester.pumpAndSettle();
    expect(actualizador.instalaciones, 1);
  });

  testWidgets('muestra el historial incluido en la aplicación', (tester) async {
    final mensajero =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final registro = File('CHANGELOG.md');
    final ultimaVersion = leerRegistroCambios(registro.readAsStringSync()).first;
    final archivo = registro.readAsBytesSync().buffer.asByteData();
    mensajero.setMockMessageHandler('flutter/assets', (mensaje) async {
      return const StringCodec().decodeMessage(mensaje) == 'CHANGELOG.md'
          ? archivo
          : null;
    });
    rootBundle.evict('CHANGELOG.md');
    addTearDown(() {
      rootBundle.evict('CHANGELOG.md');
      mensajero.setMockMessageHandler('flutter/assets', null);
    });
    await tester.pumpWidget(const MaterialApp(home: HistorialCambiosScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Registro de cambios'), findsOneWidget);
    expect(find.text('v${ultimaVersion.version}'), findsOneWidget);
    expect(find.text(ultimaVersion.notas.first), findsOneWidget);
    expect(find.text('Sin publicar'), findsNothing);
  });
}
