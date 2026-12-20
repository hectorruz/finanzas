import 'package:flutter/material.dart';

import '../../../core/money/money.dart';

/// Campo de importe (euros) para la webapp. Expone el valor en **céntimos** vía
/// [onChangedCents]. Acepta coma o punto como separador decimal, igual que el
/// móvil, pero sin calculadora (en escritorio se teclea con el teclado numérico).
class WebAmountField extends StatefulWidget {
  const WebAmountField({
    super.key,
    this.initialCents,
    required this.onChangedCents,
    this.label = 'Importe',
    this.autofocus = false,
    this.controller,
    this.opcional = false,
    this.ocultar = false,
    this.negativos = false,
  });

  final int? initialCents;
  final ValueChanged<int?> onChangedCents;
  final String label;
  final bool autofocus;
  final bool opcional, negativos, ocultar;

  /// Controlador opcional (si el diálogo necesita leer/limpiar el texto).
  final TextEditingController? controller;

  @override
  State<WebAmountField> createState() => _WebAmountFieldState();
}

class _WebAmountFieldState extends State<WebAmountField> {
  late final TextEditingController _controller;
  bool _ownsController = false;

  @override
  void initState() {
    super.initState();
    _controller = widget.controller ?? TextEditingController();
    _ownsController = widget.controller == null;
    if (widget.initialCents != null && _controller.text.isEmpty) {
      _controller.text = Money.paraEditar(widget.initialCents!);
    }
  }

  @override
  void dispose() {
    if (_ownsController) _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    String? validar(String? texto) => Money.validarEntrada(texto,
        opcional: widget.opcional, negativos: widget.negativos);
    return TextFormField(
      controller: _controller,
      obscureText: widget.ocultar,
      enableSuggestions: false,
      autofocus: widget.autofocus,
      keyboardType: TextInputType.numberWithOptions(
          decimal: true, signed: widget.negativos),
      autovalidateMode: AutovalidateMode.onUserInteraction,
      validator: validar,
      decoration: InputDecoration(
        labelText: widget.label,
        suffixText: '€',
        prefixIcon: const Icon(Icons.euro),
      ),
      onChanged: (v) => widget
          .onChangedCents(validar(v) == null ? Money.parseToCents(v) : null),
    );
  }
}
