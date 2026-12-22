import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:material_ui/material_ui.dart';

import '../../services/ads_service.dart';
import '../config/ads_config.dart';
import '../theme/app_colors.dart';

enum _AdSlotPhase { idle, loading, loaded, hidden }

/// Reusable anchored adaptive banner advertisement slot placed strictly once
/// beneath the shared bottom navigation bar.
class AdSlot extends ConsumerStatefulWidget {
  const AdSlot({this.maxRetries = 2, this.retryDelayBuilder, super.key});

  final int maxRetries;
  final Duration Function(int retryAttempt)? retryDelayBuilder;

  @override
  ConsumerState<AdSlot> createState() => _AdSlotState();
}

class _AdSlotState extends ConsumerState<AdSlot> {
  static const double _defaultPlaceholderHeight = 48.0;

  _AdSlotPhase _phase = _AdSlotPhase.idle;
  BannerAdHandle? _adHandle;
  Timer? _retryTimer;
  bool _disposed = false;
  bool _isLoading = false;
  int _retryCount = 0;
  int _loadedWidthDp = 0;

  @override
  void dispose() {
    _disposed = true;
    _retryTimer?.cancel();
    _retryTimer = null;
    final BannerAdHandle? existing = _adHandle;
    _adHandle = null;
    if (existing != null) {
      unawaited(existing.dispose());
    }
    super.dispose();
  }

