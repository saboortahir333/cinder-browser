import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:saboor_browser/src/rust/api/adblock_engine.dart';
import 'package:saboor_browser/src/rust/frb_generated.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(RustLib.init);

  test('Rust bridge matches filter rules', () async {
    await adblockLoad(lists: ['||ads.example.com^']);
    expect(
      adblockShouldBlock(
        url: 'https://ads.example.com/a.js',
        sourceUrl: 'https://site.test/',
        requestType: 'Script',
      ),
      isTrue,
    );
  });
}
