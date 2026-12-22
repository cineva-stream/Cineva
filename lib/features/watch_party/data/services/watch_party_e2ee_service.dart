import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:pointycastle/export.dart';

/// Ephemeral ECDH P-256 key pair kept strictly in local memory.
class WatchPartyKeyPair {
  final ECPrivateKey privateKey;
  final ECPublicKey publicKey;
  final String publicKeyBase64;

  const WatchPartyKeyPair({
    required this.privateKey,
    required this.publicKey,
    required this.publicKeyBase64,
  });
}

/// Encrypted AES-256-GCM envelope stored in Firebase RTDB (zero plaintext).
class EncryptedPayload {
  final String ivBase64;
  final String ciphertextBase64;
  final int version;

  const EncryptedPayload({
    required this.ivBase64,
    required this.ciphertextBase64,
    this.version = 1,
  });

  Map<String, dynamic> toJson() => {
        'iv': ivBase64,
        'ct': ciphertextBase64,
        'v': version,
      };

  static EncryptedPayload? fromJson(Map<dynamic, dynamic>? raw) {
    if (raw == null) return null;
    final iv = (raw['iv'] as String?)?.trim() ?? '';
    final ct = (raw['ct'] as String?)?.trim() ?? '';
    if (iv.isEmpty || ct.isEmpty) return null;
    return EncryptedPayload(
      ivBase64: iv,
      ciphertextBase64: ct,
      version: (raw['v'] as num?)?.toInt() ?? 1,
    );
  }
}

/// True End-to-End Encryption (E2EE) engine for Watch Party chat:
/// - Ephemeral ECDH P-256 (`secp256r1`) key exchange (private keys never leave device)
/// - Random 256-bit room group key created by Host in RAM only
/// - AES-256-GCM authenticated encryption with per-message random 96-bit IV & AAD
class WatchPartyE2eeService {
  WatchPartyE2eeService._();

  static final ECDomainParameters _domain = ECDomainParameters('secp256r1');

  static SecureRandom _createSecureRandom() {
    final rng = Random.secure();
    final seed = Uint8List(32);
    for (int i = 0; i < seed.length; i++) {
      seed[i] = rng.nextInt(256);
    }
    final fortuna = FortunaRandom();
    fortuna.seed(KeyParameter(seed));
    return fortuna;
  }

  static Uint8List randomBytes(int length) {
    final rng = Random.secure();
    final out = Uint8List(length);
    for (int i = 0; i < length; i++) {
      out[i] = rng.nextInt(256);
    }
    return out;
  }

  /// Generates an ephemeral ECDH P-256 key pair; private key stays strictly in RAM.
  static WatchPartyKeyPair generateKeyPair() {
    final generator = ECKeyGenerator()
      ..init(
        ParametersWithRandom(
          ECKeyGeneratorParameters(_domain),
          _createSecureRandom(),
        ),
      );
    final pair = generator.generateKeyPair();
    final priv = pair.privateKey as ECPrivateKey;
    final pub = pair.publicKey as ECPublicKey;
    final pubBytes = pub.Q!.getEncoded(false);
    return WatchPartyKeyPair(
      privateKey: priv,
      publicKey: pub,
      publicKeyBase64: base64Encode(pubBytes),
    );
  }

  /// Generates a random 256-bit symmetric room group key (RAM-only).
  static Uint8List generateRoomGroupKey() => randomBytes(32);

  static ECPublicKey _decodePublicKey(String pubBase64) {
    final bytes = base64Decode(pubBase64);
    final point = _domain.curve.decodePoint(bytes);
    if (point == null) {
      throw const FormatException('Invalid ECDH public key point');
    }
    return ECPublicKey(point, _domain);
  }

