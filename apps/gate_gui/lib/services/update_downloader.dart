import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../models/app_models.dart';
import 'engine_client.dart';

typedef UpdateProgressCallback = void Function(int downloaded, int total);

/// Hosts a Gate release package may be fetched from without an injected policy.
///
/// `dl.903333.xyz` is the self-hosted distribution channel; its name is also
/// pinned as `UPDATE_HOST` in `crates/gate-core/src/update.rs`, which refuses
/// any manifest or artifact URL outside it.
const Set<String> _approvedDownloadHosts = <String>{'dl.903333.xyz'};

class UpdateDownloadCancellation {
  bool _cancelled = false;
  HttpClient? _client;

  bool get isCancelled => _cancelled;

  void cancel() {
    _cancelled = true;
    try {
      _client?.close(force: true);
    } on Object {
      // The owner still closes and detaches this client in its finally block.
    }
  }

  void attach(HttpClient client) {
    _client = client;
    if (_cancelled) client.close(force: true);
  }

  void detach(HttpClient client) {
    if (identical(_client, client)) _client = null;
  }
}

class UpdateDownloadCancelled implements Exception {
  const UpdateDownloadCancelled();
}

class UpdateDownloadException implements Exception {
  const UpdateDownloadException(this.message, {this.code = 'download_failed'});

  final String message;

  /// Stable, non-sensitive token that names the failure class. The message
  /// itself never reaches the user, so the log carries this token and the
  /// banner names the failure class it stands for, on a device we cannot
  /// inspect.
  final String code;

  @override
  String toString() => message;
}

class UpdateDownloader {
  UpdateDownloader(
    this._engine, {
    HttpClient Function()? clientFactory,
    IOSink Function(File file)? sinkFactory,
    this.uriPolicy,
    this.responseTimeout = const Duration(seconds: 30),
    Uri? selfHostedBase,
  }) : _selfHostedBase =
           selfHostedBase ?? Uri.parse('https://dl.903333.xyz/files/'),
       _clientFactory = clientFactory ?? HttpClient.new,
       _sinkFactory =
           sinkFactory ?? ((file) => file.openWrite(mode: FileMode.writeOnly));

  static const Duration _connectionTimeout = Duration(seconds: 8);
  static const Duration _staleAge = Duration(days: 7);
  static const int _maximumRedirects = 5;

  final EngineClient _engine;
  final HttpClient Function() _clientFactory;
  final IOSink Function(File file) _sinkFactory;
  static Future<void> _fileOperations = Future<void>.value();
  final Duration responseTimeout;
  final bool Function(Uri uri, bool initial)? uriPolicy;

  /// Where the self-hosted origin serves a bare package name.
  ///
  /// The published manifest names the GitHub release as the mirror, and a
  /// network that blocks or throttles github.com never starts the download
  /// there. The same bare name is also served by the self-hosted origin
  /// (`/files/<name>`), so it is the second candidate for every package the
  /// manifest points elsewhere.
  final Uri _selfHostedBase;

  /// Keep download, verification, publication and cleanup in one ownership
  /// interval, including across controller replacement in the same isolate.
  Future<T> runExclusive<T>(Future<T> Function() operation) {
    final result = Completer<T>();
    _fileOperations = _fileOperations.then((_) async {
      try {
        result.complete(await operation());
      } on Object catch (error, stack) {
        result.completeError(error, stack);
      }
    });
    return result.future;
  }

  /// The URLs [package] is fetched from, in order.
  ///
  /// The manifest's own URL is always first. When it names a host other than
  /// the self-hosted origin, `<selfHostedBase>/<name>` is added as the second
  /// candidate; a candidate the active policy refuses is left out so a policy
  /// that only admits a test server does not turn into a second network call.
  @visibleForTesting
  List<Uri> downloadCandidates(UpdatePackage package) {
    final primary = Uri.parse(package.downloadUrl);
    final selfHosted = _selfHostedBase.resolve(package.name);
    if (selfHosted == primary ||
        _downloadViolation(selfHosted, initial: true) != null) {
      return <Uri>[primary];
    }
    return <Uri>[primary, selfHosted];
  }

