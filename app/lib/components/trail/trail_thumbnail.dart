import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/components/base/hiiko_photo.dart';
import 'package:hiiko/components/trail/trail_photo_placeholder.dart';
import 'package:hiiko/models/trail_summary.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/util/app_config.dart';

/// Resolves and renders a trail thumbnail using [authProvider]'s configured
/// `serverUrl` (falling back to [kDefaultServerUrl]) without calling
/// synchronous `File.existsSync()` inside `build()`.
///
/// When [trail] has a local photo path, renders [HiikoPhoto.file] whose
/// `errorBuilder` transparently falls back to the network thumbnail (when
/// available) or [placeholder].
class TrailThumbnail extends ConsumerWidget {
  const TrailThumbnail({
    super.key,
    required this.trail,
    this.thumb = '600x0',
    this.placeholderBuilder,
  });

  final TrailSummary trail;
  final String thumb;
  final Widget Function(BuildContext context)? placeholderBuilder;

  Widget _placeholder(BuildContext context) =>
      placeholderBuilder?.call(context) ?? const TrailPhotoPlaceholder();

  /// Returns `true` when [trail] has either a local photo candidate or a
  /// non-placeholder network thumbnail.
  static bool hasPhotoCandidate(TrailSummary trail) {
    final hasLocal = trail.isLocal && trail.localPhotos.isNotEmpty;
    final hasRemote = !isPlaceholderPhotoName(trail.summaryThumbnail);
    return hasLocal || hasRemote;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final serverUrl =
        ref.watch(authProvider).value?.serverUrl ?? kDefaultServerUrl;

    final String? localPath = trail.isLocal && trail.localPhotos.isNotEmpty
        ? trail.localPhotos.first
        : null;

    final String? networkUrl = !isPlaceholderPhotoName(trail.summaryThumbnail)
        ? trail.getFileUrl(serverUrl, trail.summaryThumbnail, thumb: thumb)
        : null;

    Widget buildNetworkOrPlaceholder(BuildContext ctx) {
      if (networkUrl != null) {
        return HiikoPhoto.network(
          networkUrl,
          errorBuilder: _placeholder,
        );
      }
      return _placeholder(ctx);
    }

    if (localPath != null) {
      return HiikoPhoto.file(
        localPath,
        errorBuilder: buildNetworkOrPlaceholder,
      );
    }

    return buildNetworkOrPlaceholder(context);
  }
}
