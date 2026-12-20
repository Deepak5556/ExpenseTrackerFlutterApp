import 'package:material_ui/material_ui.dart' show Color;
import 'package:pdf/pdf.dart';

/// Visually distinct, print-ready A4 PDF themes for Kanakupillai reports.
class PdfThemeSpec {
  const PdfThemeSpec({
    required this.id,
    required this.name,
    required this.description,
    required this.primary,
    required this.secondary,
    required this.accent,
    required this.headerBg,
    required this.headerBorder,
    required this.headerTitleColor,
    required this.headerSubtitleColor,
    required this.pageBg,
    required this.cardBg,
    required this.surfaceTint,
    required this.oddRowBg,
    required this.tableHeaderBg,
    required this.tableHeaderText,
    required this.sectionTitleColor,
    required this.dividerColor,
    required this.footerBg,
    required this.footerText,
    required this.textPrimary,
    required this.textSecondary,
    required this.incomeColor,
    required this.expenseColor,
    required this.uiPrimary,
    required this.uiSecondary,
    required this.uiSurface,
  });

  final String id;
  final String name;
  final String description;
  final PdfColor primary;
  final PdfColor secondary;
  final PdfColor accent;
  final PdfColor headerBg;
  final PdfColor headerBorder;
  final PdfColor headerTitleColor;
  final PdfColor headerSubtitleColor;
  final PdfColor pageBg;
  final PdfColor cardBg;
  final PdfColor surfaceTint;
  final PdfColor oddRowBg;
  final PdfColor tableHeaderBg;
  final PdfColor tableHeaderText;
  final PdfColor sectionTitleColor;
  final PdfColor dividerColor;
  final PdfColor footerBg;
  final PdfColor footerText;
  final PdfColor textPrimary;
  final PdfColor textSecondary;
  final PdfColor incomeColor;
  final PdfColor expenseColor;
  final Color uiPrimary;
  final Color uiSecondary;
  final Color uiSurface;
}

abstract final class PdfThemes {
  static const String defaultId = 'kanakupillai_classic';

