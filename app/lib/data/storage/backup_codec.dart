import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart' show compute;

/// Why a backup could not be read, in words for the viewer.
class BackupException implements Exception {
  const BackupException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The password does not open this backup, or the file has been altered: the
/// encryption cannot tell the two apart.
class WrongBackupPassword extends BackupException {
  const WrongBackupPassword() : super('That password does not open this backup.');
}

/// Turns the contents of a backup into the bytes of its file, and back.
///
/// The logins are in there, and the key that protects them on the device does not
/// leave it, so the file is encrypted with a password instead: Argon2id makes the
/// key and AES-256-GCM encrypts with it. Only what is needed to do that again is
/// readable in the file.
class BackupCodec {
  const BackupCodec();

  static const _format = 're_iptv-backup';
  static const _version = 1;

  /// A backup is a few kilobytes. Anything this big was picked by mistake.
  static const maxBytes = 20 * 1024 * 1024;

  /// Both run in a background isolate, because making the key is slow on purpose.
  Future<Uint8List> encode(Map<String, dynamic> content, String password) =>
      compute(_encode, (content, password));

  /// Throws a [BackupException] when [file] is not a backup this can open.
  Future<Map<String, dynamic>> decode(Uint8List file, String password) =>
      compute(_decode, (file, password));

  static final _cipher = AesGcm.with256bits();

  /// Fixed for version 1 rather than read from the file, which could otherwise ask
  /// for any amount of memory.
  static Future<SecretKey> _key(String password, List<int> salt) =>
      Argon2id(memory: 19 * 1024, iterations: 2, parallelism: 1, hashLength: 32)
          .deriveKey(secretKey: SecretKey(utf8.encode(password)), nonce: salt);

  static Future<Uint8List> _encode((Map<String, dynamic>, String) input) async {
    final (content, password) = input;
    final salt = SecretKeyData.random(length: 16).bytes;
    final box = await _cipher.encrypt(
      utf8.encode(json.encode(content)),
      secretKey: await _key(password, salt),
    );
    return utf8.encode(json.encode({
      'format': _format,
      'version': _version,
      'salt': base64.encode(salt),
      'data': base64.encode(box.concatenation()),
    }));
  }

  static Future<Map<String, dynamic>> _decode((Uint8List, String) input) async {
    final (file, password) = input;
    const notABackup = BackupException('This file is not a backup of this app.');
    final List<int> salt;
    final SecretBox box;
    try {
      final header = json.decode(utf8.decode(file)) as Map;
      if (header['format'] != _format) throw notABackup;
      if (header['version'] != _version) {
        throw const BackupException('This backup was made by a newer version of the app.');
      }
      salt = base64.decode(header['salt'] as String);
      box = SecretBox.fromConcatenation(
        base64.decode(header['data'] as String),
        nonceLength: _cipher.nonceLength,
        macLength: _cipher.macAlgorithm.macLength,
      );
    } on BackupException {
      rethrow;
    } catch (_) {
      throw notABackup;
    }
    final List<int> plain;
    try {
      plain = await _cipher.decrypt(box, secretKey: await _key(password, salt));
    } on SecretBoxAuthenticationError {
      throw const WrongBackupPassword();
    }
    return Map<String, dynamic>.from(json.decode(utf8.decode(plain)) as Map);
  }
}
