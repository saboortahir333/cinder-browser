import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';

/// Cinder's own network requests (sign-in and sync, update check, filter
/// lists) go through the Rust TLS client in `rust/src/secure_http`, which
/// offers the hybrid post-quantum key exchange X25519MLKEM768 (ML-KEM,
/// FIPS 203) first. Dart's own TLS offers only X25519 / P-256 / P-384, which a
/// future quantum computer could break for traffic recorded today.
///
/// This file is the Dart side: request / response types, the byte format used
/// across the native boundary, and the transports.

/// Why a request failed. The numbers match `ErrorCode` in the Rust client.
enum NativeErrorCode {
  /// The native library could not be loaded (not an error of the request).
  unavailable(0),
  invalidRequest(1),
  dns(2),
  blockedAddress(3),
  connect(4),
  timeout(5),
  tls(6),
  certificateInvalid(7),
  postQuantumRequired(8),
  protocol(9),
  tooLarge(10),
  internal(11);

  const NativeErrorCode(this.value);
  final int value;

  static NativeErrorCode fromValue(int v) => NativeErrorCode.values.firstWhere(
        (c) => c.value == v,
        orElse: () => NativeErrorCode.internal,
      );
}

class NativeHttpsException implements Exception {
  const NativeHttpsException(this.code, this.message);
  final NativeErrorCode code;
  final String message;

  @override
  String toString() => 'NativeHttpsException(${code.name}): $message';
}

class NativeHttpsRequest {
  NativeHttpsRequest({
    required this.url,
    this.method = 'GET',
    this.headers = const [],
    Uint8List? body,
    this.timeout = const Duration(seconds: 30),
    this.maxResponseBytes = 8 * 1024 * 1024,
    this.tls13Only = true,
    this.requirePostQuantum = false,
  }) : body = body ?? Uint8List(0);

  final String url;
  final String method;
  final List<(String, String)> headers;
  final Uint8List body;
  final Duration timeout;
  final int maxResponseBytes;

  /// Post-quantum key exchange exists only in TLS 1.3, so TLS 1.2 is refused
  /// unless a caller has to reach an old server.
  final bool tls13Only;

  /// Send nothing unless the key exchange is a post-quantum hybrid.
  final bool requirePostQuantum;

  Uri get uri => Uri.parse(url);
}

class NativeHttpsResponse {
  const NativeHttpsResponse({
    required this.status,
    required this.headers,
    required this.body,
    required this.tlsVersion,
    required this.keyExchange,
    required this.postQuantum,
  });

  final int status;
  final List<(String, String)> headers;
  final Uint8List body;
  final String tlsVersion;

  /// For example `X25519MLKEM768` or `X25519`.
  final String keyExchange;
  final bool postQuantum;

  /// All values of a header (case-insensitive), joined with ", ".
  String? header(String name) {
    final lower = name.toLowerCase();
    final values = [
      for (final (n, v) in headers)
        if (n.toLowerCase() == lower) v,
    ];
    return values.isEmpty ? null : values.join(', ');
  }
}

/// The JSON head sent to the native side.
Uint8List encodeRequestHead(NativeHttpsRequest r) {
  return Uint8List.fromList(utf8.encode(jsonEncode({
    'method': r.method,
    'url': r.url,
    'headers': [
      for (final (n, v) in r.headers) [n, v],
    ],
    'timeoutMs': r.timeout.inMilliseconds,
    'maxResponseBytes': r.maxResponseBytes,
    'tls13Only': r.tls13Only,
    'requirePostQuantum': r.requirePostQuantum,
  })));
}

/// Reads the native reply: 4 bytes (big-endian) meta length, the JSON meta,
/// then the body. Throws [NativeHttpsException] for a failure reply and for
/// any reply that is not well formed.
NativeHttpsResponse decodeEnvelope(Uint8List buf) {
  const bad = NativeHttpsException(NativeErrorCode.internal, 'malformed native reply');
  if (buf.length < 4) throw bad;
  final metaLen = ByteData.sublistView(buf, 0, 4).getUint32(0, Endian.big);
  if (metaLen > buf.length - 4) throw bad;
  final Object? meta;
  try {
    meta = jsonDecode(utf8.decode(Uint8List.sublistView(buf, 4, 4 + metaLen)));
  } catch (_) {
    throw bad;
  }
  if (meta is! Map) throw bad;
  if (meta['ok'] != true) {
    final code = meta['code'];
    final message = meta['message'];
    throw NativeHttpsException(
      NativeErrorCode.fromValue(code is int ? code : 11),
      message is String ? message : 'request failed',
    );
  }
  final status = meta['status'];
  final tls = meta['tls'];
  final rawHeaders = meta['headers'];
  if (status is! int || tls is! Map || rawHeaders is! List) throw bad;
  final headers = <(String, String)>[];
  for (final h in rawHeaders) {
    if (h is! List || h.length != 2 || h[0] is! String || h[1] is! String) throw bad;
    headers.add((h[0] as String, h[1] as String));
  }
  final version = tls['version'];
  final kx = tls['keyExchange'];
  final pq = tls['postQuantum'];
  if (version is! String || kx is! String || pq is! bool) throw bad;
  return NativeHttpsResponse(
    status: status,
    headers: headers,
    body: Uint8List.sublistView(buf, 4 + metaLen),
    tlsVersion: version,
    keyExchange: kx,
    postQuantum: pq,
  );
}

