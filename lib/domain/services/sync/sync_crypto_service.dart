import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

import 'google_drive_service.dart';

/// Handles compression and optional WhatsApp-style End-to-End Encryption (E2EE)
/// for Epicordia cloud sync payloads and attachment binaries.
///
/// Format:
/// - Plaintext (compressed): `EPIC1P` + [compressionFlag (1=gzip, 0=raw)] + payloadBytes
/// - Encrypted (E2EE):       `EPIC1E` + UTF-8 JSON envelope containing PBKDF2-SHA256
///                           salt/iterations + AES-256-GCM nonce, ciphertext, and MAC.
class SyncCryptoService {
  static final List<int> _plainMagic = utf8.encode('EPIC1P');
  static final List<int> _encryptedMagic = utf8.encode('EPIC1E');

  static const int _pbkdf2Iterations = 100000;
  static const int _saltLength = 16;

  final AesGcm _aesGcm = AesGcm.with256bits();
  final Pbkdf2 _pbkdf2 = Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: _pbkdf2Iterations,
    bits: 256,
  );

  /// Returns true if [bytes] were encrypted with a user E2EE passphrase.
  bool isEncrypted(Uint8List bytes) {
    return _startsWith(bytes, _encryptedMagic);
  }

  /// Compresses [plainBytes] and optionally encrypts them with [passphrase].
  Future<Uint8List> encodePayload(
    Uint8List plainBytes, {
    String? passphrase,
  }) async {
    final bool useGzip = !kIsWeb;
    final List<int> compressed =
        useGzip ? gzip.encode(plainBytes) : plainBytes;

    // Prefix 1 byte compression flag before encrypting/storing
    final framed = Uint8List(1 + compressed.length);
    framed[0] = useGzip ? 1 : 0;
    framed.setRange(1, framed.length, compressed);

    if (passphrase == null || passphrase.isEmpty) {
      final out = Uint8List(_plainMagic.length + framed.length);
      out.setRange(0, _plainMagic.length, _plainMagic);
      out.setRange(_plainMagic.length, out.length, framed);
      return out;
    }

    final salt = _randomBytes(_saltLength);
    final secretKey = await _deriveKey(passphrase, salt);
    final nonce = _aesGcm.newNonce();
    final secretBox = await _aesGcm.encrypt(
      framed,
      secretKey: secretKey,
      nonce: nonce,
    );

    final envelope = jsonEncode({
      'v': 1,
      'iter': _pbkdf2Iterations,
      'salt': base64Encode(salt),
      'nonce': base64Encode(secretBox.nonce),
      'cipher': base64Encode(secretBox.cipherText),
      'mac': base64Encode(secretBox.mac.bytes),
    });
    final envelopeBytes = utf8.encode(envelope);
    final out = Uint8List(_encryptedMagic.length + envelopeBytes.length);
    out.setRange(0, _encryptedMagic.length, _encryptedMagic);
    out.setRange(_encryptedMagic.length, out.length, envelopeBytes);
    return out;
  }

  /// Decodes (decrypts if needed and decompresses) a sync bundle or attachment.
  Future<Uint8List> decodePayload(
    Uint8List encodedBytes, {
    String? passphrase,
  }) async {
    Uint8List framed;

    if (_startsWith(encodedBytes, _encryptedMagic)) {
      if (passphrase == null || passphrase.isEmpty) {
        throw const CloudSyncException(
          CloudSyncErrorType.passphraseRequired,
          'This Google Drive backup is end-to-end encrypted. Enter your sync passphrase to unlock it.',
        );
      }
      try {
        final envelopeStr =
            utf8.decode(encodedBytes.sublist(_encryptedMagic.length));
        final map = jsonDecode(envelopeStr) as Map<String, dynamic>;
        final salt = base64Decode(map['salt'] as String);
        final nonce = base64Decode(map['nonce'] as String);
        final cipherText = base64Decode(map['cipher'] as String);
        final macBytes = base64Decode(map['mac'] as String);
        final iterations = (map['iter'] as int?) ?? _pbkdf2Iterations;

        final kdf = Pbkdf2(
          macAlgorithm: Hmac.sha256(),
          iterations: iterations,
          bits: 256,
        );
        final secretKey = await kdf.deriveKeyFromPassword(
          password: passphrase,
          nonce: salt,
        );
        final secretBox = SecretBox(
          cipherText,
          nonce: nonce,
          mac: Mac(macBytes),
        );
        final clearBytes = await _aesGcm.decrypt(
          secretBox,
          secretKey: secretKey,
        );
        framed = Uint8List.fromList(clearBytes);
      } on SecretBoxAuthenticationError {
        throw const CloudSyncException(
          CloudSyncErrorType.wrongPassphrase,
          'Incorrect sync passphrase. Please try again.',
        );
      } catch (e) {
        if (e is CloudSyncException) rethrow;
        throw const CloudSyncException(
          CloudSyncErrorType.wrongPassphrase,
          'Could not decrypt backup. Check your sync passphrase and try again.',
        );
      }
    } else if (_startsWith(encodedBytes, _plainMagic)) {
      framed = encodedBytes.sublist(_plainMagic.length);
    } else {
      throw const CloudSyncException(
        CloudSyncErrorType.unknown,
        'Unrecognized backup file format in Google Drive.',
      );
    }

    if (framed.isEmpty) {
      return Uint8List(0);
    }
    final isGzipped = framed[0] == 1;
    final body = framed.sublist(1);
    if (isGzipped) {
      return Uint8List.fromList(gzip.decode(body));
    }
    return body;
  }

  Future<SecretKey> _deriveKey(String passphrase, List<int> salt) {
    return _pbkdf2.deriveKeyFromPassword(
      password: passphrase,
      nonce: salt,
    );
  }

  List<int> _randomBytes(int length) {
    final rng = Random.secure();
    return List<int>.generate(length, (_) => rng.nextInt(256));
  }

  bool _startsWith(Uint8List data, List<int> prefix) {
    if (data.length < prefix.length) return false;
    for (int i = 0; i < prefix.length; i++) {
      if (data[i] != prefix[i]) return false;
    }
    return true;
  }
}
