#ifndef RUNNER_USER_VERIFIER_H_
#define RUNNER_USER_VERIFIER_H_

#include <windows.h>

#include <functional>
#include <string>

// What came of a verification request. These strings are the contract with
// lib/security/user_verifier.dart:
//   "verified"      the person proved who they are (Windows Hello, PIN, ...)
//   "denied"        they closed the prompt, ran out of tries, the device was
//                   busy, or the prompt could not be shown at all
//   "notConfigured" this PC has no Windows Hello / PIN set up (or policy
//                   turns it off), so there is nothing to ask
// (The caller itself answers "busy" while an earlier prompt is still open.)
using VerifyCallback = std::function<void(const std::string& outcome)>;

// Shows the system's own Windows Hello prompt (UserConsentVerifier), parented
// to |owner|. The PIN, fingerprint or face never reach this process: Windows
// only reports the verdict.
//
// |done| is called exactly once, on an arbitrary thread (or before this call
// returns, when the prompt cannot be shown). Callers must hand the result
// back to their UI thread themselves.
void RequestUserVerification(HWND owner, const std::wstring& reason,
                             VerifyCallback done);

#endif  // RUNNER_USER_VERIFIER_H_
