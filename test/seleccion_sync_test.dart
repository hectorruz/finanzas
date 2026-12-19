import 'package:finanzas/data/models/app_settings.dart';
import 'package:finanzas/data/models/transaction.dart';
import 'package:finanzas/data/report_config.dart';
import 'package:finanzas/features/sync/model/entity_change.dart';
import 'package:finanzas/features/sync/seleccion_sync.dart';
import 'package:finanzas/features/sync/seleccion_sync_screen.dart';
import 'package:finanzas/features/sync/sync_codec.dart';
import 'package:finanzas/features/sync/sync_settings_codec.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('el catálogo cubre todas las colecciones y preferencias transmitidas',
      () {
    final opciones = seccionesSync.values.expand((s) => s.keys).toSet();
    final ajustes = AppSettings()..reportConfig = const ReportConfig().encode();
    const codec = SyncSettingsCodec();
    final datos = codec.encode(ajustes, {}, {});
    final informe = datos.remove('reportConfig') as Map;
    expect(opciones, {
      ...SyncCollection.values.map((c) => c.name),
      ...datos.keys,
      for (final clave in informe.keys) 'report.$clave',
    });
    expect(
        codec.encode(AppSettings(), {}, {}, seleccion: SeleccionSync(opciones)),
        isEmpty);
  });

  test('pausar cuentas protege las referencias y permite objetivos', () {
    const seleccion = SeleccionSync({'account'});
    expect(seleccion.permite('transaction'), isFalse);
    expect(seleccion.permite('goal'), isTrue);
    final datos = const SyncSettingsCodec()
        .encode(AppSettings(), {}, {}, seleccion: seleccion);
    expect(datos.containsKey('paymentDefaultAccount'), isFalse);
    expect(datos.containsKey('balanceSubtotals'), isFalse);
    expect(datos['reportConfig'], isNot(contains('accountUuids')));
  });

  test('un vínculo en pausa no se transmite ni borra el vínculo local', () {
    const codec = SyncCodec();
    final original = codec.encodeTransaction(
        TransactionModel()
          ..date = DateTime(2026)
          ..receiptId = 3,
        (_, id) => id?.toString());
    final parcial = const SeleccionSync({'receipt'}).proyectar(original);
    expect(parcial.data.containsKey('receiptUuid'), isFalse);
    expect(original.data['receiptUuid'], '3');
    final local = TransactionModel()..receiptId = 42;
    codec.applyTransaction(local, parcial, (_, uuid) => null);
    expect(local.receiptId, 42);
  });

  testWidgets('se puede marcar todo, una opción y una sección', (tester) async {
    await tester.pumpWidget(const ProviderScope(
        child: MaterialApp(
      home: SeleccionSyncScreen(excluidas: []),
    )));
    await tester.tap(find.text('Desmarcar todo'));
    await tester.pumpAndSettle();
    expect(find.text('0 de 6 activas'), findsWidgets);
    await tester.tap(find.text('Cuentas'));
    await tester.pumpAndSettle();
    expect(find.text('1 de 6 activas'), findsOneWidget);
    await tester.tap(find
        .byWidgetPredicate((w) => w is Checkbox && w.semanticLabel == 'Datos'));
    await tester.pumpAndSettle();
    expect(find.text('6 de 6 activas'), findsOneWidget);
    await tester.tap(find.text('Marcar todo'));
    await tester.pumpAndSettle();
    expect(find.textContaining('En pausa.'), findsNothing);
  });
}
