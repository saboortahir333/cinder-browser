// C++/WinRT still reaches for <experimental/coroutine> under /std:c++17, which
// the MSVC STL now refuses unless told it is expected. Nothing here uses
// coroutines.
#ifndef _SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS
#define _SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS
#endif

#include "user_verifier.h"

#include <winrt/base.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Security.Credentials.UI.h>

#include <userconsentverifierinterop.h>

#include <utility>

namespace {

// (A bare "AsyncStatus" is ambiguous with the ABI enum of <asyncinfo.h>.)
using WinAsyncStatus = winrt::Windows::Foundation::AsyncStatus;
using winrt::Windows::Foundation::IAsyncOperation;
using winrt::Windows::Security::Credentials::UI::UserConsentVerificationResult;
using winrt::Windows::Security::Credentials::UI::UserConsentVerifier;

const char* OutcomeFor(UserConsentVerificationResult result) {
  switch (result) {
    case UserConsentVerificationResult::Verified:
      return "verified";
    case UserConsentVerificationResult::DeviceNotPresent:
    case UserConsentVerificationResult::NotConfiguredForUser:
    case UserConsentVerificationResult::DisabledByPolicy:
      return "notConfigured";
    case UserConsentVerificationResult::DeviceBusy:
    case UserConsentVerificationResult::RetriesExhausted:
    case UserConsentVerificationResult::Canceled:
    default:
      return "denied";
  }
}

}  // namespace

void RequestUserVerification(HWND owner, const std::wstring& reason,
                             VerifyCallback done) {
  // Once the completion handler is attached it owns |done|; before that, this
  // function must report the failure itself. Never both.
  bool attached = false;
  try {
    const winrt::hstring message{reason};
    auto interop =
        winrt::get_activation_factory<UserConsentVerifier,
                                      IUserConsentVerifierInterop>();
    IAsyncOperation<UserConsentVerificationResult> operation{nullptr};
    winrt::check_hresult(interop->RequestVerificationForWindowAsync(
        owner, static_cast<HSTRING>(winrt::get_abi(message)),
        winrt::guid_of<IAsyncOperation<UserConsentVerificationResult>>(),
        winrt::put_abi(operation)));

    attached = true;
    operation.Completed(
        [done = std::move(done)](
            IAsyncOperation<UserConsentVerificationResult> const& sender,
            WinAsyncStatus status) {
          std::string outcome = "denied";
          if (status == WinAsyncStatus::Completed) {
            try {
              outcome = OutcomeFor(sender.GetResults());
            } catch (...) {
              outcome = "denied";
            }
          }
          done(outcome);
        });
  } catch (...) {
    // Windows Hello could not be asked at all. Refuse: a check that cannot run
    // is not a check that passed.
    if (!attached) done("denied");
  }
}
