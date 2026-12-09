import 'dart:convert';

import 'package:saboor_browser/extensions/web_store.dart' show WebStoreClient;
import 'package:saboor_browser/network/native_https.dart';
import 'package:saboor_browser/utils/app_info.dart';

class UpdateInfo {
  const UpdateInfo(this.version, this.pageUrl, this.notes);
  final String version;
  final String pageUrl;
  final String notes;
}

/// Looks for a newer Cinder release on GitHub. It only *tells* the user and
/// links to the release page: nothing is downloaded or run automatically, so a
/// compromised response can at worst show a link to this project's own
/// releases page (the URL is validated).
class UpdateService {
  /// [send] is how the request goes out; tests pass a fake. By default it is
  /// [SecureNetwork], whose TLS offers the post-quantum key exchange (ML-KEM).
  const UpdateService({Future<NativeHttpsResponse> Function(NativeHttpsRequest)? send})
      : _send = send;
  final Future<NativeHttpsResponse> Function(NativeHttpsRequest)? _send;

  static final Uri _api = Uri.parse(
    'https://api.github.com/repos/$kRepoOwner/$kRepoName/releases/latest',
  );

  static const int maxBodyBytes = 512 * 1024;

  /// Returns the newer release, or null when up to date / unreachable.
  Future<UpdateInfo?> check() async {
    try {
      final send = _send ?? SecureNetwork.instance.send;
      final res = await send(NativeHttpsRequest(
        url: _api.toString(),
        headers: const [
          ('Accept', 'application/vnd.github+json'),
          ('User-Agent', 'Cinder/$kAppVersion'),
        ],
        timeout: const Duration(seconds: 15),
        maxResponseBytes: maxBodyBytes,
        // GitHub's TLS 1.3 endpoint supports the hybrid key exchange. Older
        // servers stay reachable: the update note carries no secret.
        tls13Only: false,
      ));
      if (res.status != 200) return null;
      return parse(utf8.decode(res.body, allowMalformed: true));
    } catch (_) {
      return null;
    }
  }

  static UpdateInfo? parse(String body, {String current = kAppVersion}) {
    try {
      final j = jsonDecode(body);
      if (j is! Map) return null;
      if (j['draft'] == true || j['prerelease'] == true) return null;
      final tag = (j['tag_name'] as String? ?? '').replaceFirst(RegExp('^[vV]'), '');
      if (!RegExp(r'^\d{1,4}(\.\d{1,4}){0,3}$').hasMatch(tag)) return null;
      if (WebStoreClient.compareVersions(tag, current) <= 0) return null;
      final url = j['html_url'] as String? ?? '';
      if (!url.startsWith('https://github.com/$kRepoOwner/$kRepoName/releases/')) {
        return null;
      }
      var notes = (j['body'] as String? ?? '').trim();
      if (notes.length > 600) notes = '${notes.substring(0, 600)}…';
      return UpdateInfo(tag, url, notes);
    } catch (_) {
      return null;
    }
  }
}
