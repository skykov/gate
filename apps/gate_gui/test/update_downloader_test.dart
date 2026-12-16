import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gate/models/app_models.dart';
import 'package:gate/services/engine_client.dart';
import 'package:gate/services/update_downloader.dart';

class _CacheEngine implements EngineClient {
  @override
  Future<NetworkQualitySnapshot?> getNetworkQuality() async => null;

  @override
  Future<EngineCapabilities?> getCapabilities() async => null;
  _CacheEngine(this.path);

  final String path;

  @override
  Future<String> getUpdateCacheDirectory() async => path;

  @override
  void dispose() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

UpdatePackage _package(Uri uri, int size) => UpdatePackage(
  name: 'gate-v0.4.1-android-arm64-v8a.apk',
  downloadUrl: uri.toString(),
  size: size,
  sha256: List<String>.filled(32, 'a5').join(),
  platform: 'android',
  variant: 'arm64-v8a',
);

class _ClosingClient implements HttpClient {
  final HttpClient inner = HttpClient();
  int closes = 0;
  @override
  set connectionTimeout(Duration? value) => inner.connectionTimeout = value;
  @override
  Future<HttpClientRequest> getUrl(Uri uri) => inner.getUrl(uri);
  @override
  void close({bool force = false}) {
    closes++;
    inner.close(force: force);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FailingSink implements IOSink {
  @override
  void add(List<int> bytes) {}
  @override
  Future<void> flush() async => throw StateError('primary flush failure');
  @override
  Future<void> close() async => throw StateError('secondary close failure');
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Directory root;
  late HttpServer server;
  late UpdateDownloader downloader;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('gate-update-test-');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    downloader = UpdateDownloader(
      _CacheEngine(root.path),
      uriPolicy: (uri, initial) =>
          uri.host == InternetAddress.loopbackIPv4.address,
    );
  });

  tearDown(() async {
    await server.close(force: true);
    await root.delete(recursive: true);
  });

  test(
    'sink failure still closes and detaches the client and preserves the primary error',
    () async {
      server.listen((request) async {
        request.response.contentLength = 1;
        request.response.add([1]);
        await request.response.close();
      });
      final client = _ClosingClient();
      final cancellation = UpdateDownloadCancellation();
      final faulty = UpdateDownloader(
        _CacheEngine(root.path),
        clientFactory: () => client,
        sinkFactory: (_) => _FailingSink(),
        uriPolicy: (uri, _) => uri.host == '127.0.0.1',
      );
      await expectLater(
        faulty.download(
          _package(Uri.parse('http://127.0.0.1:${server.port}/asset'), 1),
          onProgress: (_, _) {},
          cancellation: cancellation,
        ),
        throwsA(
          isA<UpdateDownloadException>().having(
            (e) => e.message,
            'primary error',
            contains('primary flush failure'),
          ),
        ),
      );
      expect(client.closes, 1);
      cancellation.cancel();
      expect(client.closes, 1);
      expect(await root.list().toList(), isEmpty);
    },
  );

  test(
    'streams determinate progress and atomically publishes the package',
    () async {
      final bytes = List<int>.generate(8192, (index) => index & 0xff);
      server.listen((request) async {
        request.response.contentLength = bytes.length;
        request.response.add(bytes.sublist(0, 4096));
        request.response.add(bytes.sublist(4096));
        await request.response.close();
      });
      final progress = <int>[];
      final partialPath = await downloader.download(
        _package(
          Uri.parse('http://127.0.0.1:${server.port}/asset'),
          bytes.length,
        ),
        cancellation: UpdateDownloadCancellation(),
        onProgress: (downloaded, total) => progress.add(downloaded),
      );

      expect(partialPath, endsWith('.part'));
      expect(await File(partialPath).readAsBytes(), bytes);
      final destinationPath = partialPath.substring(0, partialPath.length - 5);
      expect(await File(destinationPath).exists(), isFalse);
      final path = await downloader.publish(
        partialPath,
        _package(
          Uri.parse('http://127.0.0.1:${server.port}/asset'),
          bytes.length,
        ),
      );
      expect(await File(path).readAsBytes(), bytes);
      expect(progress.first, 0);
      expect(progress.last, bytes.length);
      expect(await File(partialPath).exists(), isFalse);
    },
  );

