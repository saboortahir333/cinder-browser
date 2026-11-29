@TestOn('windows')
library;

import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:saboor_browser/security/secret_clipboard.dart';

// These tests use the real Windows clipboard, so they only run when asked to:
//   $env:CINDER_CLIPBOARD_TEST = '1'; flutter test test/passwords/secret_clipboard_test.dart
// The user's own clipboard text is put back afterwards.
final bool _enabled = Platform.isWindows && Platform.environment['CINDER_CLIPBOARD_TEST'] == '1';

typedef _BoolC = Int32 Function(Pointer<Void>);
typedef _BoolD = int Function(Pointer<Void>);
typedef _NoArgC = Int32 Function();
typedef _NoArgD = int Function();
typedef _GetDataC = Pointer<Void> Function(Uint32);
typedef _GetDataD = Pointer<Void> Function(int);
typedef _FormatAvailC = Int32 Function(Uint32);
typedef _FormatAvailD = int Function(int);
typedef _RegisterC = Uint32 Function(Pointer<Utf16>);
typedef _RegisterD = int Function(Pointer<Utf16>);
typedef _LockC = Pointer<Void> Function(Pointer<Void>);
typedef _LockD = Pointer<Void> Function(Pointer<Void>);
typedef _UnlockC = Int32 Function(Pointer<Void>);
typedef _UnlockD = int Function(Pointer<Void>);

class _Raw {
  static final DynamicLibrary _user32 = DynamicLibrary.open('user32.dll');
  static final DynamicLibrary _kernel32 = DynamicLibrary.open('kernel32.dll');
  static final _BoolD open = _user32.lookupFunction<_BoolC, _BoolD>('OpenClipboard');
  static final _NoArgD close = _user32.lookupFunction<_NoArgC, _NoArgD>('CloseClipboard');
  static final _GetDataD getData = _user32.lookupFunction<_GetDataC, _GetDataD>('GetClipboardData');
  static final _FormatAvailD available =
      _user32.lookupFunction<_FormatAvailC, _FormatAvailD>('IsClipboardFormatAvailable');
  static final _RegisterD register =
      _user32.lookupFunction<_RegisterC, _RegisterD>('RegisterClipboardFormatW');
  static final _LockD lock = _kernel32.lookupFunction<_LockC, _LockD>('GlobalLock');
  static final _UnlockD unlock = _kernel32.lookupFunction<_UnlockC, _UnlockD>('GlobalUnlock');

  static const int cfUnicodeText = 13;

  /// The clipboard's text, or null when it holds none.
  static String? text() {
    if (open(nullptr) == 0) return null;
    try {
      if (available(cfUnicodeText) == 0) return null;
      final handle = getData(cfUnicodeText);
      if (handle == nullptr) return null;
      final memory = lock(handle);
      if (memory == nullptr) return null;
      try {
        return memory.cast<Utf16>().toDartString();
      } finally {
        unlock(handle);
      }
    } finally {
      close();
    }
  }

  static bool hasFormat(String name) {
    final native = name.toNativeUtf16();
    try {
      final format = register(native);
      if (open(nullptr) == 0) return false;
      try {
        return available(format) != 0;
      } finally {
        close();
      }
    } finally {
      calloc.free(native);
    }
  }
}

void main() {
  group('Windows secret clipboard', () {
    String? saved;
    late WindowsSecretClipboard clip;

    setUp(() {
      saved = _Raw.text();
      clip = WindowsSecretClipboard(clearAfter: const Duration(milliseconds: 400));
    });

    tearDown(() async {
      await clip.clearNow();
      clip.dispose();
      final original = saved;
      if (original != null) {
        final restore = WindowsSecretClipboard(clearAfter: const Duration(days: 1));
        await restore.copy(original);
        restore.dispose();
      }
    });

    test('copies the text and marks it as not to be kept', () async {
      expect(await clip.copy('s3cret-Ünï-✓'), isTrue);
      expect(_Raw.text(), 's3cret-Ünï-✓');
      // Clipboard managers, Win+V history and cloud sync are told to skip it.
      expect(_Raw.hasFormat('ExcludeClipboardContentFromMonitorProcessing'), isTrue);
      expect(_Raw.hasFormat('Clipboard Viewer Ignore'), isTrue);
      expect(_Raw.hasFormat('CanIncludeInClipboardHistory'), isTrue);
      expect(_Raw.hasFormat('CanUploadToCloudClipboard'), isTrue);
    }, skip: !_enabled);

    test('takes the secret back after the delay', () async {
      expect(await clip.copy('timed-secret'), isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 900));
      expect(_Raw.text(), isNull);
    }, skip: !_enabled);

    test('leaves something the user copied in the meantime alone', () async {
      expect(await clip.copy('first-secret'), isTrue);
      final other = WindowsSecretClipboard(clearAfter: const Duration(days: 1));
      expect(await other.copy('the user copied this'), isTrue);
      other.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 900));
      expect(_Raw.text(), 'the user copied this');
    }, skip: !_enabled);

    test('clearNow empties the clipboard at once, only for its own copy', () async {
      expect(await clip.copy('exit-secret'), isTrue);
      await clip.clearNow();
      expect(_Raw.text(), isNull);
      // Nothing of ours on the clipboard any more: a second call changes nothing.
      final other = WindowsSecretClipboard(clearAfter: const Duration(days: 1));
      expect(await other.copy('later copy'), isTrue);
      other.dispose();
      await clip.clearNow();
      expect(_Raw.text(), 'later copy');
    }, skip: !_enabled);
  });
}
