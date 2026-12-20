import 'package:intl/intl.dart';

const Map<String, String> supportedCurrencies = <String, String>{
  'INR': 'Indian Rupee (₹)',
  'USD': 'US Dollar (\$)',
  'EUR': 'Euro (€)',
  'GBP': 'British Pound (£)',
  'AED': 'UAE Dirham (AED)',
  'SGD': 'Singapore Dollar (S\$)',
  'AUD': 'Australian Dollar (A\$)',
  'CAD': 'Canadian Dollar (C\$)',
  'JPY': 'Japanese Yen (¥)',
};

String currencySymbol(String currencyCode) {
  final String code = currencyCode.trim().toUpperCase();
  return switch (code) {
    '' || 'INR' => '₹',
    'USD' => '\$',
    'EUR' => '€',
    'GBP' => '£',
    'JPY' => '¥',
    _ => NumberFormat.simpleCurrency(name: code).currencySymbol,
  };
}

String _localeForCurrency(String currencyCode, String defaultLocale) {
  final String code = currencyCode.trim().toUpperCase();
  if (code.isEmpty || code == 'INR') return defaultLocale;
  return 'en_US';
}

/// Formats integer minor units (e.g., paise / cents) for display without doing
/// money math with doubles. Existing recorded amounts are formatted directly in
/// the selected display currency without currency conversion.
String formatMoney(
  int minorUnits, {
  bool compact = false,
  String locale = 'en_IN',
  String currency = 'INR',
}) {
  final String code = currency.trim().isEmpty
      ? 'INR'
      : currency.trim().toUpperCase();
  final String symbol = currencySymbol(code);
  final String resolvedLocale = _localeForCurrency(code, locale);
  final bool isNegative = minorUnits < 0;
  final int absoluteMinorUnits = minorUnits.abs();

  if (compact) {
    final String compactValue = NumberFormat.compactCurrency(
      locale: resolvedLocale,
      name: code,
      symbol: symbol,
      decimalDigits: 1,
    ).format(absoluteMinorUnits / 100);
    return '${isNegative ? '−' : ''}$compactValue';
  }

  final int wholeUnits = absoluteMinorUnits ~/ 100;
  final int remainderMinor = absoluteMinorUnits % 100;
  final String formattedWhole = NumberFormat.currency(
    locale: resolvedLocale,
    name: code,
    symbol: symbol,
    decimalDigits: 0,
  ).format(wholeUnits);
  final String fraction = remainderMinor == 0
      ? ''
      : '.${remainderMinor.toString().padLeft(2, '0')}';

  return '${isNegative ? '−' : ''}$formattedWhole$fraction';
}
