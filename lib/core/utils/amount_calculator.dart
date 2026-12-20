import 'validators.dart';

/// Exact rational number backed by [BigInt] to guarantee zero floating-point
/// rounding drift (e.g. `0.1 + 0.2 == 0.3` exact) during arithmetic.
class _Rational {
  _Rational(BigInt numerator, BigInt denominator)
    : assert(denominator != BigInt.zero) {
    if (denominator.isNegative) {
      numerator = -numerator;
      denominator = -denominator;
    }
    if (numerator == BigInt.zero) {
      this.numerator = BigInt.zero;
      this.denominator = BigInt.one;
    } else {
      final BigInt divisor = numerator.abs().gcd(denominator);
      this.numerator = numerator ~/ divisor;
      this.denominator = denominator ~/ divisor;
    }
  }

  late final BigInt numerator;
  late final BigInt denominator;

  factory _Rational.fromDecimalString(String raw) {
    final String s = raw.trim();
    if (s.isEmpty || s == '.') {
      throw const FormatException('Invalid number');
    }
    final List<String> parts = s.split('.');
    if (parts.length > 2) {
      throw const FormatException('Malformed decimal value');
    }
    final String intPart = parts[0].isEmpty ? '0' : parts[0];
    final String fracPart = parts.length == 2 ? parts[1] : '';
    if (!RegExp(r'^\d+$').hasMatch(intPart) ||
        (fracPart.isNotEmpty && !RegExp(r'^\d+$').hasMatch(fracPart))) {
      throw const FormatException('Invalid number');
    }
    if (fracPart.length > 8) {
      throw const FormatException('Too many decimal places');
    }
    final BigInt scale = BigInt.from(10).pow(fracPart.length);
    final BigInt num = BigInt.parse('$intPart$fracPart');
    return _Rational(num, scale);
  }

  _Rational operator +(_Rational other) => _Rational(
    numerator * other.denominator + other.numerator * denominator,
    denominator * other.denominator,
  );

  _Rational operator -(_Rational other) => _Rational(
    numerator * other.denominator - other.numerator * denominator,
    denominator * other.denominator,
  );

  _Rational operator *(_Rational other) =>
      _Rational(numerator * other.numerator, denominator * other.denominator);

  _Rational operator /(_Rational other) {
    if (other.numerator == BigInt.zero) {
      throw const _DivisionByZeroException();
    }
    return _Rational(
      numerator * other.denominator,
      denominator * other.numerator,
    );
  }

  _Rational operator -() => _Rational(-numerator, denominator);

  /// Rounds half-up to minor units (100 minor units = 1 major currency unit).
  BigInt toMinorUnits() {
    final BigInt scaledNum = numerator * BigInt.from(100);
    final BigInt quotient = scaledNum ~/ denominator;
    final BigInt remainder = scaledNum.remainder(denominator);
    if (remainder.abs() * BigInt.two >= denominator) {
      return scaledNum.isNegative
          ? quotient - BigInt.one
          : quotient + BigInt.one;
    }
    return quotient;
  }
}

class _DivisionByZeroException implements Exception {
  const _DivisionByZeroException();
}

class CalculationResult {
  const CalculationResult.success({
    required int this.minorUnits,
    required String this.formattedAmount,
  }) : errorMessage = null;

  const CalculationResult.failure(String this.errorMessage)
    : minorUnits = null,
      formattedAmount = null;

  final int? minorUnits;
  final String? formattedAmount;
  final String? errorMessage;

  bool get isValid => errorMessage == null && minorUnits != null;
}

/// Safe recursive-descent arithmetic evaluator supporting `+`, `-`, `*`/`×`,
/// `/`/`÷`, parentheses `( )`, unary `+`/`-`, and exact decimal arithmetic.
abstract final class AmountCalculator {
  static String normalizeExpression(String raw) => raw
      .replaceAll('×', '*')
      .replaceAll('x', '*')
      .replaceAll('X', '*')
      .replaceAll('÷', '/')
      .replaceAll('−', '-')
      .replaceAll(',', '')
      .trim();

  static String formatMinorAsInput(int minorUnits) {
    final int whole = minorUnits ~/ 100;
    final int frac = minorUnits.abs() % 100;
    if (frac == 0) return '$whole';
    return '$whole.${frac.toString().padLeft(2, '0')}';
  }