  Future<String> download(
    UpdatePackage package, {
    required UpdateProgressCallback onProgress,
    required UpdateDownloadCancellation cancellation,
  }) async {
    _validatePackage(package);
    final directory = Directory(await _engine.getUpdateCacheDirectory());
    await directory.create(recursive: true);
    await cleanupStale(directory: directory);
    final destination = File(
      '${directory.path}${Platform.pathSeparator}${package.name}',
    );
    final partial = File('${destination.path}.part');
    await _deleteIfPresent(destination);
    await _deleteIfPresent(partial);

    Object? failure;
    StackTrace? failureStack;
    for (final candidate in downloadCandidates(package)) {
      try {
        return await _downloadFrom(
          package,
          candidate,
          partial: partial,
          onProgress: onProgress,
          cancellation: cancellation,
        );
      } on UpdateDownloadCancelled {
        rethrow;
      } on Object catch (error, stack) {
        failure ??= error;
        failureStack ??= stack;
      }
    }
    Error.throwWithStackTrace(failure!, failureStack!);
  }

  Future<String> _downloadFrom(
    UpdatePackage package,
    Uri uri, {
    required File partial,
    required UpdateProgressCallback onProgress,
    required UpdateDownloadCancellation cancellation,
  }) async {
    final client = _clientFactory();
    IOSink? sink;
    var retainPartial = false;
    Object? primaryFailure;
    try {
      client.connectionTimeout = _connectionTimeout;
      cancellation.attach(client);
      if (cancellation.isCancelled) throw const UpdateDownloadCancelled();
      final response = await _openResponse(
        client,
        uri,
      );
      final contentLength = response.contentLength;
      if (contentLength >= 0 && contentLength != package.size) {
        throw const UpdateDownloadException(
          'The downloaded package size did not match the release metadata.',
          code: 'size_mismatch',
        );
      }
      sink = _sinkFactory(partial);
      var downloaded = 0;
      onProgress(0, package.size);
      await for (final chunk in response.timeout(responseTimeout)) {
        if (cancellation.isCancelled) throw const UpdateDownloadCancelled();
        downloaded += chunk.length;
        if (downloaded > package.size) {
          throw const UpdateDownloadException(
            'The downloaded package exceeded its declared size.',
            code: 'size_exceeded',
          );
        }
        sink.add(chunk);
        onProgress(downloaded, package.size);
      }
      await sink.flush();
      await sink.close();
      sink = null;
      if (cancellation.isCancelled) throw const UpdateDownloadCancelled();
      if (downloaded != package.size) {
        throw const UpdateDownloadException(
          'The downloaded package ended before its declared size.',
          code: 'size_truncated',
        );
      }
      retainPartial = true;
      return partial.path;
    } on UpdateDownloadCancelled catch (error) {
      primaryFailure = error;
      rethrow;
    } on Object catch (error) {
      primaryFailure = error;
      if (cancellation.isCancelled) throw const UpdateDownloadCancelled();
      if (error is UpdateDownloadException) rethrow;
      throw UpdateDownloadException(
        'The update download failed: $error',
        code: 'transport_${error.runtimeType}',
      );
    } finally {
      Object? cleanupFailure;
      StackTrace? cleanupStack;
      try {
        if (sink != null) await sink.close();
      } on Object catch (error, stack) {
        cleanupFailure = error;
        cleanupStack = stack;
      }
      try {
        client.close(force: true);
      } on Object catch (error, stack) {
        cleanupFailure ??= error;
        cleanupStack ??= stack;
      } finally {
        cancellation.detach(client);
      }
      if (!retainPartial || cleanupFailure != null) {
        try {
          await _deleteIfPresent(partial);
        } on Object catch (error, stack) {
          cleanupFailure ??= error;
          cleanupStack ??= stack;
        }
      }
      if (primaryFailure == null && cleanupFailure != null) {
        Error.throwWithStackTrace(cleanupFailure, cleanupStack!);
      }
    }
  }

  Future<String> publish(String partialPath, UpdatePackage package) async {
    _validatePackage(package);
    final root = Directory(await _engine.getUpdateCacheDirectory()).absolute;
    final expectedPartial = File(
      '${root.path}${Platform.pathSeparator}${package.name}.part',
    ).absolute;
    final partial = File(partialPath).absolute;
    if (partial.path != expectedPartial.path || !await partial.exists()) {
      throw const UpdateDownloadException(
        'The verified update partial file was no longer available.',
        code: 'partial_missing',
      );
    }
    final destination = File(
      '${root.path}${Platform.pathSeparator}${package.name}',
    );
    return (await partial.rename(destination.path)).path;
  }

