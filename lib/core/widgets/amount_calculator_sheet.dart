import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_design_tokens.dart';
import '../utils/amount_calculator.dart';
import '../utils/money_formatter.dart';

/// Opens a compact Ember-themed arithmetic calculator sheet/dialog without
/// mutating the caller's field unless the user explicitly taps Apply/Use Result.
Future<String?> showAmountCalculatorModal(
  BuildContext context, {
  String initialAmount = '',
  String currency = 'INR',
  Color accentColor = AppColors.brandStart,
}) {
  final bool isCompact = MediaQuery.sizeOf(context).width < 600;
  final String seeded = initialAmount.replaceAll(',', '').trim();
  if (isCompact) {
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.appColors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppRadius.sheet),
        ),
      ),
      builder: (_) => _AmountCalculatorContent(
        initialExpression: seeded,
        currency: currency,
        accentColor: accentColor,
      ),
    );
  }
  return showDialog<String>(
    context: context,
    builder: (_) => Dialog(
      backgroundColor: context.appColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.sheet),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: _AmountCalculatorContent(
          initialExpression: seeded,
          currency: currency,
          accentColor: accentColor,
        ),
      ),
    ),
  );
}

class _AmountCalculatorContent extends StatefulWidget {
  const _AmountCalculatorContent({
    required this.initialExpression,
    required this.currency,
    required this.accentColor,
  });

  final String initialExpression;
  final String currency;
  final Color accentColor;

  @override
  State<_AmountCalculatorContent> createState() =>
      _AmountCalculatorContentState();
}

class _AmountCalculatorContentState extends State<_AmountCalculatorContent> {
  late String _expression = widget.initialExpression;

  CalculationResult get _preview =>
      AmountCalculator.evaluate(_expression, requirePositiveAmount: true);

  void _append(String token) {
    setState(() {
      if (_isOperator(token)) {
        if (_expression.isEmpty) {
          if (token == '-' || token == '(') {
            _expression += token;
          }
          return;
        }
        final String last = _expression[_expression.length - 1];
        if (_isBinaryOperator(token) && _isBinaryOperator(last)) {
          _expression =
              '${_expression.substring(0, _expression.length - 1)}$token';
          return;
        }
      }
      if (token == '.') {
        final String currentNumber = _trailingNumberSegment(_expression);
        if (currentNumber.contains('.')) return;
        if (currentNumber.isEmpty) {
          _expression += '0.';
          return;
        }
      }
      _expression += token;
    });
  }

  void _appendSmartParenthesis() {
    setState(() {
      final int opens = '('.allMatches(_expression).length;
      final int closes = ')'.allMatches(_expression).length;
      final String? last = _expression.isEmpty
          ? null
          : _expression[_expression.length - 1];
      if (opens > closes &&
          last != null &&
          (RegExp(r'[0-9)]').hasMatch(last))) {
        _expression += ')';
      } else {
        if (last != null && RegExp(r'[0-9)]').hasMatch(last)) {
          _expression += '×(';
        } else {
          _expression += '(';
        }
      }
    });
  }

  void _backspace() {
    if (_expression.isEmpty) return;
    setState(() {
      _expression = _expression.substring(0, _expression.length - 1);
    });
  }

  void _clear() {
    setState(() {
      _expression = '';
    });
  }

  void _evaluateInPlace() {
    final CalculationResult res = _preview;
    if (res.isValid && res.formattedAmount != null) {
      setState(() {
        _expression = res.formattedAmount!;
      });
    }
  }

  void _apply() {
    final CalculationResult res = _preview;
    if (!res.isValid || res.formattedAmount == null) return;
    Navigator.of(context).pop(res.formattedAmount!);
  }

  bool _isOperator(String ch) =>
      _isBinaryOperator(ch) || ch == '(' || ch == ')';

  bool _isBinaryOperator(String ch) =>
      ch == '+' || ch == '-' || ch == '×' || ch == '÷';

  String _trailingNumberSegment(String expr) {
    final RegExpMatch? m = RegExp(r'([0-9.]*)$').firstMatch(expr);
    return m?.group(1) ?? '';
  }

