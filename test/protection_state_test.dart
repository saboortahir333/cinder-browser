import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/security/protection_state.dart';

void main() {
  ProtectionState s({bool trackers = true, bool site = true, bool up = true}) =>
      protectionState(trackersEnabled: trackers, siteEnabled: site, filterConnected: up);

  test('active only when switched on everywhere and the filter is attached', () {
    expect(s(), ProtectionState.active);
  });

  test('a detached filter is never reported as protection', () {
    expect(s(up: false), ProtectionState.unavailable);
  });

  test('what the user switched off is reported as off, not as unavailable', () {
    expect(s(site: false), ProtectionState.siteOff);
    expect(s(site: false, up: false), ProtectionState.siteOff);
    expect(s(trackers: false), ProtectionState.globalOff);
    expect(s(trackers: false, site: false, up: false), ProtectionState.globalOff);
  });

  test('filter retries back off 2s, 4s, 8s, 16s, then every 30s', () {
    expect([for (var i = 0; i < 7; i++) filterRetryDelay(i).inSeconds], [2, 4, 8, 16, 30, 30, 30]);
    expect(filterRetryDelay(-3).inSeconds, 2);
  });
}
