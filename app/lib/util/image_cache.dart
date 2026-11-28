import 'package:cached_network_image/cached_network_image.dart';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:hiiko/services/device_session_store.dart';
import 'package:hiiko/util/app_config.dart';

/// Disk-cached image provider for every network image in the app.
///
/// Use this instead of a bare `CachedNetworkImageProvider`: that one fetches
/// through [DefaultCacheManager], whose HTTP client never sees the session
/// cookie. On a private instance (`PUBLIC_PRIVATE_INSTANCE=true`)
/// `web/src/hooks.server.ts` rejects every `/api/v1/files` request without
/// `pb_auth` with a 401, so all photos and avatars failed to load (#1456).
ImageProvider hiikoImageProvider(String url) =>
    CachedNetworkImageProvider(url, cacheManager: HiikoImageCacheManager());

/// [CacheManager] whose fetches carry the cookies the API client holds for
/// the requested host.
///
/// Reuses [DefaultCacheManager.key], so images cached before this manager
/// existed are still served from disk. Nothing else may open a
/// [DefaultCacheManager]: two managers on one key share a database without
/// sharing their in-memory state.
class HiikoImageCacheManager extends CacheManager with ImageCacheManager {
  /// The API client's cookie jar, set once in `main()` before `runApp`.
  ///
  /// Static rather than read from `cookieJarProvider` because image providers
  /// are built in plain widgets with no [Ref]. Null (in tests) sends no
  /// cookie.
  static CookieJar? cookieJar;

  /// Device session token (`wds_…`) for backend image URLs. The `pb_auth`
  /// cookie is removed once a device token is minted, so on a private
  /// instance (`PUBLIC_PRIVATE_INSTANCE=true`) photos need this Bearer header.
  /// Overridable in tests.
  static String? Function() deviceToken = () => DeviceSessionStore.latestToken;

  /// Server whose image URLs may carry the token; any other host never does.
  static Uri backendUri = Uri.parse(kDefaultServerUrl);

  static final HiikoImageCacheManager _instance =
      HiikoImageCacheManager._();

  factory HiikoImageCacheManager() => _instance;

  HiikoImageCacheManager._()
    : super(Config(DefaultCacheManager.key, fileService: CookieFileService()));
}

/// [HttpFileService] that adds the [HiikoImageCacheManager.cookieJar]
/// cookies matching each requested URL.
class CookieFileService extends HttpFileService {
  CookieFileService({super.httpClient});

  @override
  Future<FileServiceResponse> get(
    String url, {
    Map<String, String>? headers,
  }) async {
    final uri = Uri.parse(url);
    final extra = <String, String>{};

    // Bearer only to our own backend, over the same scheme as the configured
    // server (so never cleartext to an https instance).
    final backend = HiikoImageCacheManager.backendUri;
    final token = HiikoImageCacheManager.deviceToken();
    if (token != null &&
        token.isNotEmpty &&
        uri.host == backend.host &&
        uri.scheme == backend.scheme &&
        !(headers?.keys.any((k) => k.toLowerCase() == 'authorization') ??
            false)) {
      extra['authorization'] = 'Bearer $token';
    }

    final jar = HiikoImageCacheManager.cookieJar;
    if (jar != null) {
      // The jar matches cookies by domain and path, so a remote actor's avatar
      // or a DiceBear fallback never receives this instance's session token.
      //
      // It does not enforce `Secure` (cookie_jar 4.0.9 returns unexpired
      // Secure cookies for http URLs), and image URLs are not all ours: a
      // federated actor picks its own icon URL, and `http://<this host>/x.png`
      // would otherwise put the session token on the wire in cleartext.
      final cookies = (await jar.loadForRequest(uri))
          .where((c) => !c.secure || uri.isScheme('https'))
          .toList();
      if (cookies.isNotEmpty) {
        extra['cookie'] = CookieManager.getCookies(cookies);
      }
    }

    if (extra.isEmpty) return super.get(url, headers: headers);
    return super.get(url, headers: {...?headers, ...extra});
  }
}