abstract class NativeTransport {
  Future<NativeHttpsResponse> send(NativeHttpsRequest request);
}

typedef _RequestC = Pointer<Uint8> Function(
    Pointer<Uint8>, Size, Pointer<Uint8>, Size, Pointer<Size>);
typedef _RequestDart = Pointer<Uint8> Function(
    Pointer<Uint8>, int, Pointer<Uint8>, int, Pointer<Size>);
typedef _FreeC = Void Function(Pointer<Uint8>, Size);
typedef _FreeDart = void Function(Pointer<Uint8>, int);

/// Calls the Rust client in the library that is already loaded for
/// flutter_rust_bridge. The call blocks until the response is in, so it runs in
/// a short-lived isolate and never blocks the UI.
class FfiTransport implements NativeTransport {
  FfiTransport({String? libraryPath}) : libraryPath = libraryPath ?? defaultLibraryName();

  final String libraryPath;

  static String defaultLibraryName() {
    if (Platform.isWindows) return 'rust_lib_saboor_browser.dll';
    if (Platform.isMacOS) return 'librust_lib_saboor_browser.dylib';
    return 'librust_lib_saboor_browser.so';
  }

  @override
  Future<NativeHttpsResponse> send(NativeHttpsRequest request) async {
    final head = encodeRequestHead(request);
    final body = request.body;
    final path = libraryPath;
    final reply = await Isolate.run(() => _callNative(path, head, body));
    if (reply == null) {
      throw const NativeHttpsException(
        NativeErrorCode.unavailable,
        'the native network library is not available',
      );
    }
    return decodeEnvelope(reply);
  }
}

/// Runs in the helper isolate. Returns null when the library or its functions
/// cannot be found.
Uint8List? _callNative(String path, Uint8List head, Uint8List body) {
  final _RequestDart request;
  final _FreeDart release;
  try {
    final lib = DynamicLibrary.open(path);
    request = lib.lookupFunction<_RequestC, _RequestDart>('cinder_https_request');
    release = lib.lookupFunction<_FreeC, _FreeDart>('cinder_https_free');
  } catch (_) {
    return null;
  }
  final headPtr = malloc<Uint8>(head.length);
  final Pointer<Uint8> bodyPtr = body.isEmpty ? nullptr : malloc<Uint8>(body.length);
  final outLen = malloc<Size>();
  try {
    headPtr.asTypedList(head.length).setAll(0, head);
    if (body.isNotEmpty) bodyPtr.asTypedList(body.length).setAll(0, body);
    final out = request(headPtr, head.length, bodyPtr, body.length, outLen);
    if (out == nullptr) {
      throw const NativeHttpsException(NativeErrorCode.internal, 'no reply from the native client');
    }
    final n = outLen.value;
    final copy = Uint8List.fromList(out.asTypedList(n));
    release(out, n);
    return copy;
  } finally {
    malloc.free(headPtr);
    if (body.isNotEmpty) malloc.free(bodyPtr);
    malloc.free(outLen);
  }
}

/// The system TLS of Dart. It does **not** offer ML-KEM; it exists only so the
/// app keeps working if the native library is missing, and says so in its
/// result (`postQuantum` false).
class DartIoTransport implements NativeTransport {
  /// [allowHttp] is for the few fetches that are allowed to be plain `http`
  /// (a favicon of an `http` page, a page on the user's own machine). There is
  /// no TLS on those, so there is no key exchange to protect; it is off by
  /// default.
  const DartIoTransport({this.allowHttp = false});

  final bool allowHttp;

