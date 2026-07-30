import 'package:finanzas/core/platform/app_updates.dart';
import 'package:finanzas/shared/widgets/version_update_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('convierte el estado nativo y detecta un APK instalable', () {
    final status = AppUpdateStatus.fromMap({
      'versionInstalada': '1.0.0',
      'fase': 'lista',
      'versionDisponible': '1.0.1',
      'ultimaComprobacion': 1234,
      'mensaje': 'Lista para instalar',
      'rutaPendiente': '/tmp/finanzas-v1.0.1.apk',
    });

    expect(status.installedVersion, '1.0.0');
    expect(status.availableVersion, '1.0.1');
    expect(status.phase, 'lista');
    expect(status.lastCheckedAt?.millisecondsSinceEpoch, 1234);
    expect(status.canInstall, isTrue);
  });

  test('tolera un mapa vacío mientras Android inicializa', () {
    final status = AppUpdateStatus.fromMap(const {});
    expect(status.installedVersion, '1.0.0');
    expect(status.phase, 'actualizada');
    expect(status.canInstall, isFalse);
  });

  testWidgets('muestra versión real y permite buscar ahora', (tester) async {
    var busquedas = 0;
    const actual = AppUpdateStatus(
      installedVersion: '1.0.0',
      phase: 'actualizada',
      message: 'Finanzas está actualizada',
    );
    const error = AppUpdateStatus(
      installedVersion: '1.0.0',
      phase: 'error',
      message: 'GitHub no está disponible',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VersionUpdateTile(
            cargarEstado: () async => actual,
            buscarAhora: () async {
              busquedas++;
              return error;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Finanzas · v1.0.0'), findsOneWidget);
    await tester.tap(find.text('Buscar ahora'));
    await tester.pumpAndSettle();

    expect(busquedas, 1);
    expect(find.text('GitHub no está disponible'), findsOneWidget);
  });

  testWidgets('ofrece instalar cuando hay un APK verificado', (tester) async {
    var instalaciones = 0;
    const lista = AppUpdateStatus(
      installedVersion: '1.0.0',
      availableVersion: '1.0.1',
      phase: 'lista',
      pendingPath: '/apk/finanzas-v1.0.1.apk',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VersionUpdateTile(
            cargarEstado: () async => lista,
            instalar: () async {
              instalaciones++;
              return true;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Instalar'));
    await tester.pumpAndSettle();

    expect(instalaciones, 1);
  });
}
