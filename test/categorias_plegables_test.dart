import 'package:finanzas/data/models/category.dart';
import 'package:finanzas/data/repositories/category_repository.dart';
import 'package:finanzas/data/repositories/tree.dart';
import 'package:finanzas/features/categories/categories_screen.dart';
import 'package:finanzas/features/web/pages/web_categories_page.dart';
import 'package:finanzas/features/web/web_models.dart';
import 'package:finanzas/features/web/web_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final categorias = [
    CategoryDto(id: 1, name: 'Casa'),
    CategoryDto(id: 2, name: 'Suministros', parentId: 1),
    CategoryDto(id: 3, name: 'Luz', parentId: 2),
    CategoryDto(id: 4, name: 'Transporte'),
    CategoryDto(id: 5, name: 'Tren', parentId: 4),
  ];

  test('el plegado respeta ramas hermanas y la principal seleccionada', () {
    final arbol = buildWebTree(categorias);
    Iterable<int> visibles(Set<int> plegadas, {int? principal}) =>
        filasVisibles(
          arbol,
          id: (fila) => fila.item.id,
          nivel: (fila) => fila.depth,
          plegadas: plegadas,
          principal: principal,
        ).map((fila) => fila.item.id);

    expect(visibles({1, 2}), [1, 4, 5]);
    expect(visibles({2}), [1, 2, 4, 5]);
    expect(visibles({}, principal: 4), [1, 4, 5]);
    expect(visibles({}, principal: 1), [1, 2, 3, 4]);
  });

  testWidgets('escritorio muestra la rama a la derecha y permite cambiarla',
      (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        webCategoriesProvider.overrideWith((ref) async => categorias)
      ],
      child: const MaterialApp(home: Scaffold(body: WebCategoriesPage())),
    ));
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.text('Luz')).dx,
        greaterThan(tester.getCenter(find.text('Casa')).dx));
    expect(find.text('Tren'), findsNothing);
    await tester.tap(find.byTooltip('Plegar Suministros'));
    await tester.pumpAndSettle();
    expect(find.text('Luz'), findsNothing);
    await tester.tap(find.text('Transporte'));
    await tester.pumpAndSettle();
    expect(find.text('Tren'), findsOneWidget);
    expect(find.text('Suministros'), findsNothing);
    await tester.tap(find.text('Casa'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Desplegar Suministros'));
    await tester.pumpAndSettle();
    expect(find.text('Luz'), findsOneWidget);
    await tester.tap(find.byTooltip('Plegar Casa'));
    await tester.pumpAndSettle();
    expect(find.text('Luz'), findsNothing);
    await tester.tap(find.byTooltip('Desplegar Casa'));
    await tester.pumpAndSettle();
    expect(find.text('Luz'), findsOneWidget);
  });

  testWidgets('Android oculta los descendientes sin afectar a las demás ramas',
      (tester) async {
    final lista = [
      for (final c in categorias)
        Category()
          ..id = c.id
          ..name = c.name
          ..parentId = c.parentId,
    ];
    await tester.pumpWidget(ProviderScope(
      overrides: [
        categoriesProvider.overrideWith((ref) => Stream.value(lista))
      ],
      child: const MaterialApp(home: CategoriesScreen()),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Plegar Casa'));
    await tester.pumpAndSettle();
    expect(find.text('Luz'), findsNothing);
    expect(find.text('Tren'), findsOneWidget);
    await tester.tap(find.byTooltip('Desplegar Casa'));
    await tester.pumpAndSettle();
    expect(find.text('Luz'), findsOneWidget);
  });
}