  /// Evaluates [expression] as a mathematical expression for monetary input.
  /// Set [requirePositiveAmount] when validating a final transaction amount.
  static CalculationResult evaluate(
    String expression, {
    bool requirePositiveAmount = true,
  }) {
    final String normalized = normalizeExpression(expression);
    if (normalized.isEmpty) {
      return const CalculationResult.failure('Enter an amount or calculation');
    }

    try {
      final _ExpressionParser parser = _ExpressionParser(normalized);
      final _Rational value = parser.parseExpression();
      parser.expectEnd();

      final BigInt minorBig = value.toMinorUnits();
      if (minorBig < BigInt.zero) {
        return const CalculationResult.failure('Amount cannot be negative');
      }
      if (requirePositiveAmount &&
          minorBig < BigInt.from(FinancialLimits.minAmountMinor)) {
        return const CalculationResult.failure('Amount must be greater than 0');
      }
      if (minorBig > BigInt.from(FinancialLimits.maxAmountMinor)) {
        return const CalculationResult.failure(
          'Amount exceeds maximum allowed limit',
        );
      }

      final int minor = minorBig.toInt();
      return CalculationResult.success(
        minorUnits: minor,
        formattedAmount: formatMinorAsInput(minor),
      );
    } on _DivisionByZeroException {
      return const CalculationResult.failure('Cannot divide by zero');
    } on FormatException catch (e) {
      return CalculationResult.failure(e.message);
    } catch (_) {
      return const CalculationResult.failure('Invalid expression');
    }
  }
}

class _ExpressionParser {
  _ExpressionParser(this.input);

  final String input;
  int _pos = 0;

  void _skipWhitespace() {
    while (_pos < input.length && input[_pos] == ' ') {
      _pos++;
    }
  }

  _Rational parseExpression() {
    _Rational left = _parseTerm();
    while (true) {
      _skipWhitespace();
      if (_pos < input.length && input[_pos] == '+') {
        _pos++;
        left = left + _parseTerm();
      } else if (_pos < input.length && input[_pos] == '-') {
        _pos++;
        left = left - _parseTerm();
      } else {
        break;
      }
    }
    return left;
  }

  _Rational _parseTerm() {
    _Rational left = _parseUnary();
    while (true) {
      _skipWhitespace();
      if (_pos < input.length && input[_pos] == '*') {
        _pos++;
        left = left * _parseUnary();
      } else if (_pos < input.length && input[_pos] == '/') {
        _pos++;
        left = left / _parseUnary();
      } else {
        break;
      }
    }
    return left;
  }

  _Rational _parseUnary() {
    _skipWhitespace();
    if (_pos < input.length && input[_pos] == '+') {
      _pos++;
      return _parseUnary();
    }
    if (_pos < input.length && input[_pos] == '-') {
      _pos++;
      return -_parseUnary();
    }
    return _parsePrimary();
  }

  _Rational _parsePrimary() {
    _skipWhitespace();
    if (_pos >= input.length) {
      throw const FormatException('Incomplete expression');
    }

    if (input[_pos] == '(') {
      _pos++;
      final _Rational inner = parseExpression();
      _skipWhitespace();
      if (_pos >= input.length || input[_pos] != ')') {
        throw const FormatException('Missing closing parenthesis');
      }
      _pos++;
      return inner;
    }

    final int start = _pos;
    int dotCount = 0;
    while (_pos < input.length) {
      final int code = input.codeUnitAt(_pos);
      if (code >= 48 && code <= 57) {
        _pos++;
      } else if (input[_pos] == '.') {
        dotCount++;
        if (dotCount > 1) {
          throw const FormatException('Malformed decimal value');
        }
        _pos++;
      } else {
        break;
      }
    }

    if (_pos == start) {
      throw const FormatException('Invalid expression');
    }
    final String token = input.substring(start, _pos);
    if (token == '.') {
      throw const FormatException('Invalid decimal number');
    }
    if (token.endsWith('.')) {
      throw const FormatException('Incomplete decimal number');
    }
    return _Rational.fromDecimalString(token);
  }

  void expectEnd() {
    _skipWhitespace();
    if (_pos < input.length) {
      throw const FormatException('Invalid expression');
    }
  }
}