  test('size mismatch fails closed and deletes the partial file', () async {
    server.listen((request) async {
      request.response.contentLength = 3;
      request.response.add(<int>[1, 2, 3]);
      await request.response.close();
    });
    final package = _package(
      Uri.parse('http://127.0.0.1:${server.port}/asset'),
      4,
    );

    await expectLater(
      downloader.download(
        package,
        cancellation: UpdateDownloadCancellation(),
        onProgress: (_, _) {},
      ),
      throwsA(isA<UpdateDownloadException>()),
    );
    expect(await File('${root.path}/${package.name}').exists(), isFalse);
    expect(await File('${root.path}/${package.name}.part').exists(), isFalse);
  });

  test(
    'cancellation closes the transfer and removes the partial file',
    () async {
      final firstChunkSent = Completer<void>();
      server.listen((request) async {
        request.response.contentLength = 64 * 1024;
        request.response.add(List<int>.filled(1024, 7));
        await request.response.flush();
        firstChunkSent.complete();
        await Future<void>.delayed(const Duration(seconds: 2));
        request.response.add(List<int>.filled(63 * 1024, 8));
        await request.response.close();
      });
      final cancellation = UpdateDownloadCancellation();
      final package = _package(
        Uri.parse('http://127.0.0.1:${server.port}/asset'),
        64 * 1024,
      );
      final future = downloader.download(
        package,
        cancellation: cancellation,
        onProgress: (_, _) {},
      );
      await firstChunkSent.future;
      cancellation.cancel();

      await expectLater(future, throwsA(isA<UpdateDownloadCancelled>()));
      expect(await File('${root.path}/${package.name}.part').exists(), isFalse);
    },
  );

  test('redirect response bodies time out and remove partial files', () async {
    final releaseResponse = Completer<void>();
    server.listen((request) async {
      request.response.statusCode = HttpStatus.found;
      request.response.headers.set(HttpHeaders.locationHeader, '/asset');
      request.response.write('redirect body never completes');
      await request.response.flush();
      try {
        await releaseResponse.future;
        await request.response.close();
      } on Object {
        // The downloader force-closes the timed-out connection.
      }
    });
    final timeoutDownloader = UpdateDownloader(
      _CacheEngine(root.path),
      responseTimeout: const Duration(milliseconds: 100),
      uriPolicy: (uri, initial) =>
          uri.host == InternetAddress.loopbackIPv4.address,
    );
    final package = _package(
      Uri.parse('http://127.0.0.1:${server.port}/redirect'),
      1,
    );

    try {
      await expectLater(
        timeoutDownloader.download(
          package,
          cancellation: UpdateDownloadCancellation(),
          onProgress: (_, _) {},
        ),
        throwsA(isA<UpdateDownloadException>()),
      );
    } finally {
      if (!releaseResponse.isCompleted) releaseResponse.complete();
    }
    expect(await File('${root.path}/${package.name}.part').exists(), isFalse);
  });

  test('stale managed packages are deleted after seven days', () async {
    final stale = File('${root.path}/gate-v0.2.1-android-arm64-v8a.apk');
    final recent = File('${root.path}/gate-v0.2.2-android-arm64-v8a.apk');
    await stale.writeAsBytes(<int>[1]);
    await recent.writeAsBytes(<int>[2]);
    await stale.setLastModified(
      DateTime.now().subtract(const Duration(days: 8)),
    );

    await downloader.cleanupStale();

    expect(await stale.exists(), isFalse);
    expect(await recent.exists(), isTrue);
  });

  test('the cache sweep covers the self-hosted archive names', () async {
    final staleArchive = File('${root.path}/Gate-1.0.0-windows-x64.zip');
    final stalePartial = File('${root.path}/Gate-1.0.0-windows-x64.zip.part');
    final recentPartial = File('${root.path}/Gate-1.0.4-windows-x64.zip.part');
    final foreign = File('${root.path}/notes.txt');
    for (final file in <File>[
      staleArchive,
      stalePartial,
      recentPartial,
      foreign,
    ]) {
      await file.writeAsBytes(<int>[1]);
    }
    await staleArchive.setLastModified(
      DateTime.now().subtract(const Duration(days: 8)),
    );
    await stalePartial.setLastModified(
      DateTime.now().subtract(const Duration(days: 8)),
    );
    await foreign.setLastModified(
      DateTime.now().subtract(const Duration(days: 8)),
    );

    await downloader.cleanupStale();

    expect(await staleArchive.exists(), isFalse);
    expect(await stalePartial.exists(), isFalse);
    expect(await recentPartial.exists(), isTrue);
    expect(await foreign.exists(), isTrue);
  });

