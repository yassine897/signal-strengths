import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'transport.dart';

class WifiTransport implements Transport {
  WifiTransport._(this._socket) {
    _messages = utf8.decoder.bind(_socket).transform(const LineSplitter());
  }

  final Socket _socket;
  late final Stream<String> _messages;

  @override
  Stream<String> get messages => _messages;

  static Future<WifiTransport> connect(String address) async {
    final socket = await Socket.connect(
      address,
      4040,
      timeout: const Duration(seconds: 10),
    );
    return WifiTransport._(socket);
  }

  static Future<ServerSocket> listen() =>
      ServerSocket.bind(InternetAddress.anyIPv4, 4040);

  static Future<WifiTransport> accept(ServerSocket server) async =>
      WifiTransport._(await server.first);

  @override
  Future<void> sendLine(String line) async {
    _socket.write('$line\n');
    await _socket.flush();
  }

  @override
  Future<void> close() async {
    await _socket.close();
  }
}
