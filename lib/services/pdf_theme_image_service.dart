import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

class PdfImageValidationException implements Exception {
  const PdfImageValidationException(this.message);
  final String message;

  @override
  String toString() => message;
}

class PdfFetchedImageResponse {
  const PdfFetchedImageResponse({
    required this.statusCode,
    required this.bodyBytes,
    this.contentType,
  });

  final int statusCode;
  final Uint8List bodyBytes;
  final String? contentType;
}

/// Validates, fetches, and caches optional custom PDF header images (from HTTP(S) URLs
/// or local files) while enforcing safety, format, and size limits.
class PdfThemeImageService {
  PdfThemeImageService({
    this.imageFetcher,
    this.cacheDirectoryProvider,
    this.nativePickImage,
  });

  static const int maxImageBytes = 5 * 1024 * 1024; // 5 MB
  static const Duration fetchTimeout = Duration(seconds: 12);
  static const MethodChannel _storageChannel = MethodChannel(
    'com.app.tracker.expense_journal_budget/storage',
  );

  final Future<PdfFetchedImageResponse> Function(Uri uri)? imageFetcher;
  final Future<Directory> Function()? cacheDirectoryProvider;
  final Future<String?> Function()? nativePickImage;

  final Map<String, Uint8List> _memoryCache = <String, Uint8List>{};

  static String? validateImageUrl(String rawUrl) {
    final String trimmed = rawUrl.trim();
    if (trimmed.isEmpty) {
      return 'Enter an image URL.';
    }
    final Uri? uri = Uri.tryParse(trimmed);
    if (uri == null ||
        !(uri.isScheme('https') || uri.isScheme('http')) ||
        uri.host.trim().isEmpty) {
      return 'Enter a valid http:// or https:// image URL.';
    }
    return null;
  }

  /// Checks binary magic headers so executable / HTML / non-image payloads are rejected.
  static bool isSupportedImageBytes(Uint8List bytes) {
    if (bytes.length < 12) return false;
    final bool isPng =
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47;
    final bool isJpeg =
        bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF;
    final bool isGif =
        bytes[0] == 0x47 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x38;
    final bool isWebp =
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50;
    return isPng || isJpeg || isGif || isWebp;
  }