  test(
    'production policy rejects packages outside the exact repository path',
    () async {
      final productionDownloader = UpdateDownloader(_CacheEngine(root.path));
      final package = UpdatePackage(
        name: 'gate-v0.4.1-android-arm64-v8a.apk',
        downloadUrl:
            'https://attacker.invalid/releases/download/v0.4.1/gate-v0.4.1-android-arm64-v8a.apk',
        size: 1,
        sha256: List<String>.filled(32, 'a5').join(),
        platform: 'android',
        variant: 'arm64-v8a',
      );

      await expectLater(
        productionDownloader.download(
          package,
          cancellation: UpdateDownloadCancellation(),
          onProgress: (_, _) {},
        ),
        throwsA(isA<UpdateDownloadException>()),
      );
    },
  );

  test('windows portable archive is accepted as an update package', () async {
    final bytes = List<int>.generate(64, (index) => index);
    server.listen((request) async {
      request.response.contentLength = bytes.length;
      request.response.add(bytes);
      await request.response.close();
    });
    final package = UpdatePackage(
      name: 'gate-1.0.2-windows-x64.zip',
      downloadUrl: 'http://127.0.0.1:${server.port}/gate-1.0.2-windows-x64.zip',
      size: bytes.length,
      sha256: List<String>.filled(32, 'a5').join(),
      platform: 'windows',
      variant: 'x64-v2',
    );

    final partialPath = await downloader.download(
      package,
      cancellation: UpdateDownloadCancellation(),
      onProgress: (_, _) {},
    );

    expect(partialPath, endsWith('gate-1.0.2-windows-x64.zip.part'));
    expect(await File(partialPath).readAsBytes(), bytes);
  });

  test('production policy accepts the self-hosted release layout only', () async {
    final productionDownloader = UpdateDownloader(_CacheEngine(root.path));
    UpdatePackage packageNamed(String downloadUrl) => UpdatePackage(
      name: 'gate-1.0.2-windows-x64.zip',
      downloadUrl: downloadUrl,
      size: 1,
      sha256: List<String>.filled(32, 'a5').join(),
      platform: 'windows',
      variant: 'x64-v2',
    );

    // The URL must end in exactly the declared package name.
    await expectLater(
      productionDownloader.download(
        packageNamed(
          'https://dl.903333.xyz/files/gate-1.0.2-windows-arm64.zip',
        ),
        cancellation: UpdateDownloadCancellation(),
        onProgress: (_, _) {},
      ),
      throwsA(
        isA<UpdateDownloadException>().having(
          (error) => error.message,
          'message',
          contains('exact release asset'),
        ),
      ),
    );
    // Any other host stays rejected even with the right file name.
    await expectLater(
      productionDownloader.download(
        packageNamed(
          'https://attacker.invalid/files/gate-1.0.2-windows-x64.zip',
        ),
        cancellation: UpdateDownloadCancellation(),
        onProgress: (_, _) {},
      ),
      throwsA(isA<UpdateDownloadException>()),
    );
  });

  test('the mirror the release actually uses is an accepted asset', () {
    final downloader = UpdateDownloader(_CacheEngine(root.path));
    UpdatePackage packageNamed(String downloadUrl) => UpdatePackage(
      name: 'Gate-1.0.12-windows-x64.zip',
      downloadUrl: downloadUrl,
      size: 1,
      sha256: List<String>.filled(32, 'a5').join(),
      platform: 'windows',
      variant: 'x64-v2',
    );

    // The exact shape `latest.json` publishes today. It only ever fails later,
    // at the network, so acceptance is what keeps the download reachable.
    expect(
      downloader.acceptsAsset(
        packageNamed(
          'https://github.com/skykov/gate-dist/releases/download/'
          'v1.0.12/Gate-1.0.12-windows-x64.zip',
        ),
      ),
      isTrue,
    );
    // A mirror that renames the asset is not the published package.
    expect(
      downloader.acceptsAsset(
        packageNamed(
          'https://github.com/skykov/gate-dist/releases/download/'
          'v1.0.12/Gate-1.0.12-windows-arm64.zip',
        ),
      ),
      isFalse,
    );
    // The self-hosted origin still works as the fallback.
    expect(
      downloader.acceptsAsset(
        packageNamed('https://dl.903333.xyz/files/Gate-1.0.12-windows-x64.zip'),
      ),
      isTrue,
    );
  });

