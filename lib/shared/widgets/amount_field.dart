import 'package:flutter/material.dart';

import '../../core/money/money.dart';
import 'calculator_sheet.dart';

/// Campo de texto para introducir importes en euros.
///
/// Expone el valor ya convertido a **céntimos** mediante [onChangedCents].
/// Acepta coma o punto como separador decimal.
class AmountField extends StatefulWidget {
  const AmountField({
    super.key,
    this.initialCents,
    required this.onChangedCents,
    this.label = 'Importe',
    this.autofocus = false,
    this.allowZero = false,
    this.negativos = false,
  });

  final int? initialCents;
  final ValueChanged<int?> onChangedCents;
  final String label;
  final bool autofocus;
  final bool allowZero;
  final bool negativos;

  @override
  State<AmountField> createState() => _AmountFieldState();
}

class _AmountFieldState extends State<AmountField> {
  late final TextEditingController _controller;
  bool _editado = false;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialCents;
    _controller = TextEditingController(
      text: initial == null ? '' : Money.paraEditar(initial),
    );
  }

  @override
  void didUpdateWidget(covariant AmountField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_editado || oldWidget.initialCents == widget.initialCents) return;
    final cents = widget.initialCents;
    _controller.text = cents == null ? '' : Money.paraEditar(cents);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _openCalculator() async {
    final cents = await showCalculatorSheet(
      context,
      initialCents: Money.parseToCents(_controller.text),
    );
    if (cents == null || !mounted) return;
    final text = Money.paraEditar(cents);
    setState(() => _controller.text = text);
    _cambio(text);
  }

  String? _validar(String? texto) => Money.validarEntrada(texto,
      opcional: widget.allowZero, negativos: widget.negativos);

  void _cambio(String texto) {
    _editado = true;
    widget.onChangedCents(
        _validar(texto) == null ? Money.parseToCents(texto) : null);
  }

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: _controller,
      autofocus: widget.autofocus,
      keyboardType: TextInputType.numberWithOptions(
          decimal: true, signed: widget.negativos),
      autovalidateMode: AutovalidateMode.onUserInteraction,
      decoration: InputDecoration(
        labelText: widget.label,
        suffixText: '€',
        prefixIcon: const Icon(Icons.euro),
        suffixIcon: IconButton(
          icon: const Icon(Icons.calculate_outlined),
          tooltip: 'Calculadora',
          onPressed: _openCalculator,
        ),
      ),
      validator: _validar,
      onChanged: _cambio,
    );
  }
}