  Future<Directory> _cacheDir() async {
    if (cacheDirectoryProvider != null) {
      return cacheDirectoryProvider!();
    }
    Directory base;
    try {
      base = await getApplicationDocumentsDirectory();
    } catch (_) {
      base = Directory.systemTemp;
    }
    final Directory dir = Directory(
      '${base.path}${Platform.pathSeparator}Kanakupillai${Platform.pathSeparator}ThemeCache',
    );
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  String _urlCacheFileName(String url) {
    int hash = 2166136261;
    for (final int unit in url.codeUnits) {
      hash ^= unit;
      hash = (hash * 16777619) & 0x7fffffff;
    }
    return 'theme_img_$hash.bin';
  }

  Future<PdfFetchedImageResponse> _defaultFetch(Uri uri) async {
    final HttpClient client = HttpClient()..connectionTimeout = fetchTimeout;
    try {
      final HttpClientRequest request = await client
          .getUrl(uri)
          .timeout(fetchTimeout);
      final HttpClientResponse response = await request.close().timeout(
        fetchTimeout,
      );
      final BytesBuilder builder = BytesBuilder(copy: false);
      int total = 0;
      await for (final List<int> chunk in response.timeout(fetchTimeout)) {
        total += chunk.length;
        if (total > maxImageBytes) {
          throw const PdfImageValidationException(
            'Image file exceeds the 5 MB size limit.',
          );
        }
        builder.add(chunk);
      }
      return PdfFetchedImageResponse(
        statusCode: response.statusCode,
        bodyBytes: builder.takeBytes(),
        contentType: response.headers.value(HttpHeaders.contentTypeHeader),
      );
    } finally {
      client.close(force: true);
    }
  }

  /// Loads image bytes from a validated URL with memory + disk caching.
  Future<Uint8List> fetchAndValidateUrl(String rawUrl) async {
    final String? validationError = validateImageUrl(rawUrl);
    if (validationError != null) {
      throw PdfImageValidationException(validationError);
    }
    final String normalized = rawUrl.trim();
    final Uint8List? memHit = _memoryCache[normalized];
    if (memHit != null) return memHit;

    try {
      final Directory dir = await _cacheDir();
      final File cached = File(
        '${dir.path}${Platform.pathSeparator}${_urlCacheFileName(normalized)}',
      );
      if (await cached.exists()) {
        final Uint8List diskBytes = await cached.readAsBytes();
        if (diskBytes.length <= maxImageBytes &&
            isSupportedImageBytes(diskBytes)) {
          _memoryCache[normalized] = diskBytes;
          return diskBytes;
        }
      }
    } catch (_) {}

    final PdfFetchedImageResponse response;
    try {
      final Uri uri = Uri.parse(normalized);
      response = await (imageFetcher != null
          ? imageFetcher!(uri)
          : _defaultFetch(uri));
    } on PdfImageValidationException {
      rethrow;
    } on TimeoutException {
      throw const PdfImageValidationException(
        'Timed out while loading the image. Check your internet connection.',
      );
    } catch (_) {
      throw const PdfImageValidationException(
        'Unable to reach the image URL. Check your network connection.',
      );
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw PdfImageValidationException(
        'Image unavailable (HTTP ${response.statusCode}). Check the URL and try again.',
      );
    }
    final String? contentType = response.contentType?.toLowerCase();
    if (contentType != null &&
        contentType.isNotEmpty &&
        !contentType.startsWith('image/') &&
        !contentType.contains('octet-stream')) {
      throw const PdfImageValidationException(
        'The URL does not point to a supported image format (PNG, JPEG, or WebP).',
      );
    }
    final Uint8List bytes = response.bodyBytes;
    if (bytes.isEmpty) {
      throw const PdfImageValidationException(
        'Downloaded image file is empty.',
      );
    }
    if (bytes.length > maxImageBytes) {
      throw const PdfImageValidationException(
        'Image file exceeds the 5 MB size limit.',
      );
    }
    if (!isSupportedImageBytes(bytes)) {
      throw const PdfImageValidationException(
        'Unsupported or unsafe file format. Choose a valid PNG, JPEG, or WebP image.',
      );
    }

    _memoryCache[normalized] = bytes;
    try {
      final Directory dir = await _cacheDir();
      final File cached = File(
        '${dir.path}${Platform.pathSeparator}${_urlCacheFileName(normalized)}',
      );
      await cached.writeAsBytes(bytes, flush: true);
    } catch (_) {}
    return bytes;
  }

  /// Reads & validates a local image file already copied into app storage.
  Future<Uint8List> loadLocalImage(String path) async {
    final Uint8List? memHit = _memoryCache[path];
    if (memHit != null) return memHit;
    final File file = File(path);
    if (!await file.exists()) {
      throw const PdfImageValidationException(
        'Selected local image file could not be found.',
      );
    }
    final int size = await file.length();
    if (size <= 0 || size > maxImageBytes) {
      throw const PdfImageValidationException(
        'Local image must be non-empty and under 5 MB.',
      );
    }
    final Uint8List bytes = await file.readAsBytes();
    if (!isSupportedImageBytes(bytes)) {
      throw const PdfImageValidationException(
        'Selected file is not a supported image format.',
      );
    }
    _memoryCache[path] = bytes;
    return bytes;
  }

  /// Opens the platform document picker for local image selection (if supported).
  Future<String?> pickLocalImage() async {
    if (nativePickImage != null) {
      return nativePickImage!();
    }
    try {
      final String? path = await _storageChannel.invokeMethod<String>(
        'pickLocalImage',
      );
      return path;
    } on PlatformException catch (e) {
      throw PdfImageValidationException(
        e.message ?? 'Could not select local image.',
      );
    } on MissingPluginException {
      return null;
    }
  }

  /// Resolves active custom PDF header bytes safely without throwing into PDF generation.
  Future<Uint8List?> resolveOptionalImageBytes({
    String? localPath,
    String? imageUrl,
  }) async {
    if (localPath != null && localPath.trim().isNotEmpty) {
      try {
        return await loadLocalImage(localPath.trim());
      } catch (_) {}
    }
    if (imageUrl != null && imageUrl.trim().isNotEmpty) {
      try {
        return await fetchAndValidateUrl(imageUrl.trim());
      } catch (_) {}
    }
    return null;
  }
}
