import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Copies a secret (a password) to the system clipboard and takes it back.
///
/// On Windows the text is placed on the clipboard together with the markers
/// that tell the system not to keep it:
///
///  * `ExcludeClipboardContentFromMonitorProcessing` and
///    `Clipboard Viewer Ignore` (clipboard managers and viewers skip it),
///  * `CanIncludeInClipboardHistory` = 0 (no entry in Win+V history),
///  * `CanUploadToCloudClipboard` = 0 (never synced to other devices).
///
/// It is removed again after [clearAfter], but only if nothing else has been
/// copied in the meantime: the clipboard *sequence number* is compared, so the
/// secret is never read back and a newer copy by the user is never destroyed.
/// It is also removed when the app exits (see [clearNow]).
abstract class SecretClipboard {
  /// The best implementation for this platform.
  factory SecretClipboard({Duration clearAfter = defaultClearAfter}) {
    if (Platform.isWindows) {
      return WindowsSecretClipboard(clearAfter: clearAfter);
    }
    return FlutterSecretClipboard(clearAfter: clearAfter);
  }

  static const Duration defaultClearAfter = Duration(seconds: 30);

  /// Puts [secret] on the clipboard and schedules its removal. Returns false
  /// when the clipboard could not be written.
  Future<bool> copy(String secret);

  /// Removes the secret now if it is still what the clipboard holds.
  Future<void> clearNow();

  void dispose();
}

/// Fallback for platforms without the Windows clipboard markers. It cannot
/// tell whether the clipboard changed without reading it, so it reads the text
/// back and clears only when it still equals the secret.
class FlutterSecretClipboard implements SecretClipboard {
  FlutterSecretClipboard({this.clearAfter = SecretClipboard.defaultClearAfter});

  final Duration clearAfter;
  String? _secret;
  Timer? _timer;

  @override
  Future<bool> copy(String secret) async {
    try {
      await Clipboard.setData(ClipboardData(text: secret));
    } catch (_) {
      return false;
    }
    _secret = secret;
    _timer?.cancel();
    _timer = Timer(clearAfter, () => unawaited(clearNow()));
    return true;
  }

  @override
  Future<void> clearNow() async {
    _timer?.cancel();
    final secret = _secret;
    _secret = null;
    if (secret == null) return;
    try {
      final current = await Clipboard.getData(Clipboard.kTextPlain);
      if (current?.text == secret) {
        await Clipboard.setData(const ClipboardData(text: ''));
      }
    } catch (_) {}
  }

  @override
  void dispose() => _timer?.cancel();
}

typedef _OpenClipboardC = Int32 Function(Pointer<Void>);
typedef _OpenClipboardD = int Function(Pointer<Void>);
typedef _NoArgC = Int32 Function();
typedef _NoArgD = int Function();
typedef _SetClipboardDataC = Pointer<Void> Function(Uint32, Pointer<Void>);
typedef _SetClipboardDataD = Pointer<Void> Function(int, Pointer<Void>);
typedef _RegisterFormatC = Uint32 Function(Pointer<Utf16>);
typedef _RegisterFormatD = int Function(Pointer<Utf16>);
typedef _SeqC = Uint32 Function();
typedef _SeqD = int Function();
typedef _GlobalAllocC = Pointer<Void> Function(Uint32, IntPtr);
typedef _GlobalAllocD = Pointer<Void> Function(int, int);
typedef _GlobalLockC = Pointer<Void> Function(Pointer<Void>);
typedef _GlobalLockD = Pointer<Void> Function(Pointer<Void>);
typedef _GlobalUnlockC = Int32 Function(Pointer<Void>);
typedef _GlobalUnlockD = int Function(Pointer<Void>);
typedef _GlobalFreeC = Pointer<Void> Function(Pointer<Void>);
typedef _GlobalFreeD = Pointer<Void> Function(Pointer<Void>);
typedef _CreateWindowC =
    Pointer<Void> Function(
      Uint32,
      Pointer<Utf16>,
      Pointer<Utf16>,
      Uint32,
      Int32,
      Int32,
      Int32,
      Int32,
      Pointer<Void>,
      Pointer<Void>,
      Pointer<Void>,
      Pointer<Void>,
    );
typedef _CreateWindowD =
    Pointer<Void> Function(
      int,
      Pointer<Utf16>,
      Pointer<Utf16>,
      int,
      int,
      int,
      int,
      int,
      Pointer<Void>,
      Pointer<Void>,
      Pointer<Void>,
      Pointer<Void>,
    );
typedef _DestroyWindowC = Int32 Function(Pointer<Void>);
typedef _DestroyWindowD = int Function(Pointer<Void>);

/// Windows implementation (see [SecretClipboard]).
class WindowsSecretClipboard implements SecretClipboard {
  WindowsSecretClipboard({
    this.clearAfter = SecretClipboard.defaultClearAfter,
    @visibleForTesting this.ownerWindowForTest,
  });

  final Duration clearAfter;

  /// Tests pass a window they created themselves.
  final Pointer<Void> Function()? ownerWindowForTest;

  static const int _cfUnicodeText = 13;
  static const int _gmemMoveable = 0x2;
  static const int _gmemZeroInit = 0x40;
  // HWND_MESSAGE: a window that is never shown and only receives messages.
  static final Pointer<Void> _hwndMessage = Pointer<Void>.fromAddress(-3);

  static final DynamicLibrary _user32 = DynamicLibrary.open('user32.dll');
  static final DynamicLibrary _kernel32 = DynamicLibrary.open('kernel32.dll');