  @override
  Widget build(BuildContext context) {
    final CalculationResult preview = _preview;
    final String symbol = currencySymbol(widget.currency);

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.x4,
          AppSpacing.x3,
          AppSpacing.x4,
          AppSpacing.x4,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(Icons.calculate_outlined, color: widget.accentColor),
                const SizedBox(width: AppSpacing.x2),
                Expanded(
                  child: Text(
                    'Amount calculator',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: context.appColors.textPrimary,
                    ),
                  ),
                ),
                IconButton(
                  key: const Key('calculator-close-btn'),
                  tooltip: 'Close calculator',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.x2),
            Container(
              padding: const EdgeInsets.all(AppSpacing.x3),
              decoration: BoxDecoration(
                color: context.appColors.mutedSurface,
                borderRadius: BorderRadius.circular(AppRadius.tile),
                border: Border.all(color: context.appColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    reverse: true,
                    child: Text(
                      _expression.isEmpty ? '0' : _expression,
                      key: const Key('calculator-expression-text'),
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        color: context.appColors.textPrimary,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    preview.isValid
                        ? '= $symbol${preview.formattedAmount}'
                        : (_expression.isEmpty
                              ? 'Enter numbers or an expression'
                              : preview.errorMessage ?? 'Invalid expression'),
                    key: const Key('calculator-preview-text'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: preview.isValid
                          ? widget.accentColor
                          : (_expression.isEmpty
                                ? context.appColors.textSecondary
                                : context.appColors.error),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.x3),
            _buildKeypadRow(<_CalcKey>[
              _CalcKey(
                label: 'C',
                keyId: 'calc-key-clear',
                tone: _CalcKeyTone.danger,
                onTap: _clear,
              ),
              _CalcKey(
                label: '( )',
                keyId: 'calc-key-parens',
                tone: _CalcKeyTone.operator,
                onTap: _appendSmartParenthesis,
              ),
              _CalcKey(
                label: '⌫',
                keyId: 'calc-key-backspace',
                tone: _CalcKeyTone.operator,
                onTap: _backspace,
              ),
              _CalcKey(
                label: '÷',
                keyId: 'calc-key-div',
                tone: _CalcKeyTone.operator,
                onTap: () => _append('÷'),
              ),
            ]),
            const SizedBox(height: AppSpacing.x2),
            _buildKeypadRow(<_CalcKey>[
              _CalcKey(
                label: '7',
                keyId: 'calc-key-7',
                onTap: () => _append('7'),
              ),
              _CalcKey(
                label: '8',
                keyId: 'calc-key-8',
                onTap: () => _append('8'),
              ),
              _CalcKey(
                label: '9',
                keyId: 'calc-key-9',
                onTap: () => _append('9'),
              ),
              _CalcKey(
                label: '×',
                keyId: 'calc-key-mul',
                tone: _CalcKeyTone.operator,
                onTap: () => _append('×'),
              ),
            ]),
            const SizedBox(height: AppSpacing.x2),
            _buildKeypadRow(<_CalcKey>[
              _CalcKey(
                label: '4',
                keyId: 'calc-key-4',
                onTap: () => _append('4'),
              ),
              _CalcKey(
                label: '5',
                keyId: 'calc-key-5',
                onTap: () => _append('5'),
              ),
              _CalcKey(
                label: '6',
                keyId: 'calc-key-6',
                onTap: () => _append('6'),
              ),
              _CalcKey(
                label: '-',
                keyId: 'calc-key-sub',
                tone: _CalcKeyTone.operator,
                onTap: () => _append('-'),
              ),
            ]),
            const SizedBox(height: AppSpacing.x2),
            _buildKeypadRow(<_CalcKey>[
              _CalcKey(
                label: '1',
                keyId: 'calc-key-1',
                onTap: () => _append('1'),
              ),
              _CalcKey(
                label: '2',
                keyId: 'calc-key-2',
                onTap: () => _append('2'),
              ),
              _CalcKey(
                label: '3',
                keyId: 'calc-key-3',
                onTap: () => _append('3'),
              ),
              _CalcKey(
                label: '+',
                keyId: 'calc-key-add',
                tone: _CalcKeyTone.operator,
                onTap: () => _append('+'),
              ),
            ]),
            const SizedBox(height: AppSpacing.x2),
            _buildKeypadRow(<_CalcKey>[
              _CalcKey(
                label: '00',
                keyId: 'calc-key-00',
                onTap: () => _append('00'),
              ),
              _CalcKey(
                label: '0',
                keyId: 'calc-key-0',
                onTap: () => _append('0'),
              ),
              _CalcKey(
                label: '.',
                keyId: 'calc-key-dot',
                onTap: () => _append('.'),
              ),
              _CalcKey(
                label: '=',
                keyId: 'calc-key-equals',
                tone: _CalcKeyTone.accent,
                accentColor: widget.accentColor,
                onTap: _evaluateInPlace,
              ),
            ]),
            const SizedBox(height: AppSpacing.x3),
            FilledButton.icon(
              key: const Key('calculator-apply-btn'),
              onPressed: preview.isValid ? _apply : null,
              style: FilledButton.styleFrom(
                backgroundColor: widget.accentColor,
                minimumSize: const Size.fromHeight(48),
              ),
              icon: const Icon(Icons.check_rounded),
              label: Text(
                preview.isValid
                    ? 'Use result ($symbol${preview.formattedAmount})'
                    : 'Use result',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildKeypadRow(List<_CalcKey> keys) {
    return Row(
      children: <Widget>[
        for (int i = 0; i < keys.length; i++) ...<Widget>[
          if (i > 0) const SizedBox(width: AppSpacing.x2),
          Expanded(child: keys[i]),
        ],
      ],
    );
  }
}

enum _CalcKeyTone { number, operator, danger, accent }

class _CalcKey extends StatelessWidget {
  const _CalcKey({
    required this.label,
    required this.keyId,
    required this.onTap,
    this.tone = _CalcKeyTone.number,
    this.accentColor = AppColors.brandStart,
  });

  final String label;
  final String keyId;
  final VoidCallback onTap;
  final _CalcKeyTone tone;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    final AppThemeExtension colors = context.appColors;
    final Color bg = switch (tone) {
      _CalcKeyTone.number => colors.pageBackground,
      _CalcKeyTone.operator => colors.orangePillSurface,
      _CalcKeyTone.danger => colors.errorSurface,
      _CalcKeyTone.accent => accentColor,
    };
    final Color fg = switch (tone) {
      _CalcKeyTone.number => colors.textPrimary,
      _CalcKeyTone.operator => colors.brandStart,
      _CalcKeyTone.danger => colors.error,
      _CalcKeyTone.accent => Colors.white,
    };
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(AppRadius.tile),
      child: InkWell(
        key: Key(keyId),
        borderRadius: BorderRadius.circular(AppRadius.tile),
        onTap: onTap,
        child: Container(
          height: 48,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.tile),
            border: tone == _CalcKeyTone.accent
                ? null
                : Border.all(color: colors.border),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
        ),
      ),
    );
  }
}
