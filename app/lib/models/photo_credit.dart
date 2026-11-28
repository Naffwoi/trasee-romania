class PhotoCredit {
  const PhotoCredit({
    required this.file,
    required this.author,
    required this.license,
    this.sourceName = '',
    this.sourceUrl = '',
    this.authorUrl = '',
    this.licenseUrl = '',
    this.notice = '',
    this.match = '',
    this.hotlinkRequired = false,
    this.imageUrl = '',
  });

  final String file;
  final String author;
  final String license;
  final String sourceName;
  final String sourceUrl;
  final String authorUrl;
  final String licenseUrl;
  final String notice;
  final String match;
  final bool hotlinkRequired;
  final String imageUrl;

  /// "CC BY-SA 3.0" when a licence is known, else the source name ("Carpati.org").
  String get licenseOrSource => license.isNotEmpty ? license : sourceName;

  bool get isIllustrative => match.trim().toLowerCase() == 'illustrative';

  bool get isUnsplash =>
      sourceName.trim().toLowerCase().contains('unsplash') ||
      _hasDomainHost(sourceUrl, 'unsplash.com') ||
      _hasDomainHost(imageUrl, 'unsplash.com') ||
      _hasDomainHost(authorUrl, 'unsplash.com');

  bool get isPexels =>
      sourceName.trim().toLowerCase().contains('pexels') ||
      _hasDomainHost(sourceUrl, 'pexels.com') ||
      _hasDomainHost(imageUrl, 'pexels.com') ||
      _hasDomainHost(authorUrl, 'pexels.com');

  static bool _hasDomainHost(String url, String domain) {
    final uri = safeCreditUri(url);
    if (uri == null) return false;
    final host = uri.host.toLowerCase();
    return host == domain || host.endsWith('.$domain');
  }

  static String _stringField(Object? value) => value is String ? value : '';

  static bool _boolField(Object? value) => value is bool && value;

  factory PhotoCredit.fromJson(Map<String, dynamic> json) => PhotoCredit(
        file: _stringField(json['file']),
        author: _stringField(json['author']),
        license: _stringField(json['license']),
        sourceName: _stringField(json['source_name']),
        sourceUrl: _stringField(json['source_url']),
        authorUrl: _stringField(json['author_url']),
        licenseUrl: _stringField(json['license_url']),
        notice: _stringField(json['notice']),
        match: _stringField(json['match']),
        hotlinkRequired: _boolField(json['hotlink_required']),
        imageUrl: _stringField(json['image_url']),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'file': file,
        'author': author,
        'license': license,
        'source_name': sourceName,
        'source_url': sourceUrl,
        if (authorUrl.isNotEmpty) 'author_url': authorUrl,
        if (licenseUrl.isNotEmpty) 'license_url': licenseUrl,
        if (notice.isNotEmpty) 'notice': notice,
        if (match.isNotEmpty) 'match': match,
        if (hotlinkRequired) 'hotlink_required': hotlinkRequired,
        if (imageUrl.isNotEmpty) 'image_url': imageUrl,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PhotoCredit &&
          other.file == file &&
          other.author == author &&
          other.license == license &&
          other.sourceName == sourceName &&
          other.sourceUrl == sourceUrl &&
          other.authorUrl == authorUrl &&
          other.licenseUrl == licenseUrl &&
          other.notice == notice &&
          other.match == match &&
          other.hotlinkRequired == hotlinkRequired &&
          other.imageUrl == imageUrl;

  @override
  int get hashCode => Object.hash(
        file,
        author,
        license,
        sourceName,
        sourceUrl,
        authorUrl,
        licenseUrl,
        notice,
        match,
        hotlinkRequired,
        imageUrl,
      );
}

/// Parses [url] and returns a [Uri] only when its scheme is `http` or `https`
/// and it has a non-empty host; otherwise returns `null`.
Uri? safeCreditUri(String url) {
  final trimmed = url.trim();
  if (trimmed.isEmpty) return null;
  final uri = Uri.tryParse(trimmed);
  if (uri == null) return null;
  final scheme = uri.scheme.toLowerCase();
  if ((scheme != 'http' && scheme != 'https') || uri.host.isEmpty) {
    return null;
  }
  return uri;
}

/// Validates [url] via [safeCreditUri] and, when its host is `unsplash.com` or
/// `*.unsplash.com`, appends Unsplash referral UTM query parameters
/// (`utm_source=hiiko&utm_medium=referral`).
Uri? withUnsplashUtm(String url) {
  final uri = safeCreditUri(url);
  if (uri == null) return null;
  final host = uri.host.toLowerCase();
  if (host != 'unsplash.com' && !host.endsWith('.unsplash.com')) {
    return uri;
  }
  final params = Map<String, String>.from(uri.queryParameters);
  params['utm_source'] = 'hiiko';
  params['utm_medium'] = 'referral';
  return uri.replace(queryParameters: params);
}

/// Formats photo credit attribution without dangling separators when fields
/// are missing.
String creditLabel({
  required String author,
  String license = '',
  String sourceName = '',
}) {
  final a = author.trim();
  final ls = license.trim().isNotEmpty ? license.trim() : sourceName.trim();
  if (a.isNotEmpty && ls.isNotEmpty) return '$a · $ls';
  if (a.isNotEmpty) return a;
  return ls;
}

/// PocketBase returns `null` for an empty json field.
List<PhotoCredit> photoCreditsFromJson(Object? raw) {
  if (raw is! List) return const <PhotoCredit>[];
  return [
    for (final item in raw)
      if (item is Map) PhotoCredit.fromJson(Map<String, dynamic>.from(item)),
  ];
}

/// The credit whose stored filename appears in [photoUrl] or whose [imageUrl]
/// matches [photoUrl], or null.
PhotoCredit? creditForPhotoUrl(String photoUrl, List<PhotoCredit> credits) {
  for (final c in credits) {
    if (c.file.isNotEmpty && photoUrl.contains('/${c.file}')) return c;
    if (c.imageUrl.isNotEmpty && photoUrl == c.imageUrl) return c;
  }
  return null;
}
