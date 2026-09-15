import 'report_config.dart';

/// Datos mínimos del árbol; se mantiene sin Isar para probar el cálculo.
typedef ReportCategoryNode = ({String name, int? parentId});
typedef ReportCategoryLine =
    ({String label, int cents, int depth, bool subtotal});

/// Un filtro de categoría principal abarca toda su rama, incluso con ciclos
/// accidentales en los datos persistidos.
bool categoryMatchesSelection(
  int? id,
  Set<int> selected,
  Map<int, int?> parentById,
) {
  if (selected.isEmpty) return true;
  final seen = <int>{};
  while (id != null && seen.add(id)) {
    if (selected.contains(id)) return true;
    id = parentById[id];
  }
  return false;
}

/// Agrupa importes una sola vez. Las filas `subtotal` son informativas y no
/// deben sumarse de nuevo con sus hijas al calcular el total de la tabla.
List<ReportCategoryLine> categoryReportLines(
  Map<int?, int> amounts,
  Map<int, ReportCategoryNode> categories,
  CategoryReportView view,
  AmountSort sort,
) {
  List<int> path(int? id) {
    final ids = <int>[];
    final seen = <int>{};
    while (id != null && categories.containsKey(id) && seen.add(id)) {
      ids.add(id);
      id = categories[id]!.parentId;
    }
    return ids.reversed.toList();
  }

  String fullLabel(int? id) {
    if (id == null) return 'Sin categoría';
    final ids = path(id);
    if (ids.isEmpty) return 'Categoría #$id';
    return ids.map((i) => categories[i]!.name).join(' · ');
  }

  int? root(int? id) {
    if (id == null) return null;
    final ids = path(id);
    return ids.isEmpty ? id : ids.first;
  }

  final grouped = <int?, int>{};
  for (final e in amounts.entries) {
    grouped.update(root(e.key), (v) => v + e.value,
        ifAbsent: () => e.value);
  }

  int compare(({String label, int cents}) a, ({String label, int cents}) b) {
    final byAmount = sort == AmountSort.desc
        ? b.cents.compareTo(a.cents)
        : a.cents.compareTo(b.cents);
    return byAmount != 0 ? byAmount : a.label.compareTo(b.label);
  }

  final roots = grouped.entries.toList()
    ..sort((a, b) => compare(
        (label: fullLabel(a.key), cents: a.value),
        (label: fullLabel(b.key), cents: b.value)));

  if (view == CategoryReportView.main) {
    return [
      for (final e in roots)
        (label: fullLabel(e.key), cents: e.value, depth: 0, subtotal: false),
    ];
  }

  if (view == CategoryReportView.tree) {
    final rows = <ReportCategoryLine>[];
    for (final group in roots) {
      final members = amounts.entries
          .where((e) => root(e.key) == group.key)
          .toList();
      final hasChildren = members.any((e) => e.key != group.key);
      rows.add((
        label: fullLabel(group.key),
        cents: group.value,
        depth: 0,
        subtotal: hasChildren,
      ));
      if (!hasChildren) continue;
      members.sort((a, b) => compare(
          (label: fullLabel(a.key), cents: a.value),
          (label: fullLabel(b.key), cents: b.value)));
      for (final member in members) {
        final isDirect = member.key == group.key;
        rows.add((
          label: isDirect
              ? 'Sin subcategoría'
              : categories[member.key]?.name ?? fullLabel(member.key),
          cents: member.value,
          depth: isDirect ? 1 : path(member.key).length,
          subtotal: false,
        ));
      }
    }
    return rows;
  }

  final entries = amounts.entries.toList()
    ..sort((a, b) => compare(
        (label: fullLabel(a.key), cents: a.value),
        (label: fullLabel(b.key), cents: b.value)));
  return [
    for (final e in entries)
      (
        label: view == CategoryReportView.subcategories &&
                e.key != null && path(e.key).length <= 1
            ? '${fullLabel(e.key)} · Sin subcategoría'
            : fullLabel(e.key),
        cents: e.value,
        depth: 0,
        subtotal: false,
      ),
  ];
}