  void _scheduleLoadIfEligible(AdsServiceState adsState, int availableWidthDp) {
    if (_disposed) return;
    if (!adsState.isReadyToLoadAds) {
      if (adsState.status == AdsInitializationStatus.consentDenied ||
          adsState.status == AdsInitializationStatus.unavailable ||
          adsState.status == AdsInitializationStatus.error) {
        if (_phase != _AdSlotPhase.hidden) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && !_disposed) {
              setState(() => _phase = _AdSlotPhase.hidden);
            }
          });
        }
      }
      return;
    }

    if (availableWidthDp <= 0) return;

    // Prevent duplicate loads across tab switches / rebuilds once loading, loaded, or failed out.
    if (_phase == _AdSlotPhase.hidden || _isLoading) return;
    if (_phase == _AdSlotPhase.loaded &&
        (_loadedWidthDp - availableWidthDp).abs() < 4) {
      return;
    }
    if (_phase == _AdSlotPhase.loading || _retryTimer?.isActive == true) {
      return;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_disposed) {
        unawaited(_loadAdaptiveBanner(availableWidthDp));
      }
    });
  }

  Future<void> _loadAdaptiveBanner(int widthDp) async {
    if (_disposed || _isLoading || widthDp <= 0) return;
    if (_phase == _AdSlotPhase.loaded && (_loadedWidthDp - widthDp).abs() < 4) {
      return;
    }

    final AdsServiceState adsState = ref.read(adsServiceProvider);
    if (!adsState.isReadyToLoadAds) {
      if (mounted) setState(() => _phase = _AdSlotPhase.hidden);
      return;
    }

    _isLoading = true;
    if (mounted) {
      setState(() => _phase = _AdSlotPhase.loading);
    }

    final AdsBackend backend = ref.read(adsBackendProvider);
    final AdSize? size = await backend.getAdaptiveBannerSize(widthDp);
    if (_disposed || !mounted) {
      _isLoading = false;
      return;
    }

    if (size == null) {
      _isLoading = false;
      _handleLoadFailure(widthDp);
      return;
    }

    final BannerAdHandle? previous = _adHandle;
    _adHandle = null;
    if (previous != null) {
      await previous.dispose();
    }

    late final BannerAdHandle nextHandle;
    nextHandle = backend.createBannerAd(
      adUnitId: AdsConfig.bannerAdUnitId,
      size: size,
      onLoaded: () {
        if (_disposed || !mounted) {
          unawaited(nextHandle.dispose());
          return;
        }
        _isLoading = false;
        _retryCount = 0;
        _loadedWidthDp = widthDp;
        _adHandle = nextHandle;
        setState(() => _phase = _AdSlotPhase.loaded);
      },
      onFailed: (String _) {
        if (_disposed || !mounted) {
          unawaited(nextHandle.dispose());
          return;
        }
        _isLoading = false;
        if (identical(_adHandle, nextHandle)) {
          _adHandle = null;
        }
        unawaited(nextHandle.dispose());
        _handleLoadFailure(widthDp);
      },
    );

    _adHandle = nextHandle;
    try {
      await nextHandle.load();
    } catch (_) {
      if (_disposed || !mounted) return;
      _isLoading = false;
      if (identical(_adHandle, nextHandle)) {
        _adHandle = null;
      }
      unawaited(nextHandle.dispose());
      _handleLoadFailure(widthDp);
    }
  }

  void _handleLoadFailure(int widthDp) {
    if (_disposed || !mounted) return;
    if (_retryCount < widget.maxRetries) {
      final int attempt = _retryCount;
      _retryCount++;
      final Duration delay = widget.retryDelayBuilder != null
          ? widget.retryDelayBuilder!(attempt)
          : Duration(seconds: 2 * (1 << attempt));
      _retryTimer?.cancel();
      _retryTimer = Timer(delay, () {
        if (mounted && !_disposed) {
          unawaited(_loadAdaptiveBanner(widthDp));
        }
      });
      return;
    }
    setState(() => _phase = _AdSlotPhase.hidden);
  }

  @override
  Widget build(BuildContext context) {
    final AdsServiceState adsState = ref.watch(adsServiceProvider);

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double rawWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        final int widthDp = rawWidth.truncate();

        _scheduleLoadIfEligible(adsState, widthDp);

        if (_phase == _AdSlotPhase.hidden ||
            (_phase == _AdSlotPhase.idle && !adsState.isReadyToLoadAds)) {
          return const SizedBox.shrink();
        }

        if (_phase == _AdSlotPhase.loaded && _adHandle != null) {
          // Guard against temporary horizontal overflow while resizing to a narrower viewport.
          if (_adHandle!.widthDp > rawWidth + 0.5) {
            return const SizedBox.shrink();
          }
          final AppThemeExtension colors = context.appColors;
          return DecoratedBox(
            key: const Key('ad-slot-loaded'),
            decoration: BoxDecoration(
              color: colors.mutedSurface,
              border: Border(top: BorderSide(color: colors.border)),
            ),
            child: Center(
              child: SizedBox(
                width: _adHandle!.widthDp,
                height: _adHandle!.heightDp,
                child: _adHandle!.buildWidget(),
              ),
            ),
          );
        }

        if (_phase == _AdSlotPhase.loading ||
            (_phase == _AdSlotPhase.idle && adsState.isReadyToLoadAds)) {
          return const _AdLoadingShimmer(
            key: Key('ad-slot-loading'),
            height: _defaultPlaceholderHeight,
          );
        }

        return const SizedBox.shrink();
      },
    );
  }
}

class _AdLoadingShimmer extends StatefulWidget {
  const _AdLoadingShimmer({required this.height, super.key});

  final double height;

  @override
  State<_AdLoadingShimmer> createState() => _AdLoadingShimmerState();
}

class _AdLoadingShimmerState extends State<_AdLoadingShimmer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 0.65;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AppThemeExtension colors = context.appColors;
    return Container(
      height: widget.height,
      width: double.infinity,
      decoration: BoxDecoration(
        color: colors.mutedSurface,
        border: Border(top: BorderSide(color: colors.border)),
      ),
      alignment: Alignment.center,
      child: FadeTransition(
        opacity: Tween<double>(begin: 0.45, end: 0.85).animate(_controller),
        child: Container(
          width: 180,
          height: 14,
          decoration: BoxDecoration(
            color: colors.border,
            borderRadius: BorderRadius.circular(7),
          ),
        ),
      ),
    );
  }
}