  static Uint8List _bigIntToFixed32Bytes(BigInt value) {
    final hex = value.toRadixString(16).padLeft(64, '0');
    final trimmed = hex.length > 64 ? hex.substring(hex.length - 64) : hex;
    final out = Uint8List(32);
    for (int i = 0; i < 32; i++) {
      out[i] = int.parse(trimmed.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }

  /// Derives a 256-bit AES wrapping key via ECDH(myPriv, peerPub) + SHA-256 KDF bound to [roomCode].
  static Uint8List _derivePairwiseWrapKey({
    required ECPrivateKey myPrivateKey,
    required String peerPublicKeyBase64,
    required String roomCode,
  }) {
    final peerPub = _decodePublicKey(peerPublicKeyBase64);
    final agreement = ECDHBasicAgreement()..init(myPrivateKey);
    final sharedBigInt = agreement.calculateAgreement(peerPub);
    final sharedBytes = _bigIntToFixed32Bytes(sharedBigInt);

    final prefix = utf8.encode('cineva-wp-e2ee-v1|${roomCode.toUpperCase()}|');
    final combined = Uint8List(prefix.length + sharedBytes.length)
      ..setAll(0, prefix)
      ..setAll(prefix.length, sharedBytes);
    return SHA256Digest().process(combined);
  }

  static EncryptedPayload _aesGcmEncrypt({
    required Uint8List plaintext,
    required Uint8List key,
    required Uint8List aad,
  }) {
    final iv = randomBytes(12);
    final cipher = GCMBlockCipher(AESEngine())
      ..init(true, AEADParameters(KeyParameter(key), 128, iv, aad));
    final ct = cipher.process(plaintext);
    return EncryptedPayload(
      ivBase64: base64Encode(iv),
      ciphertextBase64: base64Encode(ct),
    );
  }

  static Uint8List _aesGcmDecrypt({
    required EncryptedPayload payload,
    required Uint8List key,
    required Uint8List aad,
  }) {
    final iv = base64Decode(payload.ivBase64);
    final ct = base64Decode(payload.ciphertextBase64);
    final cipher = GCMBlockCipher(AESEngine())
      ..init(false, AEADParameters(KeyParameter(key), 128, iv, aad));
    return cipher.process(ct);
  }

  /// Wraps [roomGroupKey] specifically for [peerId] using ECDH pairwise key.
  static EncryptedPayload wrapGroupKeyForPeer({
    required Uint8List roomGroupKey,
    required ECPrivateKey hostPrivateKey,
    required String peerPublicKeyBase64,
    required String roomCode,
    required String peerId,
  }) {
    final wrapKey = _derivePairwiseWrapKey(
      myPrivateKey: hostPrivateKey,
      peerPublicKeyBase64: peerPublicKeyBase64,
      roomCode: roomCode,
    );
    final aad = Uint8List.fromList(
      utf8.encode('wrap|${roomCode.toUpperCase()}|$peerId'),
    );
    return _aesGcmEncrypt(plaintext: roomGroupKey, key: wrapKey, aad: aad);
  }

  /// Unwraps the 256-bit room group key sent by Host for [myMemberId].
  static Uint8List? unwrapGroupKey({
    required EncryptedPayload wrappedPayload,
    required ECPrivateKey myPrivateKey,
    required String hostPublicKeyBase64,
    required String roomCode,
    required String myMemberId,
  }) {
    try {
      final wrapKey = _derivePairwiseWrapKey(
        myPrivateKey: myPrivateKey,
        peerPublicKeyBase64: hostPublicKeyBase64,
        roomCode: roomCode,
      );
      final aad = Uint8List.fromList(
        utf8.encode('wrap|${roomCode.toUpperCase()}|$myMemberId'),
      );
      final key = _aesGcmDecrypt(
        payload: wrappedPayload,
        key: wrapKey,
        aad: aad,
      );
      return key.length == 32 ? key : null;
    } catch (_) {
      return null;
    }
  }

  /// Encrypts a chat message with AES-256-GCM bound to roomCode, senderId & messageId.
  static EncryptedPayload encryptChatText({
    required String plaintext,
    required Uint8List roomGroupKey,
    required String roomCode,
    required String senderId,
    required String messageId,
  }) {
    final aad = Uint8List.fromList(
      utf8.encode('msg|${roomCode.toUpperCase()}|$senderId|$messageId'),
    );
    return _aesGcmEncrypt(
      plaintext: Uint8List.fromList(utf8.encode(plaintext)),
      key: roomGroupKey,
      aad: aad,
    );
  }

  /// Decrypts an AES-256-GCM chat envelope; returns null if authentication tag fails.
  static String? decryptChatText({
    required EncryptedPayload payload,
    required Uint8List roomGroupKey,
    required String roomCode,
    required String senderId,
    required String messageId,
  }) {
    try {
      final aad = Uint8List.fromList(
        utf8.encode('msg|${roomCode.toUpperCase()}|$senderId|$messageId'),
      );
      final plainBytes = _aesGcmDecrypt(
        payload: payload,
        key: roomGroupKey,
        aad: aad,
      );
      return utf8.decode(plainBytes);
    } catch (_) {
      return null;
    }
  }
}
