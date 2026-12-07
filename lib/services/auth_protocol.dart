import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:encrypt/encrypt.dart' as encryption;

import '../widgets/secure_chat.dart';
import 'transport.dart';
import 'triplet_service.dart';

enum AuthStatus {
  notConnected,
  connecting,
  challengeReceived,
  authenticated,
  failed,
}

class AuthProtocol {
  AuthProtocol({
    required this._transport,
    required this._triplets,
    required this.onStatus,
    required this.onLog,
    required this.onMessage,
  });

  static const Duration _timeout = Duration(seconds: 10);

  final Transport _transport;
  final TripletService _triplets;
  final void Function(AuthStatus status) onStatus;
  final void Function(String entry) onLog;
  final void Function(SecureChatMessage message) onMessage;
  final Random _secureRandom = Random.secure();

  StreamIterator<String>? _reader;
  String? sessionKey;
  bool _closing = false;

  Future<void> authenticateAsVerifier() async {
    _reader = StreamIterator<String>(_transport.messages);
    onStatus(AuthStatus.connecting);
    try {
      final triplet = await _triplets.selectRandom();
      onLog('RAND selected and sent.');
      await _transport.sendLine('RAND:${triplet.rand}');

      final response = await _nextLine();
      if (!response.startsWith('SRES:')) {
        throw const FormatException('Unexpected response to RAND challenge.');
      }
      onStatus(AuthStatus.challengeReceived);
      onLog('SRES received.');
      final receivedSres = response.substring('SRES:'.length).toUpperCase();
      final authenticated = receivedSres == triplet.sres;
      await _transport.sendLine(authenticated ? 'AUTH_OK' : 'AUTH_FAIL');

      if (!authenticated) {
        onLog('SRES did not match. Authentication failed.');
        await _fail();
        return;
      }

      sessionKey = triplet.kc;
      onLog('SRES matched. AUTH_OK sent.');
      onStatus(AuthStatus.authenticated);
      _startChatReader();
    } on Object catch (error) {
      await _fail(error);
    }
  }

  Future<void> authenticateAsClaimant() async {
    _reader = StreamIterator<String>(_transport.messages);
    onStatus(AuthStatus.connecting);
    try {
      final challenge = await _nextLine();
      if (!challenge.startsWith('RAND:')) {
        throw const FormatException('Expected RAND challenge from verifier.');
      }
      onStatus(AuthStatus.challengeReceived);
      final rand = challenge.substring('RAND:'.length).trim();
      onLog('RAND received.');
      final triplet = await _triplets.findByRand(rand);
      if (triplet == null) {
        onLog('Unknown RAND received.');
        await _transport.sendLine('SRES:UNKNOWN');
        final result = await _nextLine();
        if (result != 'AUTH_FAIL') {
          throw const FormatException('Verifier returned an invalid result.');
        }
        onLog('Verifier rejected the unknown RAND.');
        await _fail();
        return;
      }

      await _transport.sendLine('SRES:${triplet.sres}');
      onLog('SRES sent.');
      final result = await _nextLine();
      if (result == 'AUTH_FAIL') {
        onLog('Verifier rejected the SRES.');
        await _fail();
        return;
      }
      if (result != 'AUTH_OK') {
        throw const FormatException('Verifier returned an invalid result.');
      }

      sessionKey = triplet.kc;
      onLog('AUTH_OK received. Session authenticated.');
      onStatus(AuthStatus.authenticated);
      _startChatReader();
    } on Object catch (error) {
      await _fail(error);
    }
  }

  Future<void> sendChatMessage(String text) async {
    final kc = sessionKey;
    if (kc == null) {
      throw StateError('Cannot send data before authentication.');
    }
    try {
      final keyBytes = Uint8List.fromList(
        sha256.convert(utf8.encode(kc)).bytes,
      );
      final ivBytes = Uint8List.fromList(
        List<int>.generate(16, (_) => _secureRandom.nextInt(256)),
      );
      final encrypter = encryption.Encrypter(
        encryption.AES(encryption.Key(keyBytes), mode: encryption.AESMode.cbc),
      );
      final encrypted = encrypter.encrypt(text, iv: encryption.IV(ivBytes));
      final payload = base64Encode([...ivBytes, ...encrypted.bytes]);
      await _transport.sendLine('CHAT:$payload');
      onMessage(SecureChatMessage(text: text, isMine: true));
    } on Object catch (error) {
      await _fail(error);
      rethrow;
    }
  }

  Future<String> _nextLine() async {
    final reader = _reader;
    if (reader == null) throw StateError('Authentication has not started.');
    final hasNext = await reader.moveNext().timeout(_timeout);
    if (!hasNext) throw SocketException('Peer disconnected.');
    return reader.current;
  }

  void _startChatReader() {
    final reader = _reader;
    if (reader != null) unawaited(_readChatMessages(reader));
  }

  Future<void> _readChatMessages(StreamIterator<String> reader) async {
    try {
      while (sessionKey != null && !_closing) {
        if (!await reader.moveNext()) {
          throw SocketException('Peer disconnected.');
        }
        final line = reader.current;
        if (!line.startsWith('CHAT:')) {
          throw const FormatException('Unexpected message in secure chat.');
        }

        final bytes = base64Decode(line.substring('CHAT:'.length));
        if (bytes.length <= 16) {
          throw const FormatException('Encrypted message payload is invalid.');
        }
        final iv = encryption.IV(bytes.sublist(0, 16));
        final encrypted = encryption.Encrypted(bytes.sublist(16));
        final keyBytes = Uint8List.fromList(
          sha256.convert(utf8.encode(sessionKey!)).bytes,
        );
        final encrypter = encryption.Encrypter(
          encryption.AES(
            encryption.Key(keyBytes),
            mode: encryption.AESMode.cbc,
          ),
        );
        final plaintext = encrypter.decrypt(encrypted, iv: iv);
        onMessage(SecureChatMessage(text: plaintext, isMine: false));
      }
    } on Object catch (error) {
      if (!_closing) await _fail(error);
    }
  }

  Future<void> _fail([Object? error]) async {
    if (_closing) return;
    if (error != null) onLog('Authentication failed: $error');
    sessionKey = null;
    onStatus(AuthStatus.failed);
    _closing = true;
    await _reader?.cancel();
    await _transport.close();
  }

  Future<void> close() async {
    if (_closing) return;
    _closing = true;
    sessionKey = null;
    await _reader?.cancel();
    await _transport.close();
  }
}
