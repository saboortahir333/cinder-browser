#pragma once

// What the in-process DevTools bridge (Webview::CallDevToolsProtocol and
// Webview::SubscribeDevToolsProtocolEvent) will carry.
//
// Only Cinder's own Dart code can reach the plugin channel, never page script,
// so this is defence in depth: a bug or an injected call on the Dart side
// still cannot run script in a page (Runtime.evaluate and friends are absent),
// read page content, or touch anything beyond what the shields, site-data,
// memory and compatibility-renderer features need.
//
// Keep the lists exact (full method names, no prefixes) and add to them only
// together with the feature that needs the call.

#include <cstddef>
#include <string_view>

namespace util {

// Parameters Dart may send in one call. The largest legitimate payload is a
// Fetch.fulfillRequest carrying Cinder's own warning page.
constexpr size_t kMaxCdpParamsBytes = 1024 * 1024;

// Replies and events: screencast frames and screenshots are base64 images, so
// this is generous but bounded. Matches the websocket path this replaces.
constexpr size_t kMaxCdpMessageBytes = 32 * 1024 * 1024;

constexpr std::string_view kAllowedCdpMethods[] = {
    // Request filter
    "Target.setAutoAttach",
    "Fetch.enable",
    "Fetch.disable",
    "Fetch.continueRequest",
    "Fetch.failRequest",
    "Fetch.fulfillRequest",
    "Runtime.runIfWaitingForDebugger",
    "Page.getFrameTree",
    // Site data
    "Storage.clearDataForOrigin",
    "Network.getCookies",
    "Network.deleteCookies",
    // Clear browsing data (Ctrl+Shift+Delete): every cookie / the HTTP cache of
    // this profile. Neither call reads anything back.
    "Network.clearBrowserCookies",
    "Network.clearBrowserCache",
    // Memory probe
    "Performance.enable",
    "Performance.disable",
    "Performance.getMetrics",
    // Compatibility renderer
    "Page.startScreencast",
    "Page.stopScreencast",
    "Page.screencastFrameAck",
    "Page.getLayoutMetrics",
    "Page.captureScreenshot",
    "Input.dispatchMouseEvent",
    "Input.dispatchKeyEvent",
    "Input.insertText",
    // Docked DevTools: asked of the tab's own page (no id) for its target id.
    // Read-only; it reveals nothing the page's own session does not know.
    "Target.getTargetInfo",
    // Site information panel: the page's own connection security (certificate,
    // TLS version, mixed content). Read-only; enabling it makes the engine send
    // the current state, and disable followed by enable asks for it again.
    "Security.enable",
    "Security.disable",
};

constexpr std::string_view kAllowedCdpEvents[] = {
    "Fetch.requestPaused",
    "Target.attachedToTarget",
    "Target.detachedFromTarget",
    "Page.screencastFrame",
    "Security.visibleSecurityStateChanged",
};

namespace internal {

template <size_t N>
constexpr bool Contains(const std::string_view (&list)[N],
                        std::string_view name) {
  for (const auto& entry : list) {
    if (entry == name) {
      return true;
    }
  }
  return false;
}

}  // namespace internal

constexpr bool IsCdpMethodAllowed(std::string_view method) {
  return internal::Contains(kAllowedCdpMethods, method);
}

constexpr bool IsCdpEventAllowed(std::string_view event) {
  return internal::Contains(kAllowedCdpEvents, event);
}

// Compile-time spot checks: they fail the build, not a test run, if someone
// widens the lists in a way that matters.
static_assert(IsCdpMethodAllowed("Fetch.enable"));
static_assert(IsCdpEventAllowed("Fetch.requestPaused"));
static_assert(!IsCdpMethodAllowed("Runtime.evaluate"));
static_assert(!IsCdpMethodAllowed("Runtime.callFunctionOn"));
static_assert(!IsCdpMethodAllowed("Page.navigate"));
static_assert(!IsCdpMethodAllowed("Fetch"));
static_assert(!IsCdpMethodAllowed("Fetch.enable "));
static_assert(!IsCdpMethodAllowed(""));
static_assert(!IsCdpEventAllowed("Network.requestWillBeSent"));

}  // namespace util