  static const List<PdfThemeSpec> all = <PdfThemeSpec>[
    PdfThemeSpec(
      id: 'kanakupillai_classic',
      name: 'Kanakupillai Classic',
      description: 'Warm Ember orange header with clean neutral cards',
      primary: PdfColor.fromInt(0xFFEA580C),
      secondary: PdfColor.fromInt(0xFFB3260F),
      accent: PdfColor.fromInt(0xFFF97316),
      headerBg: PdfColor.fromInt(0xFFFFF7ED),
      headerBorder: PdfColor.fromInt(0xFFEA580C),
      headerTitleColor: PdfColor.fromInt(0xFFEA580C),
      headerSubtitleColor: PdfColor.fromInt(0xFF57534E),
      pageBg: PdfColors.white,
      cardBg: PdfColors.white,
      surfaceTint: PdfColor.fromInt(0xFFFAF9F7),
      oddRowBg: PdfColor.fromInt(0xFFFAF7F4),
      tableHeaderBg: PdfColor.fromInt(0xFFEA580C),
      tableHeaderText: PdfColors.white,
      sectionTitleColor: PdfColor.fromInt(0xFF1C1917),
      dividerColor: PdfColor.fromInt(0xFFE7E5E4),
      footerBg: PdfColor.fromInt(0xFFFAF9F7),
      footerText: PdfColor.fromInt(0xFF57534E),
      textPrimary: PdfColor.fromInt(0xFF1C1917),
      textSecondary: PdfColor.fromInt(0xFF57534E),
      incomeColor: PdfColor.fromInt(0xFF15803D),
      expenseColor: PdfColor.fromInt(0xFFB91C1C),
      uiPrimary: Color(0xFFEA580C),
      uiSecondary: Color(0xFFB3260F),
      uiSurface: Color(0xFFFFF7ED),
    ),
    PdfThemeSpec(
      id: 'professional_blue',
      name: 'Professional Blue',
      description: 'Executive cobalt header & crisp corporate tables',
      primary: PdfColor.fromInt(0xFF1D4ED8),
      secondary: PdfColor.fromInt(0xFF1E3A8A),
      accent: PdfColor.fromInt(0xFF0284C7),
      headerBg: PdfColor.fromInt(0xFFEFF6FF),
      headerBorder: PdfColor.fromInt(0xFF1D4ED8),
      headerTitleColor: PdfColor.fromInt(0xFF1E3A8A),
      headerSubtitleColor: PdfColor.fromInt(0xFF475569),
      pageBg: PdfColors.white,
      cardBg: PdfColors.white,
      surfaceTint: PdfColor.fromInt(0xFFF8FAFC),
      oddRowBg: PdfColor.fromInt(0xFFF1F5F9),
      tableHeaderBg: PdfColor.fromInt(0xFF1E3A8A),
      tableHeaderText: PdfColors.white,
      sectionTitleColor: PdfColor.fromInt(0xFF0F172A),
      dividerColor: PdfColor.fromInt(0xFFCBD5E1),
      footerBg: PdfColor.fromInt(0xFFF8FAFC),
      footerText: PdfColor.fromInt(0xFF475569),
      textPrimary: PdfColor.fromInt(0xFF0F172A),
      textSecondary: PdfColor.fromInt(0xFF475569),
      incomeColor: PdfColor.fromInt(0xFF15803D),
      expenseColor: PdfColor.fromInt(0xFFB91C1C),
      uiPrimary: Color(0xFF1D4ED8),
      uiSecondary: Color(0xFF1E3A8A),
      uiSurface: Color(0xFFEFF6FF),
    ),
    PdfThemeSpec(
      id: 'minimal_white',
      name: 'Minimal White',
      description: 'Ink-saving monochrome layout with crisp hairlines',
      primary: PdfColor.fromInt(0xFF18181B),
      secondary: PdfColor.fromInt(0xFF3F3F46),
      accent: PdfColor.fromInt(0xFF52525B),
      headerBg: PdfColors.white,
      headerBorder: PdfColor.fromInt(0xFF18181B),
      headerTitleColor: PdfColor.fromInt(0xFF18181B),
      headerSubtitleColor: PdfColor.fromInt(0xFF52525B),
      pageBg: PdfColors.white,
      cardBg: PdfColors.white,
      surfaceTint: PdfColor.fromInt(0xFFFAFAFA),
      oddRowBg: PdfColor.fromInt(0xFFF4F4F5),
      tableHeaderBg: PdfColor.fromInt(0xFF27272A),
      tableHeaderText: PdfColors.white,
      sectionTitleColor: PdfColor.fromInt(0xFF18181B),
      dividerColor: PdfColor.fromInt(0xFFD4D4D8),
      footerBg: PdfColors.white,
      footerText: PdfColor.fromInt(0xFF52525B),
      textPrimary: PdfColor.fromInt(0xFF18181B),
      textSecondary: PdfColor.fromInt(0xFF52525B),
      incomeColor: PdfColor.fromInt(0xFF15803D),
      expenseColor: PdfColor.fromInt(0xFF991B1B),
      uiPrimary: Color(0xFF18181B),
      uiSecondary: Color(0xFF52525B),
      uiSurface: Color(0xFFFAFAFA),
    ),
    PdfThemeSpec(
      id: 'dark_premium',
      name: 'Dark Premium',
      description: 'Obsidian midnight canvas with amber gold accents',
      primary: PdfColor.fromInt(0xFFF59E0B),
      secondary: PdfColor.fromInt(0xFF1E293B),
      accent: PdfColor.fromInt(0xFF38BDF8),
      headerBg: PdfColor.fromInt(0xFF1E293B),
      headerBorder: PdfColor.fromInt(0xFFF59E0B),
      headerTitleColor: PdfColor.fromInt(0xFFFBBF24),
      headerSubtitleColor: PdfColor.fromInt(0xFFCBD5E1),
      pageBg: PdfColor.fromInt(0xFF0F172A),
      cardBg: PdfColor.fromInt(0xFF1E293B),
      surfaceTint: PdfColor.fromInt(0xFF1E293B),
      oddRowBg: PdfColor.fromInt(0xFF162033),
      tableHeaderBg: PdfColor.fromInt(0xFF334155),
      tableHeaderText: PdfColor.fromInt(0xFFF8FAFC),
      sectionTitleColor: PdfColor.fromInt(0xFFF8FAFC),
      dividerColor: PdfColor.fromInt(0xFF334155),
      footerBg: PdfColor.fromInt(0xFF0F172A),
      footerText: PdfColor.fromInt(0xFF94A3B8),
      textPrimary: PdfColor.fromInt(0xFFF8FAFC),
      textSecondary: PdfColor.fromInt(0xFFCBD5E1),
      incomeColor: PdfColor.fromInt(0xFF4ADE80),
      expenseColor: PdfColor.fromInt(0xFFFCA5A5),
      uiPrimary: Color(0xFF0F172A),
      uiSecondary: Color(0xFFF59E0B),
      uiSurface: Color(0xFF1E293B),
    ),
    PdfThemeSpec(
      id: 'modern_green',
      name: 'Modern Green',
      description: 'Fresh emerald finance palette with sage tables',
      primary: PdfColor.fromInt(0xFF15803D),
      secondary: PdfColor.fromInt(0xFF166534),
      accent: PdfColor.fromInt(0xFF0D9488),
      headerBg: PdfColor.fromInt(0xFFF0FDF4),
      headerBorder: PdfColor.fromInt(0xFF15803D),
      headerTitleColor: PdfColor.fromInt(0xFF166534),
      headerSubtitleColor: PdfColor.fromInt(0xFF475569),
      pageBg: PdfColors.white,
      cardBg: PdfColors.white,
      surfaceTint: PdfColor.fromInt(0xFFF7FEE7),
      oddRowBg: PdfColor.fromInt(0xFFF0FDF4),
      tableHeaderBg: PdfColor.fromInt(0xFF15803D),
      tableHeaderText: PdfColors.white,
      sectionTitleColor: PdfColor.fromInt(0xFF14532D),
      dividerColor: PdfColor.fromInt(0xFFBBF7D0),
      footerBg: PdfColor.fromInt(0xFFF0FDF4),
      footerText: PdfColor.fromInt(0xFF166534),
      textPrimary: PdfColor.fromInt(0xFF1C1917),
      textSecondary: PdfColor.fromInt(0xFF4B5563),
      incomeColor: PdfColor.fromInt(0xFF15803D),
      expenseColor: PdfColor.fromInt(0xFFB91C1C),
      uiPrimary: Color(0xFF15803D),
      uiSecondary: Color(0xFF0D9488),
      uiSurface: Color(0xFFF0FDF4),
    ),
    PdfThemeSpec(
      id: 'elegant_purple',
      name: 'Elegant Purple',
      description: 'Refined violet header & soft lavender accents',
      primary: PdfColor.fromInt(0xFF6D28D9),
      secondary: PdfColor.fromInt(0xFF5B21B6),
      accent: PdfColor.fromInt(0xFF9333EA),
      headerBg: PdfColor.fromInt(0xFFF5F3FF),
      headerBorder: PdfColor.fromInt(0xFF6D28D9),
      headerTitleColor: PdfColor.fromInt(0xFF5B21B6),
      headerSubtitleColor: PdfColor.fromInt(0xFF4B5563),
      pageBg: PdfColors.white,
      cardBg: PdfColors.white,
      surfaceTint: PdfColor.fromInt(0xFFFAF5FF),
      oddRowBg: PdfColor.fromInt(0xFFF3E8FF),
      tableHeaderBg: PdfColor.fromInt(0xFF6D28D9),
      tableHeaderText: PdfColors.white,
      sectionTitleColor: PdfColor.fromInt(0xFF3B0764),
      dividerColor: PdfColor.fromInt(0xFFDDD6FE),
      footerBg: PdfColor.fromInt(0xFFF5F3FF),
      footerText: PdfColor.fromInt(0xFF5B21B6),
      textPrimary: PdfColor.fromInt(0xFF1C1917),
      textSecondary: PdfColor.fromInt(0xFF4B5563),
      incomeColor: PdfColor.fromInt(0xFF15803D),
      expenseColor: PdfColor.fromInt(0xFFB91C1C),
      uiPrimary: Color(0xFF6D28D9),
      uiSecondary: Color(0xFF9333EA),
      uiSurface: Color(0xFFF5F3FF),
    ),
  ];

  static PdfThemeSpec byId(String id) {
    return all.where((PdfThemeSpec t) => t.id == id).firstOrNull ?? all.first;
  }
}
