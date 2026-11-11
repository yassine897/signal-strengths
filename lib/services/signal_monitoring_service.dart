import 'package:flutter/services.dart';

import '../models/network_signal.dart';

class SignalMonitoringService {
  static const MethodChannel _methods = MethodChannel('signal_watch/methods');
  static const EventChannel _events = EventChannel('signal_watch/updates');

  Future<bool> requestPermission() async =>
      await _methods.invokeMethod<bool>('requestPermission') ?? false;

  Stream<NetworkSignal> get signals => _events
      .receiveBroadcastStream()
      .map((event) => NetworkSignal.fromMap(event as Map<Object?, Object?>));
}
