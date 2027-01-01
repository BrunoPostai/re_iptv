import 'dart:io';

import 'package:flutter/services.dart';

import '../../data/storage/secret_protector.dart';

/// Android: a key in the system Keystore, which never leaves it. The other half
/// is `SecretKeystore.kt`.
class KeystoreProtector implements SecretProtector {
  const KeystoreProtector();

  static const _channel = MethodChannel('com.reiptv.re_iptv/secrets');

  @override
  Future<Uint8List> protect(Uint8List plain) => _call('protect', plain);

  @override
  Future<Uint8List> unprotect(Uint8List sealed) => _call('unprotect', sealed);

  Future<Uint8List> _call(String method, Uint8List bytes) async =>
      (await _channel.invokeMethod<Uint8List>(method, bytes))!;
}

/// The protector of the system the app is running on, or null where there is none
/// yet (iOS), which leaves secrets stored as they are.
SecretProtector? platformSecretProtector() {
  if (Platform.isWindows) return const DpapiProtector();
  if (Platform.isAndroid) return const KeystoreProtector();
  return null;
}
