import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bluetooth_serial/flutter_bluetooth_serial.dart';

import 'transport.dart';

class BluetoothTransport implements Transport {
  BluetoothTransport._(this._connection) {
    final input = _connection.input;
    if (input == null) {
      throw StateError('The Bluetooth connection has no input stream.');
    }
    _messages = utf8.decoder.bind(input).transform(const LineSplitter());
  }

  final BluetoothConnection _connection;
  late final Stream<String> _messages;

  @override
  Stream<String> get messages => _messages;

  static Future<List<BluetoothDevice>> pairedDevices() async {
    _ensureAndroid();
    return FlutterBluetoothSerial.instance.getBondedDevices();
  }

  static Future<BluetoothTransport> connect(String address) async {
    _ensureAndroid();
    final connection = await BluetoothConnection.toAddress(address)
        .timeout(const Duration(seconds: 10));
    return BluetoothTransport._(connection);
  }

  static void _ensureAndroid() {
    if (defaultTargetPlatform != TargetPlatform.android || kIsWeb) {
      throw UnsupportedError('Classic Bluetooth is available on Android only.');
    }
  }

  @override
  Future<void> sendLine(String line) async {
    _connection.output.add(Uint8List.fromList(utf8.encode('$line\n')));
  }

  @override
  Future<void> close() => _connection.close();
}

class BluetoothServerTransport implements Transport {
  BluetoothServerTransport._() {
    _subscription = const EventChannel('signal_watch/bluetooth_server/receive')
        .receiveBroadcastStream()
        .listen(
          (event) {
            _bytes.add(Uint8List.fromList(List<int>.from(event as List)));
          },
          onError: _bytes.addError,
          onDone: _bytes.close,
        );
    _messages = utf8.decoder
        .bind(_bytes.stream)
        .transform(const LineSplitter());
  }

  static const MethodChannel _methods = MethodChannel(
    'signal_watch/bluetooth_server/methods',
  );
  final StreamController<Uint8List> _bytes = StreamController<Uint8List>();
  late final StreamSubscription<dynamic> _subscription;
  late final Stream<String> _messages;

  @override
  Stream<String> get messages => _messages;

  static Future<BluetoothServerTransport> listen() async {
    if (defaultTargetPlatform != TargetPlatform.android || kIsWeb) {
      throw UnsupportedError('Classic Bluetooth is available on Android only.');
    }
    final transport = BluetoothServerTransport._();
    try {
      await _methods.invokeMethod<void>('startBluetoothServer');
      return transport;
    } on Object {
      await transport.close();
      rethrow;
    }
  }

  static Future<void> stopListening() =>
      _methods.invokeMethod<void>('stopBluetoothServer');

  @override
  Future<void> sendLine(String line) async {
    await _methods.invokeMethod<void>('sendBluetoothData', <String, Object>{
      'bytes': Uint8List.fromList(utf8.encode('$line\n')),
    });
  }

  @override
  Future<void> close() async {
    await _subscription.cancel();
    if (!_bytes.isClosed) await _bytes.close();
    await _methods.invokeMethod<void>('stopBluetoothServer');
  }
}
