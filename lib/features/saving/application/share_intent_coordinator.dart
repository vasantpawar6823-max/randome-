import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:savebox/features/saving/domain/services/url_detector.dart';
import 'package:savebox/features/saving/presentation/widgets/quick_save_sheet.dart';

/// Abstraction over `ReceiveSharingIntent` for testability and platform safety.
abstract class ShareIntentSource {
  /// Returns media/text payloads delivered when launching the app via Share.
  Future<List<SharedMediaFile>> getInitialMedia();

  /// Stream of media/text payloads received while the app is running.
  Stream<List<SharedMediaFile>> getMediaStream();

  /// Clears any cached initial share payload on the native platform side.
  Future<void> reset();
}

/// Default [ShareIntentSource] backed by `package:receive_sharing_intent`.
///
/// Safely catches [MissingPluginException], [PlatformException], and
/// [UnimplementedError] on desktop, web, and widget-test environments where
/// mobile share-intent channels are unavailable.
class ReceiveSharingIntentSource implements ShareIntentSource {
  const ReceiveSharingIntentSource();

  bool get _isSupportedMobilePlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  Future<List<SharedMediaFile>> getInitialMedia() async {
    if (!_isSupportedMobilePlatform) {
      return const <SharedMediaFile>[];
    }
    try {
      return await ReceiveSharingIntent.instance.getInitialMedia();
    } on MissingPluginException {
      return const <SharedMediaFile>[];
    } on PlatformException {
      return const <SharedMediaFile>[];
    } on UnimplementedError {
      return const <SharedMediaFile>[];
    }
  }

  @override
  Stream<List<SharedMediaFile>> getMediaStream() {
    if (!_isSupportedMobilePlatform) {
      return const Stream<List<SharedMediaFile>>.empty();
    }
    try {
      return ReceiveSharingIntent.instance.getMediaStream().handleError(
        (Object error, StackTrace stackTrace) {},
        test: (Object? error) =>
            error is MissingPluginException ||
            error is PlatformException ||
            error is UnimplementedError,
      );
    } on MissingPluginException {
      return const Stream<List<SharedMediaFile>>.empty();
    } on PlatformException {
      return const Stream<List<SharedMediaFile>>.empty();
    } on UnimplementedError {
      return const Stream<List<SharedMediaFile>>.empty();
    }
  }

  @override
  Future<void> reset() async {
    if (!_isSupportedMobilePlatform) {
      return;
    }
    try {
      await ReceiveSharingIntent.instance.reset();
    } on MissingPluginException {
      // No-op when mobile platform channel is absent.
    } on PlatformException {
      // No-op when platform plugin cannot reset.
    } on UnimplementedError {
      // No-op when unimplemented on current host.
    }
  }
}

/// Provides the active [ShareIntentSource], overridable in tests.
final shareIntentSourceProvider = Provider<ShareIntentSource>(
  (Ref ref) => const ReceiveSharingIntentSource(),
);

/// State tracked by [ShareIntentCoordinator].
@immutable
class ShareIntentState {
  const ShareIntentState({
    this.pendingSharedText,
    this.isSheetOpen = false,
  });

  final String? pendingSharedText;
  final bool isSheetOpen;

