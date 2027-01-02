import 'package:finanzas/data/report_category_breakdown.dart';
import 'package:finanzas/data/report_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final categories = <int, ReportCategoryNode>{
    1: (name: 'Casa', parentId: null),
    2: (name: 'Luz', parentId: 1),
    3: (name: 'Alquiler', parentId: 1),
    4: (name: 'Coche', parentId: null),
    5: (name: 'Taller', parentId: 4),
    6: (name: 'Revisión', parentId: 5),
  };
  final amounts = <int?, int>{1: 100, 2: 300, 3: 500, 6: 200, null: 50};

  test('las vistas conservan todos los céntimos sin duplicarlos', () {
    final main = categoryReportLines(
        amounts, categories, CategoryReportView.main, AmountSort.desc);
    expect(main.map((e) => (e.label, e.cents)).toList(), [
      ('Casa', 900), ('Coche', 200), ('Sin categoría', 50),
    ]);

    for (final view in CategoryReportView.values) {
      final rows = categoryReportLines(amounts, categories, view, AmountSort.desc);
      final actual = rows.where((e) => !e.subtotal)
          .fold<int>(0, (sum, e) => sum + e.cents);
      expect(actual, 1150, reason: view.name);
    }
  });

  test('el árbol muestra el padre, las hijas y el importe directo', () {
    final rows = categoryReportLines(
        amounts, categories, CategoryReportView.tree, AmountSort.desc);
    expect(rows.first, (label: 'Casa', cents: 900, depth: 0, subtotal: true));
    expect(rows, contains((label: 'Sin subcategoría', cents: 100,
        depth: 1, subtotal: false)));
    expect(rows, contains((label: 'Revisión', cents: 200,
        depth: 3, subtotal: false)));
  });

  test('el detalle y las subcategorías distinguen las rutas', () {
    final detailed = categoryReportLines(amounts, categories,
        CategoryReportView.detailed, AmountSort.desc);
    expect(detailed, contains((label: 'Coche · Taller · Revisión',
        cents: 200, depth: 0, subtotal: false)));
    final subcategories = categoryReportLines(amounts, categories,
        CategoryReportView.subcategories, AmountSort.desc);
    expect(subcategories, contains((label: 'Casa · Sin subcategoría',
        cents: 100, depth: 0, subtotal: false)));
  });

  test('la configuración antigua mantiene el detalle y la nueva persiste', () {
    expect(ReportConfig.decode('{}').categoryView, CategoryReportView.detailed);
    const config = ReportConfig(categoryView: CategoryReportView.tree);
    expect(ReportConfig.decode(config.encode()).categoryView,
        CategoryReportView.tree);
  });

  test('el gasto hereda el Balance antiguo y después se guarda por separado', () {
    expect(ReportConfig.decode('{"balance":false}').expenseByCategory, isFalse);
    expect(ReportConfig.decode('{"balance":true}').expenseByCategory, isTrue);
    const base = ReportConfig(
        dashboardPage: false, balance: false, evolution: false, movements: false);
    final gasto = base.copyWith(expenseByCategory: true);
    final leida = ReportConfig.decode(gasto.encode());
    final opciones = leida.toOptions(from: DateTime(2026), to: DateTime(2027));
    expect(opciones.anySection, isTrue);
    expect(opciones.expenseByCategory, isTrue);
    expect(opciones.balance, isFalse);
    final balance = base.copyWith(balance: true);
    expect(ReportConfig.decode(balance.encode()).expenseByCategory, isFalse);
  });

  test('el filtro principal incluye subcategorías de varios niveles', () {
    final parents = {for (final e in categories.entries) e.key: e.value.parentId};
    expect(categoryMatchesSelection(6, {4}, parents), isTrue);
    expect(categoryMatchesSelection(2, {4}, parents), isFalse);
    expect(categoryMatchesSelection(4, {4}, parents), isTrue);
    expect(categoryMatchesSelection(null, {4}, parents), isFalse);
  });
}