  /// The package file an earlier run published, when it is still in the
  /// cache at the announced size.
  ///
  /// The byte-for-byte check stays with the engine
  /// (`verifyUpdatePackage`), so this only narrows the candidates and a
  /// truncated or foreign file never reaches the ready state.
  Future<String?> cachedPackage(UpdatePackage package) async {
    try {
      _validatePackage(package);
      final directory = Directory(await _engine.getUpdateCacheDirectory());
      final file = File(
        '${directory.path}${Platform.pathSeparator}${package.name}',
      );
      if (!await file.exists()) return null;
      if (await file.length() != package.size) return null;
      return file.path;
    } on Object {
      return null;
    }
  }

  Future<void> cleanupStale({Directory? directory}) async {
    final root =
        directory ?? Directory(await _engine.getUpdateCacheDirectory());
    if (!await root.exists()) return;
    final cutoff = DateTime.now().subtract(_staleAge);
    await for (final entity in root.list(followLinks: false)) {
      if (entity is! File || !_isManagedFile(entity)) continue;
      try {
        final modified = await entity.lastModified();
        if (modified.isBefore(cutoff)) await entity.delete();
      } on FileSystemException {
        // Cleanup is best-effort and must never block app startup.
      }
    }
  }

  Future<void> discard(String? path) async {
    if (path == null || path.isEmpty) return;
    final root = Directory(await _engine.getUpdateCacheDirectory()).absolute;
    final file = File(path).absolute;
    final prefix = '${root.path}${Platform.pathSeparator}';
    if (!file.path.startsWith(prefix) || !_isManagedFile(file)) return;
    await _deleteIfPresent(file);
  }

  Future<HttpClientResponse> _openResponse(
    HttpClient client,
    Uri initial,
  ) async {
    var uri = initial;
    for (var redirects = 0; redirects <= _maximumRedirects; redirects += 1) {
      _validateDownloadUri(uri, initial: redirects == 0);
      final request = await client.getUrl(uri);
      request.followRedirects = false;
      request.headers.set(HttpHeaders.userAgentHeader, 'GateRoute update-download');
      request.headers.set(HttpHeaders.acceptHeader, 'application/octet-stream');
      final response = await request.close().timeout(responseTimeout);
      if (response.isRedirect) {
        final location = response.headers.value(HttpHeaders.locationHeader);
        if (location == null || location.isEmpty) {
          throw const UpdateDownloadException(
            'The update server returned a redirect without a destination.',
          );
        }
        await response.timeout(responseTimeout).drain<void>();
        uri = uri.resolve(location);
        continue;
      }
      if (response.statusCode != HttpStatus.ok) {
        await response.timeout(responseTimeout).drain<void>();
        throw UpdateDownloadException(
          'The update server returned HTTP ${response.statusCode}.',
          code: 'http_${response.statusCode}',
        );
      }
      return response;
    }
    throw const UpdateDownloadException(
      'The update download exceeded the redirect limit.',
    );
  }