  @override
  Future<NativeHttpsResponse> send(NativeHttpsRequest r) async {
    final uri = Uri.tryParse(r.url);
    final schemeOk = uri != null && (uri.scheme == 'https' || (allowHttp && uri.scheme == 'http'));
    if (uri == null || !schemeOk || uri.host.isEmpty || uri.userInfo.isNotEmpty) {
      throw const NativeHttpsException(NativeErrorCode.invalidRequest, 'only https addresses are allowed');
    }
    if (r.requirePostQuantum) {
      throw const NativeHttpsException(
        NativeErrorCode.postQuantumRequired,
        'post-quantum key exchange is not available in the fallback client',
      );
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..autoUncompress = false;
    try {
      return await _run(client, uri, r).timeout(r.timeout);
    } on TimeoutException {
      throw const NativeHttpsException(NativeErrorCode.timeout, 'timed out');
    } on HandshakeException catch (e) {
      throw NativeHttpsException(NativeErrorCode.certificateInvalid, e.message);
    } on NativeHttpsException {
      rethrow;
    } catch (_) {
      throw const NativeHttpsException(NativeErrorCode.connect, 'could not connect');
    } finally {
      client.close(force: true);
    }
  }

  Future<NativeHttpsResponse> _run(HttpClient client, Uri uri, NativeHttpsRequest r) async {
    final req = await client.openUrl(r.method, uri);
    req.followRedirects = false;
    for (final (n, v) in r.headers) {
      req.headers.set(n, v);
    }
    if (r.body.isNotEmpty) req.add(r.body);
    final res = await req.close();
    final builder = BytesBuilder(copy: false);
    await for (final chunk in res) {
      builder.add(chunk);
      if (builder.length > r.maxResponseBytes) {
        throw const NativeHttpsException(NativeErrorCode.tooLarge, 'response too large');
      }
    }
    final headers = <(String, String)>[];
    res.headers.forEach((name, values) {
      for (final v in values) {
        headers.add((name, v));
      }
    });
    return NativeHttpsResponse(
      status: res.statusCode,
      headers: headers,
      body: builder.takeBytes(),
      tlsVersion: 'unknown',
      keyExchange: 'system TLS (no post-quantum)',
      postQuantum: false,
    );
  }
}

/// Uses [primary]; falls back to [fallback] **only** when the native library is
/// missing. Certificate errors, blocked addresses and every other failure are
/// never retried over the weaker client.
class FallbackTransport implements NativeTransport {
  const FallbackTransport(this.primary, this.fallback);
  final NativeTransport primary;
  final NativeTransport fallback;

  @override
  Future<NativeHttpsResponse> send(NativeHttpsRequest request) async {
    try {
      return await primary.send(request);
    } on NativeHttpsException catch (e) {
      if (e.code != NativeErrorCode.unavailable) rethrow;
      return fallback.send(request);
    }
  }
}

/// What a host last negotiated: for diagnostics and for showing the user which
/// of Cinder's own connections are post-quantum.
class TlsObservation {
  const TlsObservation(this.tlsVersion, this.keyExchange, this.postQuantum);
  final String tlsVersion;
  final String keyExchange;
  final bool postQuantum;
}

/// The one place Cinder's own requests go through.
class SecureNetwork {
  SecureNetwork._();
  static final SecureNetwork instance = SecureNetwork._();

  static const int _maxHosts = 64;

  NativeTransport _transport = const FallbackTransport(
    _LazyFfi(),
    DartIoTransport(),
  );
  final Map<String, TlsObservation> _seen = {};

  @visibleForTesting
  void useTransport(NativeTransport t) => _transport = t;

  @visibleForTesting
  void reset() {
    _transport = const FallbackTransport(_LazyFfi(), DartIoTransport());
    _seen.clear();
  }

  Future<NativeHttpsResponse> send(NativeHttpsRequest request) async {
    final response = await _transport.send(request);
    final host = request.uri.host.toLowerCase();
    if (_seen.length >= _maxHosts && !_seen.containsKey(host)) {
      _seen.remove(_seen.keys.first);
    }
    _seen[host] = TlsObservation(response.tlsVersion, response.keyExchange, response.postQuantum);
    return response;
  }

  TlsObservation? lastObservation(String host) => _seen[host.toLowerCase()];

  /// Hosts seen so far, oldest first.
  Map<String, TlsObservation> get observations => Map.unmodifiable(_seen);
}

class _LazyFfi implements NativeTransport {
  const _LazyFfi();
  static final FfiTransport _ffi = FfiTransport();

  @override
  Future<NativeHttpsResponse> send(NativeHttpsRequest request) => _ffi.send(request);
}