  test('a manifest URL on the release mirror is followed by the origin', () {
    final downloader = UpdateDownloader(_CacheEngine(root.path));
    final package = UpdatePackage(
      name: 'Gate-1.0.36-windows-x64.zip',
      downloadUrl:
          'https://github.com/skykov/gate-dist/releases/download/'
          'v1.0.36/Gate-1.0.36-windows-x64.zip',
      size: 1,
      sha256: List<String>.filled(32, 'a5').join(),
      platform: 'windows',
      variant: 'x64-v2',
    );

    final candidates = downloader.downloadCandidates(package);
    expect(candidates, hasLength(2));
    expect(candidates.first.toString(), package.downloadUrl);
    expect(
      candidates.last.toString(),
      'https://dl.903333.xyz/files/Gate-1.0.36-windows-x64.zip',
    );

    // A manifest that already names the origin needs no second candidate.
    final direct = UpdatePackage(
      name: package.name,
      downloadUrl: candidates.last.toString(),
      size: 1,
      sha256: package.sha256,
      platform: 'windows',
      variant: 'x64-v2',
    );
    expect(downloader.downloadCandidates(direct), hasLength(1));
  });

  test('a refused mirror answers from the self-hosted fallback', () async {
    final mirror = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    mirror.listen((request) async {
      request.response.statusCode = HttpStatus.serviceUnavailable;
      await request.response.close();
    });
    final origin = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final requested = <String>[];
    final bytes = List<int>.filled(64, 9);
    origin.listen((request) async {
      requested.add(request.uri.path);
      request.response.contentLength = bytes.length;
      request.response.add(bytes);
      await request.response.close();
    });
    try {
      final package = UpdatePackage(
        name: 'gate-1.0.2-android-arm64-v8a.apk',
        downloadUrl: 'http://127.0.0.1:${mirror.port}/asset',
        size: bytes.length,
        sha256: List<String>.filled(32, 'a5').join(),
        platform: 'android',
        variant: 'arm64-v8a',
      );
      final tool = UpdateDownloader(
        _CacheEngine(root.path),
        uriPolicy: (uri, _) => uri.host == '127.0.0.1',
        selfHostedBase: Uri.parse('http://127.0.0.1:${origin.port}/files/'),
      );

      final path = await tool.download(
        package,
        cancellation: UpdateDownloadCancellation(),
        onProgress: (_, _) {},
      );

      expect(requested, ['/files/${package.name}']);
      expect(path, endsWith('${package.name}.part'));
      expect(await File(path).readAsBytes(), bytes);
    } finally {
      await mirror.close(force: true);
      await origin.close(force: true);
    }
  });

  test('when both candidates fail the first failure is reported', () async {
    final mirror = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    mirror.listen((request) async {
      request.response.statusCode = HttpStatus.serviceUnavailable;
      await request.response.close();
    });
    final origin = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    origin.listen((request) async {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
    });
    try {
      final package = UpdatePackage(
        name: 'gate-1.0.2-android-arm64-v8a.apk',
        downloadUrl: 'http://127.0.0.1:${mirror.port}/asset',
        size: 4,
        sha256: List<String>.filled(32, 'a5').join(),
        platform: 'android',
        variant: 'arm64-v8a',
      );
      final tool = UpdateDownloader(
        _CacheEngine(root.path),
        uriPolicy: (uri, _) => uri.host == '127.0.0.1',
        selfHostedBase: Uri.parse('http://127.0.0.1:${origin.port}/files/'),
      );

      await expectLater(
        tool.download(
          package,
          cancellation: UpdateDownloadCancellation(),
          onProgress: (_, _) {},
        ),
        throwsA(
          isA<UpdateDownloadException>().having(
            (error) => error.code,
            'code',
            'http_503',
          ),
        ),
      );
      expect(await root.list().toList(), isEmpty);
    } finally {
      await mirror.close(force: true);
      await origin.close(force: true);
    }
  });
}
