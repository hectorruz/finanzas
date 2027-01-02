import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/models/enums.dart';
import '../../../data/repositories/tree.dart';
import '../dialogs/web_category_dialog.dart';
import '../web_models.dart';
import '../web_providers.dart';
import '../widgets/web_pickers.dart';
import '../widgets/web_ui.dart';

/// Categorías: dos árboles (Gastos e Ingresos) con CRUD y subcategorías.
class WebCategoriesPage extends ConsumerWidget {
  const WebCategoriesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categoriesAsync = ref.watch(webCategoriesProvider);

    return WebPage(
      title: 'Categorías',
      actions: [
        IconButton(
          tooltip: 'Refrescar',
          icon: const Icon(Icons.refresh),
          onPressed: () => bumpWebRefresh(ref),
        ),
      ],
      child: categoriesAsync.when(
        skipLoadingOnReload: true,
        loading: () => const Padding(
          padding: EdgeInsets.all(48),
          child: Center(child: CircularProgressIndicator()),
        ),
        error: (e, _) => Text('Error: $e'),
        data: (_) => const Column(
          children: [
            _CategoryPanel(kind: CategoryKind.expense),
            SizedBox(height: 16),
            _CategoryPanel(kind: CategoryKind.income),
          ],
        ),
      ),
    );
  }
}

class _CategoryPanel extends ConsumerStatefulWidget {
  const _CategoryPanel({required this.kind});
  final CategoryKind kind;

  @override
  ConsumerState<_CategoryPanel> createState() => _CategoryPanelState();
}

class _CategoryPanelState extends ConsumerState<_CategoryPanel> {
  int? _principal;
  final _plegadas = <int>{};

  @override
  Widget build(BuildContext context) {
    final kind = widget.kind;
    final isExpense = kind == CategoryKind.expense;
    final tree = ref.watch(isExpense
        ? webExpenseCategoryTreeProvider
        : webIncomeCategoryTreeProvider);
    final scheme = Theme.of(context).colorScheme;

    return WebCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(isExpense ? Icons.south_east : Icons.north_east,
                  color: isExpense ? scheme.error : Colors.green),
              const SizedBox(width: 8),
              Text(isExpense ? 'Gastos' : 'Ingresos',
                  style: Theme.of(context).textTheme.titleMedium),
              const Spacer(),
              TextButton.icon(
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Añadir'),
                onPressed: () => showDialog(
                    context: context,
                    builder: (_) => WebCategoryDialog(kind: kind)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (tree.isEmpty)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Center(child: Text('Sin categorías.')),
            )
          else
            LayoutBuilder(builder: (context, constraints) {
              final ancho = constraints.maxWidth >= 640;
              final principales = tree.where((fila) => fila.depth == 0);
              final actual = principales
                      .where((fila) => fila.item.id == _principal)
                      .firstOrNull ??
                  principales.first;
              final padres = {for (final fila in tree) fila.item.parentId};
              final visibles = filasVisibles(
                tree,
                id: (fila) => fila.item.id,
                nivel: (fila) => fila.depth,
                plegadas: _plegadas,
                principal: ancho ? actual.item.id : null,
              );
              Widget fila(WebTreeRow<CategoryDto> entrada) => _row(
                    entrada,
                    tieneHijas: padres.contains(entrada.item.id),
                    ancho: ancho,
                    seleccionada: ancho && entrada == actual,
                  );
              if (!ancho) return Column(children: visibles.map(fila).toList());
              final hijas = visibles.where((entrada) => entrada.depth > 0);
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _columna('Categorías principales', principales.map(fila)),
                  const SizedBox(width: 20),
                  _columna('Subcategorías de ${actual.item.name}', [
                    if (hijas.isNotEmpty)
                      ...hijas.map(fila)
                    else if (_plegadas.contains(actual.item.id) &&
                        padres.contains(actual.item.id))
                      TextButton(
                        onPressed: () => _seleccionar(actual.item.id),
                        child: const Text('Mostrar subcategorías'),
                      )
                    else
                      const ListTile(title: Text('Sin subcategorías.')),
                  ]),
                ],
              );
            }),
        ],
      ),
    );
  }

  Widget _columna(String titulo, Iterable<Widget> filas) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(titulo, style: Theme.of(context).textTheme.titleSmall),
          const Divider(),
          ConstrainedBox(
            constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.55),
            child: SingleChildScrollView(
              primary: false,
              child: Column(children: filas.toList()),
            ),
          ),
        ],
      ),
    );
  }

  void _seleccionar(int id) {
    setState(() {
      _principal = id;
      _plegadas.remove(id);
    });
  }

  Widget _row(
    WebTreeRow<CategoryDto> row, {
    required bool tieneHijas,
    required bool ancho,
    required bool seleccionada,
  }) {
    final kind = widget.kind;
    final c = row.item;
    final principal = ancho && row.depth == 0;
    final plegada = _plegadas.contains(c.id) || (principal && !seleccionada);
    final nivel = ancho && !principal ? row.depth - 1 : row.depth;
    return Padding(
      padding: EdgeInsets.only(left: nivel.clamp(0, 5) * 16.0),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
        dense: true,
        selected: seleccionada,
        selectedTileColor: Theme.of(context).colorScheme.secondaryContainer,
        onTap: principal ? () => _seleccionar(c.id) : null,
        leading: WebColorDot(
          size: 32,
          colorValue: c.colorValue,
          icon: webIconFor(c.iconName),
        ),
        title: Text(c.name),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (tieneHijas)
              IconButton(
                tooltip: plegada ? 'Desplegar ${c.name}' : 'Plegar ${c.name}',
                icon: Icon(plegada ? Icons.expand_more : Icons.expand_less),
                onPressed: () {
                  if (principal && plegada) {
                    _seleccionar(c.id);
                    return;
                  }
                  setState(() {
                    if (plegada) {
                      _plegadas.remove(c.id);
                    } else {
                      _plegadas.add(c.id);
                    }
                  });
                },
              ),
            PopupMenuButton<String>(
              onSelected: (v) => showDialog(
                context: context,
                builder: (_) => v == 'edit'
                    ? WebCategoryDialog(kind: kind, existing: c)
                    : WebCategoryDialog(kind: kind, parentId: c.id),
              ),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'edit', child: Text('Editar')),
                PopupMenuItem(value: 'sub', child: Text('Añadir subcategoría')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
