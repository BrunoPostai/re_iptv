import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

/// Encrypts small secrets with a key the operating system keeps.
///
/// What [protect] returns can only be turned back by [unprotect] on the same
/// device, for the same user. Both throw when the system refuses.
abstract interface class SecretProtector {
  Future<Uint8List> protect(Uint8List plain);

  Future<Uint8List> unprotect(Uint8List sealed);
}

/// Windows: DPAPI, whose key belongs to the signed-in Windows account.
///
/// Called directly rather than through a storage plugin. Those keep their own
/// file, which they delete when it cannot be read, and the usual one needs
/// Visual Studio's optional ATL component to build.
class DpapiProtector implements SecretProtector {
  const DpapiProtector();

  /// `CRYPTPROTECT_UI_FORBIDDEN`: fail rather than put up a prompt.
  static const _uiForbidden = 0x1;

  @override
  Future<Uint8List> protect(Uint8List plain) async => _convert(
        plain,
        (input, output) =>
            CryptProtectData(input, null, null, null, _uiForbidden, output),
      );

  @override
  Future<Uint8List> unprotect(Uint8List sealed) async => _convert(
        sealed,
        (input, output) =>
            CryptUnprotectData(input, null, null, null, _uiForbidden, output),
      );

  Uint8List _convert(
    Uint8List bytes,
    Win32Result<bool> Function(
      Pointer<CRYPT_INTEGER_BLOB> input,
      Pointer<CRYPT_INTEGER_BLOB> output,
    ) call,
  ) =>
      using((arena) {
        final data = arena<Uint8>(bytes.length);
        data.asTypedList(bytes.length).setAll(0, bytes);
        final input = arena<CRYPT_INTEGER_BLOB>();
        input.ref
          ..cbData = bytes.length
          ..pbData = data;
        final output = arena<CRYPT_INTEGER_BLOB>();

        final result = call(input, output);
        if (!result.value) {
          throw OSError('Windows data protection failed', result.error);
        }
        try {
          return Uint8List.fromList(output.ref.pbData.asTypedList(output.ref.cbData));
        } finally {
          LocalFree(HLOCAL(output.ref.pbData.cast()));
        }
      });
}
