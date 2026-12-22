import 'dart:convert';
import 'package:cineva/features/watch_party/data/services/watch_party_e2ee_service.dart';
import 'package:cineva/features/watch_party/domain/models/watch_party_room.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('WatchPartyE2eeService (ECDH P-256 + AES-256-GCM)', () {
    test('wraps and unwraps room group key between Host and Guest, then encrypts/decrypts chat', () {
      const roomCode = 'CNV-7K9P';
      final hostKeys = WatchPartyE2eeService.generateKeyPair();
      final guestKeys = WatchPartyE2eeService.generateKeyPair();
      final roomGroupKey = WatchPartyE2eeService.generateRoomGroupKey();

      final wrapped = WatchPartyE2eeService.wrapGroupKeyForPeer(
        roomGroupKey: roomGroupKey,
        hostPrivateKey: hostKeys.privateKey,
        peerPublicKeyBase64: guestKeys.publicKeyBase64,
        roomCode: roomCode,
        peerId: 'guest_01',
      );

      final unwrapped = WatchPartyE2eeService.unwrapGroupKey(
        wrappedPayload: wrapped,
        myPrivateKey: guestKeys.privateKey,
        hostPublicKeyBase64: hostKeys.publicKeyBase64,
        roomCode: roomCode,
        myMemberId: 'guest_01',
      );

      expect(unwrapped, isNotNull);
      expect(unwrapped, equals(roomGroupKey));

      const secret = 'Halo! Plot twist episode ini gila banget 🔥';
      final encrypted = WatchPartyE2eeService.encryptChatText(
        plaintext: secret,
        roomGroupKey: unwrapped!,
        roomCode: roomCode,
        senderId: 'guest_01',
        messageId: 'msg_1001',
      );

      expect(encrypted.ciphertextBase64, isNot(contains(secret)));
      expect(encrypted.ivBase64, isNotEmpty);

      final decryptedByHost = WatchPartyE2eeService.decryptChatText(
        payload: encrypted,
        roomGroupKey: roomGroupKey,
        roomCode: roomCode,
        senderId: 'guest_01',
        messageId: 'msg_1001',
      );
      expect(decryptedByHost, secret);
    });

    test('eavesdropper with another ECDH keypair cannot unwrap group key', () {
      const roomCode = 'CNV-ABCD';
      final hostKeys = WatchPartyE2eeService.generateKeyPair();
      final guestKeys = WatchPartyE2eeService.generateKeyPair();
      final attackerKeys = WatchPartyE2eeService.generateKeyPair();
      final roomGroupKey = WatchPartyE2eeService.generateRoomGroupKey();

      final wrapped = WatchPartyE2eeService.wrapGroupKeyForPeer(
        roomGroupKey: roomGroupKey,
        hostPrivateKey: hostKeys.privateKey,
        peerPublicKeyBase64: guestKeys.publicKeyBase64,
        roomCode: roomCode,
        peerId: 'guest_01',
      );

      final attackerResult = WatchPartyE2eeService.unwrapGroupKey(
        wrappedPayload: wrapped,
        myPrivateKey: attackerKeys.privateKey,
        hostPublicKeyBase64: hostKeys.publicKeyBase64,
        roomCode: roomCode,
        myMemberId: 'guest_01',
      );
      expect(attackerResult, isNull);
    });

    test('tampered ciphertext or mismatched AAD fails GCM authentication', () {
      const roomCode = 'CNV-9999';
      final key = WatchPartyE2eeService.generateRoomGroupKey();
      final enc = WatchPartyE2eeService.encryptChatText(
        plaintext: 'Confidential message',
        roomGroupKey: key,
        roomCode: roomCode,
        senderId: 'u1',
        messageId: 'm1',
      );

      final tamperedBytes = base64Decode(enc.ciphertextBase64);
      tamperedBytes[0] ^= 0xFF;
      final tampered = EncryptedPayload(
        ivBase64: enc.ivBase64,
        ciphertextBase64: base64Encode(tamperedBytes),
      );

      expect(
        WatchPartyE2eeService.decryptChatText(
          payload: tampered,
          roomGroupKey: key,
          roomCode: roomCode,
          senderId: 'u1',
          messageId: 'm1',
        ),
        isNull,
      );

      expect(
        WatchPartyE2eeService.decryptChatText(
          payload: enc,
          roomGroupKey: key,
          roomCode: roomCode,
          senderId: 'u2',
          messageId: 'm1',
        ),
        isNull,
      );
    });

    test('WatchPartyMessage.toJson never leaks plaintext when isEncrypted is true', () {
      const msg = WatchPartyMessage(
        id: 'm_sec',
        senderId: 'u1',
        senderName: 'Budi',
        text: 'Rahasia Negara',
        timestamp: 1700000000000,
        isEncrypted: true,
        iv: 'AAAA',
        ciphertext: 'BBBB',
      );

      final wire = msg.toJson();
      expect(wire['text'], '');
      expect(wire['enc'], isTrue);
      expect(wire['iv'], 'AAAA');
      expect(wire['ct'], 'BBBB');
      expect(jsonEncode(wire), isNot(contains('Rahasia Negara')));
    });
  });
}
