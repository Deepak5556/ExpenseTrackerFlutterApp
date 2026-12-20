import 'package:flutter/services.dart';

/// Centralized financial limits and validation rules for the application.
abstract final class FinancialLimits {
  static const int maxTitleLength = 60;
  static const int maxNotesLength = 200;
  static const int maxDecimalPlaces = 2;
  static const int minAmountMinor = 1; // ₹0.01
  static const int maxAmountMinor = 10000000000; // ₹10,00,00,000.00
  static const int maxSalaryMinor = 10000000000; // ₹10,00,00,000.00
}

/// Prevents multiple decimal separators, negative signs, alphabetic input,
/// and enforces [maxDecimalPlaces] decimal precision while typing.
class DecimalAmountInputFormatter extends TextInputFormatter {
  DecimalAmountInputFormatter({
    this.maxDecimalPlaces = FinancialLimits.maxDecimalPlaces,
  });

  final int maxDecimalPlaces;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final String text = newValue.text;
    if (text.isEmpty) {
      return newValue;
    }
    // Reject any disallowed characters (only digits, commas, single dot).
    if (!RegExp(r'^[0-9,.]*$').hasMatch(text)) {
      return oldValue;
    }
    // Reject multiple decimal points.
    final int firstDot = text.indexOf('.');
    if (firstDot != -1 && text.indexOf('.', firstDot + 1) != -1) {
      return oldValue;
    }
    // Enforce decimal digit count.
    if (firstDot != -1) {
      final String decimals = text.substring(firstDot + 1).replaceAll(',', '');
      if (decimals.length > maxDecimalPlaces) {
        return oldValue;
      }
      if (text.substring(firstDot + 1).contains(',')) {
        return oldValue;
      }
    }
    return newValue;
  }
}

abstract final class FormValidators {
  static const int maxTitleLength = FinancialLimits.maxTitleLength;
  static const int maxNotesLength = FinancialLimits.maxNotesLength;
  static const int minAmountMinor = FinancialLimits.minAmountMinor;
  static const int maxAmountMinor = FinancialLimits.maxAmountMinor;
  static const int maxSalaryMinor = FinancialLimits.maxSalaryMinor;

  /// Reusable decimal input formatter for all monetary fields.
  static List<TextInputFormatter> amountInputFormatters() =>
      <TextInputFormatter>[
        DecimalAmountInputFormatter(
          maxDecimalPlaces: FinancialLimits.maxDecimalPlaces,
        ),
      ];

  /// Title is required and must not exceed [maxTitleLength] characters.
  static String? validateTitle(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Title is required';
    }
    if (value.trim().length > maxTitleLength) {
      return 'Title must be $maxTitleLength characters or less';
    }
    return null;
  }

  /// Notes are optional, but must not exceed [maxNotesLength] characters.
  static String? validateNotes(String? value) {
    if (value == null || value.isEmpty) return null;
    if (value.trim().length > maxNotesLength) {
      return 'Notes must be $maxNotesLength characters or less';
    }
    return null;
  }

  /// Amount must be greater than 0, with at most 2 decimal places and below [maxAmountMinor].
  static String? validateAmount(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Amount is required';
    }
    final String normalized = value.replaceAll(',', '').trim();
    final RegExp regex = RegExp(r'^\d+(\.\d{1,2})?$');
    if (!regex.hasMatch(normalized)) {
      return 'Enter a valid amount with up to 2 decimal places';
    }
    final double? parsed = double.tryParse(normalized);
    if (parsed == null || parsed <= 0) {
      return 'Amount must be greater than 0';
    }
    final int? minor = parseAmountMinor(value);
    if (minor == null || minor < minAmountMinor) {
      return 'Amount must be greater than 0';
    }
    if (minor > maxAmountMinor) {
      return 'Amount exceeds maximum limit of ₹10,00,00,000';
    }
    return null;
  }

  /// Salary may be 0 or greater, up to 2 decimal places and below [maxSalaryMinor].
  static String? validateSalary(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Monthly salary is required';
    }
    final String normalized = value.replaceAll(',', '').trim();
    if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(normalized)) {
      return 'Enter a valid salary with up to 2 decimal places';
    }
    final int? minor = parseAmountMinor(value);
    if (minor == null || minor < 0) {
      return 'Enter a valid salary amount';
    }
    if (minor > maxSalaryMinor) {
      return 'Salary exceeds maximum limit of ₹10,00,00,000';
    }
    return null;
  }

  /// Parses monetary input into integer minor units (paise), guarded against overflow.
  static int? parseAmountMinor(String? value) {
    if (value == null) return null;
    final String normalized = value.replaceAll(',', '').trim();
    if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(normalized)) return null;
    final List<String> parts = normalized.split('.');
    // Guard against integer overflow on absurdly long digit strings.
    if (parts[0].length > 12) return null;
    final int? rupees = int.tryParse(parts[0]);
    if (rupees == null) return null;
    final int paise = parts.length > 1
        ? int.parse(parts[1].padRight(2, '0'))
        : 0;
    return rupees * 100 + paise;
  }

  /// Category selection is mandatory.
  static String? validateCategory(String? categoryId) {
    if (categoryId == null || categoryId.trim().isEmpty) {
      return 'Please choose a category';
    }
    return null;
  }

  /// Date must be within a realistic timeframe.
  static String? validateDate(DateTime? date) {
    if (date == null) {
      return 'Date is required';
    }
    final DateTime minDate = DateTime(2000, 1, 1);
    final DateTime maxDate = DateTime.now().add(const Duration(days: 365 * 5));
    if (date.isBefore(minDate)) {
      return 'Date is too far in the past';
    }
    if (date.isAfter(maxDate)) {
      return 'Date is too far in the future';
    }
    return null;
  }
}