  ShareIntentState copyWith({
    String? pendingSharedText,
    bool clearPendingSharedText = false,
    bool? isSheetOpen,
  }) {
    return ShareIntentState(
      pendingSharedText: clearPendingSharedText
          ? null
          : (pendingSharedText ?? this.pendingSharedText),
      isSheetOpen: isSheetOpen ?? this.isSheetOpen,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ShareIntentState &&
          runtimeType == other.runtimeType &&
          pendingSharedText == other.pendingSharedText &&
          isSheetOpen == other.isSheetOpen;

  @override
  int get hashCode => Object.hash(pendingSharedText, isSheetOpen);
}

/// Signature for presenting the Quick Save UI when a share intent arrives.
typedef QuickSaveSheetPresenter = Future<void> Function(
  BuildContext context,
  String sharedText,
);

/// Coordinates Android/iOS incoming share intents and opens [QuickSaveSheet].
class ShareIntentCoordinator extends Notifier<ShareIntentState> {
  @override
  ShareIntentState build() {
    final ShareIntentSource source = ref.watch(shareIntentSourceProvider);

    final StreamSubscription<List<SharedMediaFile>> subscription =
        source.getMediaStream().listen(
      (List<SharedMediaFile> files) {
        _handleIncomingFiles(files, source);
      },
      onError: (Object error, StackTrace stackTrace) {
        // Ignore platform stream errors to keep the app shell resilient.
      },
    );
    ref.onDispose(subscription.cancel);

    unawaited(_loadInitialMedia(source));
    return const ShareIntentState();
  }

  Future<void> _loadInitialMedia(ShareIntentSource source) async {
    try {
      final List<SharedMediaFile> initialFiles = await source.getInitialMedia();
      if (!ref.mounted || initialFiles.isEmpty) {
        return;
      }
      _handleIncomingFiles(initialFiles, source);
    } catch (_) {
      // Safely ignore unavailable platform share channels during startup/tests.
    }
  }

  void _handleIncomingFiles(
    List<SharedMediaFile> files,
    ShareIntentSource source,
  ) {
    final String? sharedText = extractSharedText(files);
    if (sharedText == null || sharedText.isEmpty) {
      return;
    }
    state = state.copyWith(pendingSharedText: sharedText);
    unawaited(_safeReset(source));
  }

  Future<void> _safeReset(ShareIntentSource source) async {
    try {
      await source.reset();
    } catch (_) {
      // Ignore reset errors on unsupported platforms.
    }
  }

  /// Surfaces [sharedText] as a pending share intent (useful in tests or deep links).
  void receiveSharedText(String sharedText) {
    final String trimmed = sharedText.trim();
    if (trimmed.isEmpty) {
      return;
    }
    state = state.copyWith(pendingSharedText: trimmed);
  }

  /// Clears and returns the pending shared text without opening UI.
  String? consumePendingSharedText() {
    final String? text = state.pendingSharedText;
    if (text == null) {
      return null;
    }
    state = state.copyWith(clearPendingSharedText: true);
    return text;
  }

  /// Opens [QuickSaveSheet] using [context] when a pending share is queued.
  Future<void> openPendingSheetIfReady(
    BuildContext? context, {
    QuickSaveSheetPresenter? presenter,
  }) async {
    final String? pending = state.pendingSharedText;
    if (pending == null || state.isSheetOpen || context == null || !context.mounted) {
      return;
    }

    state = state.copyWith(
      clearPendingSharedText: true,
      isSheetOpen: true,
    );

    try {
      if (presenter != null) {
        await presenter(context, pending);
      } else {
        await QuickSaveSheet.show(
          context,
          initialSharedText: pending,
        );
      }
    } finally {
      if (ref.mounted) {
        state = state.copyWith(isSheetOpen: false);
      }
    }
  }

  /// Extracts the best candidate URL or text payload from [files].
  static String? extractSharedText(List<SharedMediaFile> files) {
    String? fallbackText;

    for (final SharedMediaFile file in files) {
      if (file.type != SharedMediaType.text &&
          file.type != SharedMediaType.url) {
        continue;
      }
      final String combined = _combinePathAndMessage(file);
      if (combined.isEmpty) {
        continue;
      }
      if (UrlDetector.tryExtractFirstUrl(combined) != null) {
        return combined;
      }
      fallbackText ??= combined;
    }

    if (fallbackText != null) {
      return fallbackText;
    }

    for (final SharedMediaFile file in files) {
      final String combined = _combinePathAndMessage(file);
      if (combined.isNotEmpty &&
          UrlDetector.tryExtractFirstUrl(combined) != null) {
        return combined;
      }
    }

    return null;
  }

  static String _combinePathAndMessage(SharedMediaFile file) {
    final String path = file.path.trim();
    final String message = (file.message ?? '').trim();
    if (path.isNotEmpty && message.isNotEmpty && path != message) {
      return '$message\n$path';
    }
    return path.isNotEmpty ? path : message;
  }
}

/// Exposes [ShareIntentCoordinator] for app-level share intent handling.
final shareIntentCoordinatorProvider =
    NotifierProvider<ShareIntentCoordinator, ShareIntentState>(
  ShareIntentCoordinator.new,
);