  static final _OpenClipboardD _openClipboard = _user32
      .lookupFunction<_OpenClipboardC, _OpenClipboardD>('OpenClipboard');
  static final _NoArgD _closeClipboard = _user32
      .lookupFunction<_NoArgC, _NoArgD>('CloseClipboard');
  static final _NoArgD _emptyClipboard = _user32
      .lookupFunction<_NoArgC, _NoArgD>('EmptyClipboard');
  static final _SetClipboardDataD _setClipboardData = _user32
      .lookupFunction<_SetClipboardDataC, _SetClipboardDataD>(
        'SetClipboardData',
      );
  static final _RegisterFormatD _registerFormat = _user32
      .lookupFunction<_RegisterFormatC, _RegisterFormatD>(
        'RegisterClipboardFormatW',
      );
  static final _SeqD _sequenceNumber = _user32.lookupFunction<_SeqC, _SeqD>(
    'GetClipboardSequenceNumber',
  );
  static final _CreateWindowD _createWindow = _user32
      .lookupFunction<_CreateWindowC, _CreateWindowD>('CreateWindowExW');
  static final _DestroyWindowD _destroyWindow = _user32
      .lookupFunction<_DestroyWindowC, _DestroyWindowD>('DestroyWindow');
  static final _GlobalAllocD _globalAlloc = _kernel32
      .lookupFunction<_GlobalAllocC, _GlobalAllocD>('GlobalAlloc');
  static final _GlobalLockD _globalLock = _kernel32
      .lookupFunction<_GlobalLockC, _GlobalLockD>('GlobalLock');
  static final _GlobalUnlockD _globalUnlock = _kernel32
      .lookupFunction<_GlobalUnlockC, _GlobalUnlockD>('GlobalUnlock');
  static final _GlobalFreeD _globalFree = _kernel32
      .lookupFunction<_GlobalFreeC, _GlobalFreeD>('GlobalFree');

  Pointer<Void>? _ownWindow;
  int? _sequence;
  Timer? _timer;

  /// A hidden message-only window that owns the clipboard while we write it
  /// (the clipboard needs an owner window, and the focused window may belong
  /// to a web page).
  Pointer<Void> _owner() {
    final test = ownerWindowForTest;
    if (test != null) return test();
    final existing = _ownWindow;
    if (existing != null) return existing;
    final cls = 'STATIC'.toNativeUtf16();
    final title = ''.toNativeUtf16();
    try {
      final hwnd = _createWindow(
        0,
        cls,
        title,
        0,
        0,
        0,
        0,
        0,
        _hwndMessage,
        nullptr,
        nullptr,
        nullptr,
      );
      _ownWindow = hwnd;
      return hwnd;
    } finally {
      calloc.free(cls);
      calloc.free(title);
    }
  }

  Future<bool> _open() async {
    final owner = _owner();
    if (owner == nullptr) return false;
    // Another program may hold the clipboard for a moment.
    for (var i = 0; i < 8; i++) {
      if (_openClipboard(owner) != 0) return true;
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    return false;
  }

  /// A moveable global block holding [bytes] (the clipboard takes ownership of
  /// it on success), or null.
  static Pointer<Void>? _block(List<int> bytes) {
    final handle = _globalAlloc(_gmemMoveable | _gmemZeroInit, bytes.length);
    if (handle == nullptr) return null;
    final memory = _globalLock(handle);
    if (memory == nullptr) {
      _globalFree(handle);
      return null;
    }
    memory.cast<Uint8>().asTypedList(bytes.length).setAll(0, bytes);
    _globalUnlock(handle);
    return handle;
  }

  static List<int> _utf16z(String text) {
    final units = text.codeUnits;
    final out = List<int>.filled((units.length + 1) * 2, 0);
    for (var i = 0; i < units.length; i++) {
      out[i * 2] = units[i] & 0xFF;
      out[i * 2 + 1] = (units[i] >> 8) & 0xFF;
    }
    return out;
  }

  static void _setMarker(String name, int value) {
    final native = name.toNativeUtf16();
    try {
      final format = _registerFormat(native);
      if (format == 0) return;
      final block = _block([value, 0, 0, 0]);
      if (block == null) return;
      if (_setClipboardData(format, block) == nullptr) _globalFree(block);
    } finally {
      calloc.free(native);
    }
  }

  @override
  Future<bool> copy(String secret) async {
    if (!await _open()) return false;
    var ok = false;
    try {
      if (_emptyClipboard() == 0) return false;
      final block = _block(_utf16z(secret));
      if (block == null) return false;
      if (_setClipboardData(_cfUnicodeText, block) == nullptr) {
        _globalFree(block);
        return false;
      }
      _setMarker('ExcludeClipboardContentFromMonitorProcessing', 1);
      _setMarker('Clipboard Viewer Ignore', 1);
      _setMarker('CanIncludeInClipboardHistory', 0);
      _setMarker('CanUploadToCloudClipboard', 0);
      // Read while we still hold the clipboard: nobody else can have changed
      // it yet, so this is exactly the number of *our* copy.
      _sequence = _sequenceNumber();
      ok = true;
    } finally {
      _closeClipboard();
    }
    if (ok) {
      _timer?.cancel();
      _timer = Timer(clearAfter, () => unawaited(clearNow()));
    }
    return ok;
  }

  @override
  Future<void> clearNow() async {
    _timer?.cancel();
    final expected = _sequence;
    _sequence = null;
    if (expected == null) return;
    // Something else was copied since: leave the user's clipboard alone.
    if (_sequenceNumber() != expected) return;
    if (!await _open()) return;
    try {
      _emptyClipboard();
    } finally {
      _closeClipboard();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    final window = _ownWindow;
    if (window != null) {
      _destroyWindow(window);
      _ownWindow = null;
    }
  }
}
