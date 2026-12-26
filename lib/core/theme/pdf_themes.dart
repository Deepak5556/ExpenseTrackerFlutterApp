import 'package:material_ui/material_ui.dart' show Color, Colors;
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
      description: 'Pure white statement with navy and teal financial accents',
      primary: PdfColor.fromInt(0xFF1E3A8A),
      secondary: PdfColor.fromInt(0xFF0F766E),
      accent: PdfColor.fromInt(0xFF0284C7),
      headerBg: PdfColors.white,
      headerBorder: PdfColor.fromInt(0xFF1E3A8A),
      headerTitleColor: PdfColor.fromInt(0xFF0F172A),
      headerSubtitleColor: PdfColor.fromInt(0xFF475569),
      pageBg: PdfColors.white,
      cardBg: PdfColors.white,
      surfaceTint: PdfColor.fromInt(0xFFF8FAFC),
      oddRowBg: PdfColor.fromInt(0xFFF8FAFC),
      tableHeaderBg: PdfColor.fromInt(0xFF1E3A8A),
      tableHeaderText: PdfColors.white,
      sectionTitleColor: PdfColor.fromInt(0xFF0F172A),
      dividerColor: PdfColor.fromInt(0xFFE2E8F0),
      footerBg: PdfColors.white,
      footerText: PdfColor.fromInt(0xFF64748B),
      textPrimary: PdfColor.fromInt(0xFF0F172A),
      textSecondary: PdfColor.fromInt(0xFF475569),
      incomeColor: PdfColor.fromInt(0xFF15803D),
      expenseColor: PdfColor.fromInt(0xFFB91C1C),
      uiPrimary: Color(0xFF1E3A8A),
      uiSecondary: Color(0xFF0F766E),
      uiSurface: Colors.white,
    ),
    PdfThemeSpec(
      id: 'professional_blue',
      name: 'Professional Blue',
      description: 'Clean white pages with crisp cobalt executive accents',
      primary: PdfColor.fromInt(0xFF1D4ED8),
      secondary: PdfColor.fromInt(0xFF1E3A8A),
      accent: PdfColor.fromInt(0xFF0284C7),
      headerBg: PdfColors.white,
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
      footerBg: PdfColors.white,
      footerText: PdfColor.fromInt(0xFF475569),
      textPrimary: PdfColor.fromInt(0xFF0F172A),
      textSecondary: PdfColor.fromInt(0xFF475569),
      incomeColor: PdfColor.fromInt(0xFF15803D),
      expenseColor: PdfColor.fromInt(0xFFB91C1C),
      uiPrimary: Color(0xFF1D4ED8),
      uiSecondary: Color(0xFF1E3A8A),
      uiSurface: Colors.white,
    ),
    PdfThemeSpec(
      id: 'minimal_white',
      name: 'Minimal White',
      description: 'Pure white monochrome layout with crisp neutral hairlines',
      primary: PdfColor.fromInt(0xFF18181B),
      secondary: PdfColor.fromInt(0xFF3F3F46),
      accent: PdfColor.fromInt(0xFF52525B),
      headerBg: PdfColors.white,
      headerBorder: PdfColor.fromInt(0xFF27272A),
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
      uiSurface: Colors.white,
    ),
    PdfThemeSpec(
      id: 'executive_teal',
      name: 'Executive Teal',
      description: 'White financial statement with refined deep teal borders',
      primary: PdfColor.fromInt(0xFF0F766E),
      secondary: PdfColor.fromInt(0xFF115E59),
      accent: PdfColor.fromInt(0xFF0D9488),
      headerBg: PdfColors.white,
      headerBorder: PdfColor.fromInt(0xFF0F766E),
      headerTitleColor: PdfColor.fromInt(0xFF134E4A),
      headerSubtitleColor: PdfColor.fromInt(0xFF475569),
      pageBg: PdfColors.white,
      cardBg: PdfColors.white,
      surfaceTint: PdfColor.fromInt(0xFFF8FAFC),
      oddRowBg: PdfColor.fromInt(0xFFF0FDFA),
      tableHeaderBg: PdfColor.fromInt(0xFF0F766E),
      tableHeaderText: PdfColors.white,
      sectionTitleColor: PdfColor.fromInt(0xFF0F172A),
      dividerColor: PdfColor.fromInt(0xFFCBD5E1),
      footerBg: PdfColors.white,
      footerText: PdfColor.fromInt(0xFF475569),
      textPrimary: PdfColor.fromInt(0xFF0F172A),
      textSecondary: PdfColor.fromInt(0xFF475569),
      incomeColor: PdfColor.fromInt(0xFF15803D),
      expenseColor: PdfColor.fromInt(0xFFB91C1C),
      uiPrimary: Color(0xFF0F766E),
      uiSecondary: Color(0xFF0D9488),
      uiSurface: Colors.white,
    ),
    PdfThemeSpec(
      id: 'modern_green',
      name: 'Modern Green',
      description: 'Pure white statement with subtle emerald finance accents',
      primary: PdfColor.fromInt(0xFF15803D),
      secondary: PdfColor.fromInt(0xFF166534),
      accent: PdfColor.fromInt(0xFF0D9488),
      headerBg: PdfColors.white,
      headerBorder: PdfColor.fromInt(0xFF15803D),
      headerTitleColor: PdfColor.fromInt(0xFF166534),
      headerSubtitleColor: PdfColor.fromInt(0xFF475569),
      pageBg: PdfColors.white,
      cardBg: PdfColors.white,
      surfaceTint: PdfColor.fromInt(0xFFF8FAFC),
      oddRowBg: PdfColor.fromInt(0xFFF0FDF4),
      tableHeaderBg: PdfColor.fromInt(0xFF15803D),
      tableHeaderText: PdfColors.white,
      sectionTitleColor: PdfColor.fromInt(0xFF14532D),
      dividerColor: PdfColor.fromInt(0xFFD1FAE5),
      footerBg: PdfColors.white,
      footerText: PdfColor.fromInt(0xFF475569),
      textPrimary: PdfColor.fromInt(0xFF0F172A),
      textSecondary: PdfColor.fromInt(0xFF475569),
      incomeColor: PdfColor.fromInt(0xFF15803D),
      expenseColor: PdfColor.fromInt(0xFFB91C1C),
      uiPrimary: Color(0xFF15803D),
      uiSecondary: Color(0xFF0D9488),
      uiSurface: Colors.white,
    ),
    PdfThemeSpec(
      id: 'elegant_purple',
      name: 'Elegant Purple',
      description: 'Clean white pages with understated royal indigo accents',
      primary: PdfColor.fromInt(0xFF4338CA),
      secondary: PdfColor.fromInt(0xFF3730A3),
      accent: PdfColor.fromInt(0xFF6366F1),
      headerBg: PdfColors.white,
      headerBorder: PdfColor.fromInt(0xFF4338CA),
      headerTitleColor: PdfColor.fromInt(0xFF312E81),
      headerSubtitleColor: PdfColor.fromInt(0xFF475569),
      pageBg: PdfColors.white,
      cardBg: PdfColors.white,
      surfaceTint: PdfColor.fromInt(0xFFF8FAFC),
      oddRowBg: PdfColor.fromInt(0xFFEEF2FF),
      tableHeaderBg: PdfColor.fromInt(0xFF3730A3),
      tableHeaderText: PdfColors.white,
      sectionTitleColor: PdfColor.fromInt(0xFF1E1B4B),
      dividerColor: PdfColor.fromInt(0xFFE0E7FF),
      footerBg: PdfColors.white,
      footerText: PdfColor.fromInt(0xFF475569),
      textPrimary: PdfColor.fromInt(0xFF0F172A),
      textSecondary: PdfColor.fromInt(0xFF475569),
      incomeColor: PdfColor.fromInt(0xFF15803D),
      expenseColor: PdfColor.fromInt(0xFFB91C1C),
      uiPrimary: Color(0xFF4338CA),
      uiSecondary: Color(0xFF6366F1),
      uiSurface: Colors.white,
    ),
  ];

  static PdfThemeSpec byId(String id) {
    return all.where((PdfThemeSpec t) => t.id == id).firstOrNull ?? all.first;
  }
}
