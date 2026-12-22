import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../core/utils/monthly_report_builder.dart';

enum DuplicatePdfAction { rename, replace }

class SavedPdfReport {
  const SavedPdfReport({
    required this.file,
    required this.fileName,
    required this.year,
    required this.month,
    required this.sizeBytes,
    required this.createdAt,
  });

  final File file;
  final String fileName;
  final int year;
  final int? month;
  final int sizeBytes;
  final DateTime createdAt;

  String get formattedSize {
    if (sizeBytes < 1024) return '$sizeBytes B';
    if (sizeBytes < 1024 * 1024) {
      return '${(sizeBytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(sizeBytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }
}

/// Manages persistent local Kanakupillai PDF report folders (`Kanakupillai/PDF Reports/<Year>/`),
/// duplicate-safe naming, listing, deletion, and MediaStore Downloads export.
class PdfStorageService {
  PdfStorageService({
    this.documentsDirectoryProvider,
    this.exportToDownloadsHandler,
  });

  static const MethodChannel _storageChannel = MethodChannel(
    'com.app.tracker.expense_journal_budget/storage',
  );

  static const List<String> _monthNames = <String>[
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  final Future<Directory> Function()? documentsDirectoryProvider;
  final Future<String> Function(Uint8List bytes, String fileName)?
  exportToDownloadsHandler;

  Future<Directory> getReportsRootDirectory() async {
    final Directory base = documentsDirectoryProvider != null
        ? await documentsDirectoryProvider!()
        : await getApplicationDocumentsDirectory();
    final Directory root = Directory(
      '${base.path}${Platform.pathSeparator}Kanakupillai${Platform.pathSeparator}PDF Reports',
    );
    if (!await root.exists()) {
      await root.create(recursive: true);
    }
    return root;
  }

  Future<Directory> getYearDirectory(int year) async {
    final Directory root = await getReportsRootDirectory();
    final Directory yearDir = Directory(
      '${root.path}${Platform.pathSeparator}$year',
    );
    if (!await yearDir.exists()) {
      await yearDir.create(recursive: true);
    }
    return yearDir;
  }

  static String canonicalFileName({
    required int year,
    required int month,
    MonthlyReportType reportType = MonthlyReportType.complete,
  }) {
    final String monthName = (month >= 1 && month <= 12)
        ? _monthNames[month - 1]
        : 'Month_$month';
    if (reportType == MonthlyReportType.complete) {
      return 'Expense_Report_${year}_$monthName.pdf';
    }
    final String suffix = switch (reportType) {
      MonthlyReportType.complete => 'Report',
      MonthlyReportType.expenseSummary => 'Expense_Summary',
      MonthlyReportType.incomeSummary => 'Income_Summary',
      MonthlyReportType.categoryWiseExpense => 'Category_Expense_Report',
    };
    return 'Expense_Report_${year}_${monthName}_$suffix.pdf';
  }

  Future<bool> reportExists({
    required int year,
    required int month,
    MonthlyReportType reportType = MonthlyReportType.complete,
  }) async {
    final Directory yearDir = await getYearDirectory(year);
    final String name = canonicalFileName(
      year: year,
      month: month,
      reportType: reportType,
    );
    return File('${yearDir.path}${Platform.pathSeparator}$name').exists();
  }

  Future<File> _resolveDuplicateSafeFile(
    Directory yearDir,
    String canonicalName,
  ) async {
    File candidate = File(
      '${yearDir.path}${Platform.pathSeparator}$canonicalName',
    );
    if (!await candidate.exists()) {
      return candidate;
    }
    final String stem = canonicalName.endsWith('.pdf')
        ? canonicalName.substring(0, canonicalName.length - 4)
        : canonicalName;
    int counter = 2;
    while (true) {
      candidate = File(
        '${yearDir.path}${Platform.pathSeparator}$stem ($counter).pdf',
      );
      if (!await candidate.exists()) {
        return candidate;
      }
      counter++;
    }
  }

  /// Persists generated PDF bytes inside `Kanakupillai/PDF Reports/<Year>/` and verifies
  /// non-empty write integrity before returning.
  Future<SavedPdfReport> saveReportPdf({
    required Uint8List bytes,
    required int year,
    required int month,
    MonthlyReportType reportType = MonthlyReportType.complete,
    DuplicatePdfAction onDuplicate = DuplicatePdfAction.rename,
  }) async {
    if (bytes.isEmpty) {
      throw const FileSystemException('Cannot save an empty PDF report.');
    }
    final Directory yearDir = await getYearDirectory(year);
    final String baseName = canonicalFileName(
      year: year,
      month: month,
      reportType: reportType,
    );
    final File targetFile = onDuplicate == DuplicatePdfAction.replace
        ? File('${yearDir.path}${Platform.pathSeparator}$baseName')
        : await _resolveDuplicateSafeFile(yearDir, baseName);

    await targetFile.writeAsBytes(bytes, flush: true);
    if (!await targetFile.exists()) {
      throw const FileSystemException(
        'PDF file verification failed after save.',
      );
    }
    final int size = await targetFile.length();
    if (size <= 0) {
      throw const FileSystemException('Saved PDF file is empty.');
    }
    final DateTime statTime = await targetFile.lastModified();
    final String actualName = targetFile.path
        .split(Platform.pathSeparator)
        .last;

    return SavedPdfReport(
      file: targetFile,
      fileName: actualName,
      year: year,
      month: month,
      sizeBytes: size,
      createdAt: statTime,
    );
  }

  Future<List<SavedPdfReport>> listSavedReports() async {
    final Directory root = await getReportsRootDirectory();
    if (!await root.exists()) return const <SavedPdfReport>[];

    final List<SavedPdfReport> results = <SavedPdfReport>[];
    await for (final FileSystemEntity entity in root.list(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is! File) continue;
      final String name = entity.path.split(Platform.pathSeparator).last;
      if (!name.toLowerCase().endsWith('.pdf')) continue;

      final FileStat stat = await entity.stat();
      final (int parsedYear, int? parsedMonth) = _extractYearAndMonth(
        entity.path,
        name,
        stat.modified,
      );
      results.add(
        SavedPdfReport(
          file: entity,
          fileName: name,
          year: parsedYear,
          month: parsedMonth,
          sizeBytes: stat.size,
          createdAt: stat.modified,
        ),
      );
    }

    results.sort(
      (SavedPdfReport a, SavedPdfReport b) =>
          b.createdAt.compareTo(a.createdAt),
    );
    return results;
  }

  static (int, int?) _extractYearAndMonth(
    String fullPath,
    String fileName,
    DateTime fallbackDate,
  ) {
    int year = fallbackDate.year;
    final List<String> segments = fullPath.split(Platform.pathSeparator);
    for (int i = segments.length - 2; i >= 0; i--) {
      final int? y = int.tryParse(segments[i]);
      if (y != null && y >= 2000 && y <= 2100) {
        year = y;
        break;
      }
    }
    int? month;
    final String lower = fileName.toLowerCase();
    for (int i = 0; i < _monthNames.length; i++) {
      final String mLower = _monthNames[i].toLowerCase();
      if (lower.startsWith(mLower) ||
          lower.contains('_$mLower.') ||
          lower.contains('_${mLower}_')) {
        month = i + 1;
        break;
      }
    }
    return (year, month);
  }

  Future<void> deleteReport(SavedPdfReport report) async {
    final Directory root = await getReportsRootDirectory();
    final String normalizedRoot = root.absolute.path;
    final String normalizedTarget = report.file.absolute.path;
    if (!normalizedTarget.startsWith(normalizedRoot)) {
      throw const FileSystemException(
        'Refusing to delete a file outside the Kanakupillai PDF Reports folder.',
      );
    }
    if (await report.file.exists()) {
      await report.file.delete();
    }
  }

  /// Exports a saved report to Android's Downloads/Kanakupillai directory using MediaStore.
  Future<String> exportToDownloads(SavedPdfReport report) async {
    if (!await report.file.exists()) {
      throw const FileSystemException(
        'Saved PDF report file no longer exists.',
      );
    }
    final Uint8List bytes = await report.file.readAsBytes();
    if (exportToDownloadsHandler != null) {
      return exportToDownloadsHandler!(bytes, report.fileName);
    }
    try {
      final String? exportedPath = await _storageChannel.invokeMethod<String>(
        'exportToDownloads',
        <String, Object?>{
          'bytes': bytes,
          'fileName': report.fileName,
          'mimeType': 'application/pdf',
        },
      );
      if (exportedPath == null || exportedPath.trim().isEmpty) {
        throw const FileSystemException('Downloads export returned no path.');
      }
      return exportedPath;
    } on MissingPluginException {
      // Fallback on desktop/unsupported platforms: copy alongside temp Downloads.
      final Directory tempFallback = await getReportsRootDirectory();
      final File copy = File(
        '${tempFallback.path}${Platform.pathSeparator}${report.fileName}',
      );
      if (copy.absolute.path != report.file.absolute.path) {
        await copy.writeAsBytes(bytes, flush: true);
      }
      return copy.path;
    }
  }
}
