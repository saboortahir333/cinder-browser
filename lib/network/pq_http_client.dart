import 'package:http/http.dart' as http;

import 'native_https.dart';

/// A `package:http` client that sends everything through [SecureNetwork], so
/// libraries that accept an `http.Client` (Supabase sign-in, sync, storage) get
/// the post-quantum key exchange without changing their code.
///
/// What it deliberately does not do:
///  * follow redirects: a 3xx reply is returned as it is;
///  * stream: the whole response is read (and size-capped) before it is returned;
///  * send cookies, or headers the transport writes itself.
class PqHttpClient extends http.BaseClient {
  PqHttpClient({
    SecureNetwork? network,
    this.requirePostQuantum = false,
    this.timeout = const Duration(seconds: 30),
    this.maxResponseBytes = 32 * 1024 * 1024,
  }) : _network = network ?? SecureNetwork.instance;

  final SecureNetwork _network;

  /// When true, nothing is sent over a connection that is not post-quantum.
  final bool requirePostQuantum;
  final Duration timeout;
  final int maxResponseBytes;

  /// Headers the transport sets itself, or that Cinder never sends.
  static const Set<String> _dropped = {
    'host',
    'content-length',
    'connection',
    'transfer-encoding',
    'te',
    'upgrade',
    'expect',
    'accept-encoding',
    'keep-alive',
    'cookie',
    'proxy-authorization',
    'proxy-connection',
  };

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body = await request.finalize().toBytes();
    final headers = <(String, String)>[
      for (final e in request.headers.entries)
        if (!_dropped.contains(e.key.toLowerCase())) (e.key, e.value),
    ];
    final NativeHttpsResponse response;
    try {
      response = await _network.send(NativeHttpsRequest(
        url: request.url.toString(),
        method: request.method,
        headers: headers,
        body: body,
        timeout: timeout,
        maxResponseBytes: maxResponseBytes,
        // Servers that only speak TLS 1.2 stay reachable; they just cannot
        // use ML-KEM, and the connection record says so.
        tls13Only: false,
        requirePostQuantum: requirePostQuantum,
      ));
    } on NativeHttpsException catch (e) {
      // The message never contains request data.
      throw http.ClientException('${e.code.name}: ${e.message}', request.url);
    }

    final out = <String, String>{};
    for (final (n, v) in response.headers) {
      final key = n.toLowerCase();
      out[key] = out.containsKey(key) ? '${out[key]}, $v' : v;
    }
    final isRedirect = response.status >= 300 && response.status < 400 && out.containsKey('location');
    return http.StreamedResponse(
      http.ByteStream.fromBytes(response.body),
      response.status,
      contentLength: response.body.length,
      request: request,
      headers: out,
      isRedirect: isRedirect,
    );
  }
}
