import 'package:finanzas/data/models/receipt.dart';
import 'package:finanzas/data/repositories/receipt_repository.dart';
import 'package:finanzas/features/receipts/receipts_screen.dart';
import 'package:finanzas/features/web/pages/web_goals_page.dart';
import 'package:finanzas/features/web/web_models.dart';
import 'package:finanzas/features/web/web_providers.dart';
import 'package:finanzas/shared/widgets/money_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() => initializeDateFormatting('es_ES'));
  void sinImportes(WidgetTester tester) {
    final cifras = RegExp(r'€|12,34|98,76|86,42|45,67');
    expect(find.textContaining(cifras), findsNothing);
    expect(find.bySemanticsLabel(cifras), findsNothing);
    final arbol = tester
        .binding.renderViews.single.owner!.semanticsOwner!.rootSemanticsNode!
        .toStringDeep();
    expect(arbol, isNot(matches(cifras)));
  }

  testWidgets('Tickets y ranking no revelan importes al lector de pantalla',
      (tester) async {
    final ticket = Receipt()
      ..merchant = 'Tienda'
      ..totalCents = 1234
      ..date = DateTime(2026, 1, 31);
    await tester.pumpWidget(ProviderScope(overrides: [
      hideAmountsProvider.overrideWithValue(true),
      receiptsProvider.overrideWith((ref) => Stream.value([ticket])),
      merchantStatsProvider.overrideWith(
          (ref) async => [(merchant: 'Tienda', totalCents: 1234, count: 1)]),
    ], child: const MaterialApp(home: ReceiptsScreen())));
    await tester.pumpAndSettle();
    expect(find.text(kHiddenAmount), findsNWidgets(2));
    sinImportes(tester);
  });

  testWidgets('Objetivos web elimina la cuota y el deslizador al cerrar el ojo',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final contenedor = ProviderContainer(overrides: [
      webGoalsProvider.overrideWith((ref) async => [
            GoalDto(
                id: 1,
                name: 'Viaje',
                targetCents: 9876,
                currentCents: 1234,
                monthlyContributionCents: 4567,
                planMode: 'deadline',
                deadline: DateTime(2040, 1, 1))
          ]),
    ]);
    addTearDown(contenedor.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: contenedor,
        child: const MaterialApp(home: Scaffold(body: WebGoalsPage()))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Viaje'));
    await tester.pumpAndSettle();
    expect(find.byType(Slider), findsOneWidget);
    expect(find.textContaining('€'), findsWidgets);
    contenedor.read(webHideAmountsProvider.notifier).state = true;
    await tester.pumpAndSettle();
    sinImportes(tester);
    expect(find.byType(Slider), findsNothing);
    expect(find.textContaining('simulador'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Editar objetivo'), findsOneWidget);
    final campos = tester.widgetList<EditableText>(find.byType(EditableText));
    expect(campos.where((c) => c.obscureText), hasLength(2));
    expect(find.bySemanticsLabel(RegExp(r'12,34|98,76|86,42|45,67')),
        findsNothing);
    final arbol = tester
        .binding.renderViews.single.owner!.semanticsOwner!.rootSemanticsNode!
        .toStringDeep();
    expect(arbol, isNot(matches(RegExp(r'12,34|98,76|86,42|45,67'))));
    await tester.ensureVisible(find.text('Cancelar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(find.text('Editar objetivo'), findsNothing);
    contenedor.read(webHideAmountsProvider.notifier).state = false;
    await tester.pumpAndSettle();
    expect(find.byType(Slider), findsOneWidget);
  });
}
