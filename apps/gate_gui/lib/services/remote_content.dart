import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

/// Content that can change without shipping a new build.
///
/// The bundle is one JSON document served over HTTPS. It carries the manual
/// text and a flat table of short strings; anything absent from it keeps the
/// value that was compiled into the app. A failed request, a malformed body or
/// an unreadable cache is treated as "no override" rather than an error — the
/// UI must never depend on the network being there.
class RemoteContent {
  RemoteContent._();

  static final RemoteContent instance = RemoteContent._();

  static const String manifestUrl =
      'https://dl.903333.xyz/content/manifest.json';

  static const Duration _timeout = Duration(seconds: 8);
  static const int _maxBytes = 512 * 1024;

  static const String _keyVersion = 'remote.version';
  static const String _keyGuide = 'remote.guide';
  static const String _keyStrings = 'remote.strings';

  Map<String, dynamic>? _guide;
  Map<String, String> _strings = const <String, String>{};
  String _version = '';
  bool _restored = false;
  Future<void>? _inflight;

  Map<String, dynamic>? get guide => _guide;

  String get version => _version;

  String? string(String key) => _strings[key];

  /// Loads the cached copy. Cheap and safe to call from any `initState`.
  Future<void> restore() async {
    if (_restored) return;
    _restored = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      _version = prefs.getString(_keyVersion) ?? '';

      final cachedGuide = prefs.getString(_keyGuide);
      if (cachedGuide != null && cachedGuide.isNotEmpty) {
        final decoded = jsonDecode(cachedGuide);
        if (decoded is Map<String, dynamic>) {
          _guide = decoded;
        }
      }

      final cachedStrings = prefs.getString(_keyStrings);
      if (cachedStrings != null && cachedStrings.isNotEmpty) {
        _strings = _flatten(jsonDecode(cachedStrings));
      }
    } catch (_) {
      _guide = null;
      _strings = const <String, String>{};
    }
  }

  /// Fetches the bundle, ignoring it when the version already matches.
  Future<void> refresh() {
    final running = _inflight;
    if (running != null) return running;
    final future = _refresh();
    _inflight = future;
    return future.whenComplete(() {
      _inflight = null;
    });
  }

  Future<void> _refresh() async {
    await restore();
    final manifest = await _fetch();
    if (manifest == null) return;

    final version = manifest['version'];
    if (version is! String || version.isEmpty || version == _version) return;

    final prefs = await SharedPreferences.getInstance();
    var accepted = false;

    final guide = manifest['guide'];
    if (guide is Map<String, dynamic> && _looksLikeGuide(guide)) {
      await prefs.setString(_keyGuide, jsonEncode(guide));
      _guide = guide;
      accepted = true;
    }

    final strings = _flatten(manifest['strings']);
    if (strings.isNotEmpty) {
      await prefs.setString(_keyStrings, jsonEncode(strings));
      _strings = strings;
      accepted = true;
    }

    if (accepted) {
      _version = version;
      await prefs.setString(_keyVersion, version);
    }
  }

  bool _looksLikeGuide(Map<String, dynamic> guide) {
    final sections = guide['sections'];
    return sections is List && sections.isNotEmpty;
  }

  Map<String, String> _flatten(Object? raw) {
    if (raw is! Map) return const <String, String>{};
    return <String, String>{
      for (final entry in raw.entries)
        if (entry.value is String) '${entry.key}': entry.value as String,
    };
  }

  Future<Map<String, dynamic>?> _fetch() async {
    final client = HttpClient()..connectionTimeout = _timeout;
    try {
      final request = await client
          .getUrl(Uri.parse(manifestUrl))
          .timeout(_timeout);
      request.headers.set(
        HttpHeaders.userAgentHeader,
        'GateRoute/${Platform.operatingSystem}',
      );
      final response = await request.close().timeout(_timeout);
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        return null;
      }

      final builder = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(_timeout)) {
        builder.add(chunk);
        if (builder.length > _maxBytes) {
          return null;
        }
      }

      final body = utf8.decode(builder.takeBytes(), allowMalformed: true);
      final decoded = jsonDecode(body);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }
}