  void _validatePackage(UpdatePackage package) {
    if (package.size <= 0 || package.size > 512 * 1024 * 1024) {
      throw const UpdateDownloadException(
        'The release declared an invalid update package size.',
      );
    }
    if (package.name.isEmpty ||
        package.name.contains('/') ||
        package.name.contains(r'\') ||
        package.name.contains('..')) {
      throw const UpdateDownloadException(
        'The release declared an invalid update package name.',
      );
    }
    // Windows installs the portable release archive in place; `.msi` stays
    // accepted so a packaged build of the same version is not rejected.
    final allowedExtensions = switch (package.platform) {
      'windows' => const <String>{'.zip', '.msi'},
      'android' => const <String>{'.apk'},
      'linux' => switch (package.installFormat) {
        'AppImage' => const <String>{'.AppImage'},
        'deb' => const <String>{'.deb'},
        'rpm' => const <String>{'.rpm'},
        _ => const <String>{},
      },
      _ => const <String>{},
    };
    if (allowedExtensions.isEmpty ||
        (package.platform == 'linux' &&
            (package.signature.length != 64 ||
                package.signatureManifest.isEmpty ||
                package.signatureManifest.length > 64 * 1024))) {
      throw const UpdateDownloadException(
        'The release installation format or signed metadata is invalid.',
      );
    }
    if (!allowedExtensions.any(package.name.endsWith)) {
      throw const UpdateDownloadException(
        'The release package did not match the current platform.',
      );
    }
    final validVariant = switch (package.platform) {
      'windows' => const <String>{'x64-v2', 'arm64'}.contains(package.variant),
      'linux' => const <String>{'amd64', 'arm64'}.contains(package.variant),
      'android' => const <String>{
        'arm64-v8a',
        'x86_64',
        'armeabi-v7a',
      }.contains(package.variant),
      _ => false,
    };
    if (!validVariant) {
      throw const UpdateDownloadException(
        'The release package platform or architecture was invalid.',
      );
    }
    if (uriPolicy == null) {
      if (!acceptsAsset(package)) {
        throw const UpdateDownloadException(
          'The update package was not an exact release asset.',
          code: 'asset_mismatch',
        );
      }
    }
  }

  /// Whether the production policy accepts [package]'s download URL.
  ///
  /// Exposed so the accepted shapes can be tested without starting a download:
  /// an accepted URL only fails later, at the network.
  @visibleForTesting
  bool acceptsAsset(UpdatePackage package) {
    final uri = Uri.tryParse(package.downloadUrl);
    final segments = uri?.pathSegments ?? const <String>[];
    // Either the published self-hosted layout (`/files/<name>`) or the
    // packaged upstream GitHub asset, and in both cases the URL must end in
    // exactly the declared package name.
    final selfHostedAsset =
        uri != null &&
        segments.length == 2 &&
        segments[0] == 'files' &&
        segments[1] == package.name &&
        _approvedDownloadHosts.contains(uri.host.toLowerCase());
    // A release asset mirrored onto any repository is accepted as long as the
    // URL still ends in exactly the declared asset name; the download host
    // itself is the slow part on a phone, so a fast mirror must be usable
    // without weakening the name check.
    //
    // Two shapes reach the same file: a pinned tag
    // (`/<owner>/<repo>/releases/download/<tag>/<name>`) and the moving alias
    // (`/<owner>/<repo>/releases/latest/download/<name>`). Both are a plain
    // redirect to an object URL, so neither is more trustworthy than the other.
    // Both shapes carry six segments: `[owner, repo, releases, download, tag,
    // file]` and `[owner, repo, releases, latest, download, file]`.
    final genericReleaseAsset =
        uri != null &&
        uri.host.toLowerCase() == 'github.com' &&
        segments.length == 6 &&
        segments[0].isNotEmpty &&
        segments[1].isNotEmpty &&
        segments[2] == 'releases' &&
        segments[5] == package.name &&
        ((segments[3] == 'download' && segments[4].isNotEmpty) ||
            (segments[3] == 'latest' && segments[4] == 'download'));
    return selfHostedAsset || genericReleaseAsset;
  }

  /// Why [uri] is refused, or null when the active policy accepts it.
  String? _downloadViolation(Uri uri, {required bool initial}) {
    final policy = uriPolicy;
    if (policy != null) {
      return policy(uri, initial)
          ? null
          : 'The update download URL was rejected by the active policy.';
    }
    if (uri.scheme != 'https' || uri.userInfo.isNotEmpty || uri.hasFragment) {
      return 'The update download URL was not an approved HTTPS URL.';
    }
    final host = uri.host.toLowerCase();
    final allowed = switch (host) {
      'github.com' ||
      'release-assets.githubusercontent.com' ||
      'objects.githubusercontent.com' => true,
      _ when host.endsWith('.githubusercontent.com') => true,
      _ => _approvedDownloadHosts.contains(host),
    };
    if (!allowed) {
      return 'The update download left the approved release hosts.';
    }
    if (initial && host != 'github.com' && !_approvedDownloadHosts.contains(host)) {
      return 'The update download redirected outside the approved release '
          'hosts.';
    }
    return null;
  }

  void _validateDownloadUri(Uri uri, {required bool initial}) {
    final violation = _downloadViolation(uri, initial: initial);
    if (violation != null) {
      throw UpdateDownloadException(violation);
    }
  }

  /// Names this downloader publishes into the cache: the self-hosted `Gate-…`
  /// assets and the earlier `gate-v…` releases, complete or still `.part`.
  /// Anything else in the directory belongs to the user and stays untouched.
  bool _isManagedFile(File file) {
    final name = file.uri.pathSegments.last.toLowerCase();
    if (!name.startsWith('gate-') && !name.startsWith('gate-v')) return false;
    return name.endsWith('.msi') ||
        name.endsWith('.apk') ||
        name.endsWith('.zip') ||
        name.endsWith('.appimage') ||
        name.endsWith('.deb') ||
        name.endsWith('.rpm') ||
        name.endsWith('.part');
  }

  Future<void> _deleteIfPresent(File file) async {
    try {
      await file.delete();
    } on FileSystemException catch (error) {
      if (error.osError?.errorCode == 2 || !await file.exists()) return;
      rethrow;
    }
  }
}
