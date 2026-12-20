import 'money.dart';

/// Una fracción de euros conserva el resto al encadenar divisiones y productos.
/// Solo al confirmar o pulsar igual se redondea una vez al céntimo.
class _Fraccion {
  _Fraccion(this.n, this.d);
  final BigInt n, d;
  _Fraccion operator -() => _Fraccion(-n, d);
  _Fraccion operator +(_Fraccion b) => _Fraccion(n * b.d + b.n * d, d * b.d);
  _Fraccion operator -(_Fraccion b) => this + (-b);
  _Fraccion operator *(_Fraccion b) => _Fraccion(n * b.n, d * b.d);
  _Fraccion operator /(_Fraccion b) {
    if (b.n == BigInt.zero) throw const FormatException('División entre cero');
    return _Fraccion(n * b.d, d * b.n);
  }

  int? get centimos {
    final divisor = d.abs();
    final valor = (n.abs() * BigInt.from(100) + (divisor >> 1)) ~/ divisor;
    if (valor > BigInt.from(Money.maxCents)) return null;
    return valor.toInt() * n.sign * d.sign;
  }
}

/// Evalúa una expresión aritmética (`+ − × ÷`, paréntesis, decimales con coma o
/// punto). Devuelve `null` si la expresión no es válida o está incompleta.
int? evaluarCentimos(String input) {
  final normalized = input
      .replaceAll('×', '*')
      .replaceAll('÷', '/')
      .replaceAll('−', '-')
      .replaceAll(',', '.');
  if (normalized.trim().isEmpty) return null;
  try {
    final parser = _ExprParser(normalized);
    return parser.parse().centimos;
  } on FormatException {
    return null;
  }
}

/// Analizador descendente recursivo con precedencia:
/// `expr := term (('+'|'-') term)*`,
/// `term := factor (('*'|'/') factor)*`,
/// `factor := number | ('-'|'+') factor | '(' expr ')'`.
class _ExprParser {
  _ExprParser(this.s);

  final String s;
  int _pos = 0;

  _Fraccion parse() {
    final value = _parseExpr();
    _skipSpaces();
    if (_pos != s.length) throw const FormatException('sobra texto');
    return value;
  }

  void _skipSpaces() {
    while (_pos < s.length && s[_pos] == ' ') {
      _pos++;
    }
  }

  _Fraccion _parseExpr() {
    var value = _parseTerm();
    while (true) {
      _skipSpaces();
      if (_pos >= s.length) break;
      final c = s[_pos];
      if (c == '+') {
        _pos++;
        value += _parseTerm();
      } else if (c == '-') {
        _pos++;
        value -= _parseTerm();
      } else {
        break;
      }
    }
    return value;
  }

  _Fraccion _parseTerm() {
    var value = _parseFactor();
    while (true) {
      _skipSpaces();
      if (_pos >= s.length) break;
      final c = s[_pos];
      if (c == '*') {
        _pos++;
        value *= _parseFactor();
      } else if (c == '/') {
        _pos++;
        value /= _parseFactor();
      } else {
        break;
      }
    }
    return value;
  }

  _Fraccion _parseFactor() {
    _skipSpaces();
    if (_pos >= s.length) throw const FormatException('fin inesperado');
    final c = s[_pos];
    if (c == '-') {
      _pos++;
      return -_parseFactor();
    }
    if (c == '+') {
      _pos++;
      return _parseFactor();
    }
    if (c == '(') {
      _pos++;
      final value = _parseExpr();
      _skipSpaces();
      if (_pos >= s.length || s[_pos] != ')') {
        throw const FormatException('falta )');
      }
      _pos++;
      return value;
    }
    return _parseNumber();
  }

  _Fraccion _parseNumber() {
    _skipSpaces();
    final start = _pos;
    while (_pos < s.length && (_isDigit(s[_pos]) || s[_pos] == '.')) {
      _pos++;
    }
    if (_pos == start) throw const FormatException('se esperaba número');
    final value = Money.parseToCents(s.substring(start, _pos));
    if (value == null) throw const FormatException('número inválido');
    return _Fraccion(BigInt.from(value), BigInt.from(100));
  }

  bool _isDigit(String c) => c.codeUnitAt(0) >= 48 && c.codeUnitAt(0) <= 57;
}
