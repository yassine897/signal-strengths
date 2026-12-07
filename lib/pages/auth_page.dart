import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bluetooth_serial/flutter_bluetooth_serial.dart';
import 'package:permission_handler/permission_handler.dart';

import '../services/auth_protocol.dart';
import '../services/bluetooth_transport.dart';
import '../services/transport.dart';
import '../services/triplet_service.dart';
import '../services/wifi_transport.dart';
import '../widgets/secure_chat.dart';

enum _ConnectionMethod { wifi, bluetooth }

class AuthPage extends StatefulWidget {
  const AuthPage({super.key});

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final TextEditingController _ipController = TextEditingController();
  final TripletService _triplets = TripletService();
  final List<String> _logs = [];
  final List<SecureChatMessage> _messages = [];

  _ConnectionMethod _method = _ConnectionMethod.wifi;
  List<BluetoothDevice> _pairedDevices = [];
  String? _selectedDevice;
  String _localIp = 'Finding address...';
  String? _errorMessage;
  AuthStatus _status = AuthStatus.notConnected;
  AuthProtocol? _protocol;
  ServerSocket? _server;
  bool _busy = false;
  bool _loadingDevices = false;
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    _loadLocalIp();
  }

  Future<void> _loadLocalIp() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
        includeLinkLocal: false,
      );
      final addresses = interfaces
          .expand((interface) => interface.addresses)
          .where((address) => !address.isLoopback)
          .toList();
      if (mounted) {
        setState(() {
          _localIp = addresses.isEmpty
              ? 'No Wi-Fi address found'
              : addresses.first.address;
        });
      }
    } on SocketException catch (error) {
      if (mounted) {
        setState(() {
          _localIp = 'Address unavailable';
          _errorMessage = 'Could not read the local IP address: $error';
        });
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _ipController.dispose();
    _server?.close();
    unawaited(_protocol?.close());
    if (_method == _ConnectionMethod.bluetooth && _busy) {
      unawaited(BluetoothServerTransport.stopListening());
    }
    super.dispose();
  }

  void _log(String entry) {
    if (!mounted) return;
    setState(() {
      _logs.add('${TimeOfDay.now().format(context)}  $entry');
      if (_logs.length > 100) _logs.removeAt(0);
    });
  }

  void _updateStatus(AuthStatus status) {
    if (!mounted) return;
    setState(() => _status = status);
  }

  void _onMessage(SecureChatMessage message) {
    if (!mounted) return;
    setState(() => _messages.add(message));
  }

  AuthProtocol _createProtocol(Transport transport) {
    final protocol = AuthProtocol(
      transport: transport,
      triplets: _triplets,
      onStatus: _updateStatus,
      onLog: _log,
      onMessage: _onMessage,
    );
    _protocol = protocol;
    return protocol;
  }

  Future<void> _connectWifi() async {
    final address = _ipController.text.trim();
    if (address.isEmpty) {
      _showError('Enter the verifier phone’s IP address.');
      return;
    }
    await _runConnection(() async {
      _log('Connecting to $address over Wi-Fi.');
      final transport = await WifiTransport.connect(address);
      await _createProtocol(transport).authenticateAsClaimant();
    });
  }

  Future<void> _waitForWifi() async {
    await _runConnection(() async {
      _log('Listening for a Wi-Fi connection on port 4040.');
      final server = await WifiTransport.listen();
      _server = server;
      final transport = await WifiTransport.accept(server);
      await server.close();
      _server = null;
      if (_disposed) {
        await transport.close();
        return;
      }
      _log('Phone connected. Starting challenge.');
      await _createProtocol(transport).authenticateAsVerifier();
    });
  }

  Future<void> _loadPairedDevices() async {
    setState(() => _loadingDevices = true);
    try {
      final statuses = await [
        Permission.bluetoothConnect,
        Permission.bluetoothScan,
        Permission.locationWhenInUse,
      ].request();
      if (statuses.values.any((status) => !status.isGranted)) {
        throw StateError('Bluetooth and location permissions are required.');
      }
      final devices = await BluetoothTransport.pairedDevices();
      if (!mounted) return;
      setState(() {
        _pairedDevices = devices;
        _selectedDevice = devices.isEmpty ? null : devices.first.address;
        _errorMessage = devices.isEmpty
            ? 'No paired devices found. Pair the phones in Android Settings.'
            : null;
      });
    } on Object catch (error) {
      if (mounted) setState(() => _errorMessage = error.toString());
    } finally {
      if (mounted) setState(() => _loadingDevices = false);
    }
  }

  Future<void> _connectBluetooth() async {
    final address = _selectedDevice;
    if (address == null) {
      _showError('Select a paired Bluetooth device first.');
      return;
    }
    await _runConnection(() async {
      _log('Connecting to paired Bluetooth device.');
      final transport = await BluetoothTransport.connect(address);
      await _createProtocol(transport).authenticateAsClaimant();
    });
  }

  Future<void> _waitForBluetooth() async {
    await _runConnection(() async {
      _log('Waiting for a paired Bluetooth device.');
      final transport = await BluetoothServerTransport.listen();
      if (_disposed) {
        await transport.close();
        return;
      }
      _log('Bluetooth phone connected. Starting challenge.');
      await _createProtocol(transport).authenticateAsVerifier();
    });
  }

  Future<void> _runConnection(Future<void> Function() action) async {
    if (_busy || _status == AuthStatus.authenticated) return;
    setState(() {
      _busy = true;
      _errorMessage = null;
      _status = AuthStatus.connecting;
      _messages.clear();
    });
    try {
      await action();
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _status = AuthStatus.failed;
          _errorMessage = _connectionError(error);
          _logs.add('Connection failed: ${_connectionError(error)}');
        });
      }
      await _protocol?.close();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _connectionError(Object error) {
    if (error is SocketException) {
      return error.message.isEmpty
          ? 'Connection failed. Check both phones are on the same network.'
          : error.message;
    }
    if (error is TimeoutException) return 'Connection timed out. Please retry.';
    return error.toString().replaceFirst('Bad state: ', '');
  }

  Future<void> _disconnect() async {
    await _protocol?.close();
    _protocol = null;
    await _server?.close();
    _server = null;
    if (!mounted) return;
    setState(() {
      _status = AuthStatus.notConnected;
      _busy = false;
      _messages.clear();
      _errorMessage = null;
    });
    _log('Disconnected. Session key cleared.');
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Color get _statusColor => switch (_status) {
    AuthStatus.notConnected => const Color(0xFF77817D),
    AuthStatus.connecting ||
    AuthStatus.challengeReceived => const Color(0xFFD87B35),
    AuthStatus.authenticated => const Color(0xFF21885F),
    AuthStatus.failed => const Color(0xFFD9473F),
  };

  String get _statusLabel => switch (_status) {
    AuthStatus.notConnected => 'NOT CONNECTED',
    AuthStatus.connecting => 'CONNECTING',
    AuthStatus.challengeReceived => 'CHALLENGE RECEIVED',
    AuthStatus.authenticated => 'AUTHENTICATED',
    AuthStatus.failed => 'FAILED',
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 700),
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(22, 18, 22, 30),
                sliver: SliverList.list(
                  children: [
                    _AuthHeader(onBack: () => Navigator.of(context).pop()),
                    const SizedBox(height: 22),
                    _LocalAddressCard(address: _localIp),
                    const SizedBox(height: 14),
                    _methodSelector(),
                    const SizedBox(height: 14),
                    if (_method == _ConnectionMethod.wifi)
                      _wifiControls()
                    else
                      _bluetoothControls(),
                    const SizedBox(height: 14),
                    _statusCard(),
                    if (_errorMessage != null) ...[
                      const SizedBox(height: 10),
                      _ErrorNotice(message: _errorMessage!),
                    ],
                    const SizedBox(height: 14),
                    _protocolLog(),
                    if (_status == AuthStatus.authenticated) ...[
                      const SizedBox(height: 14),
                      SecureChat(
                        messages: _messages,
                        onSend: (text) async {
                          final protocol = _protocol;
                          if (protocol?.sessionKey == null) {
                            throw StateError(
                              'Authentication is required before sending.',
                            );
                          }
                          await protocol!.sendChatMessage(text);
                        },
                      ),
                      const SizedBox(height: 14),
                      _DisconnectButton(onPressed: _disconnect),
                    ],
                    const SizedBox(height: 14),
                    const _LearningNote(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _methodSelector() => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: const Color(0xFFE2E8E3)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SmallLabel('CONNECTION METHOD'),
        const SizedBox(height: 10),
        SegmentedButton<_ConnectionMethod>(
          segments: const [
            ButtonSegment(
              value: _ConnectionMethod.wifi,
              icon: Icon(Icons.wifi_rounded),
              label: Text('Wi-Fi'),
            ),
            ButtonSegment(
              value: _ConnectionMethod.bluetooth,
              icon: Icon(Icons.bluetooth_rounded),
              label: Text('Bluetooth'),
            ),
          ],
          selected: {_method},
          onSelectionChanged: _busy
              ? null
              : (selection) {
                  setState(() {
                    _method = selection.first;
                    _errorMessage = null;
                  });
                  if (_method == _ConnectionMethod.bluetooth &&
                      _pairedDevices.isEmpty) {
                    _loadPairedDevices();
                  }
                },
        ),
      ],
    ),
  );

  Widget _wifiControls() => Column(
    children: [
      TextField(
        controller: _ipController,
        enabled: !_busy && _status != AuthStatus.authenticated,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: 'Other phone’s IP address',
          hintText: '192.168.1.25',
          prefixIcon: const Icon(Icons.router_rounded),
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(17),
            borderSide: const BorderSide(color: Color(0xFFE2E8E3)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(17),
            borderSide: const BorderSide(color: Color(0xFFE2E8E3)),
          ),
        ),
      ),
      const SizedBox(height: 10),
      _DarkActionButton(
        label: 'CONNECT',
        icon: Icons.link_rounded,
        busy: _busy,
        onPressed: _connectWifi,
      ),
      const SizedBox(height: 9),
      OutlinedButton.icon(
        onPressed: _busy || _status == AuthStatus.authenticated
            ? null
            : _waitForWifi,
        icon: const Icon(Icons.sensors_rounded),
        label: const Text('WAIT FOR CONNECTION'),
        style: _outlinedButtonStyle,
      ),
    ],
  );

  Widget _bluetoothControls() => Container(
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: const Color(0xFFE2E8E3)),
    ),
    child: Column(
      children: [
        Row(
          children: [
            const Expanded(child: _SmallLabel('PAIRED DEVICES')),
            IconButton(
              onPressed: _loadingDevices || _busy ? null : _loadPairedDevices,
              tooltip: 'Refresh paired devices',
              icon: _loadingDevices
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        DropdownButtonFormField<String>(
          initialValue: _selectedDevice,
          isExpanded: true,
          decoration: InputDecoration(
            hintText: 'Select a paired phone',
            filled: true,
            fillColor: const Color(0xFFF3F5F1),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(15),
              borderSide: BorderSide.none,
            ),
          ),
          items: _pairedDevices
              .map(
                (device) => DropdownMenuItem(
                  value: device.address,
                  child: Text(
                    '${device.name ?? 'Bluetooth device'} (${device.address})',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              )
              .toList(),
          onChanged: _busy
              ? null
              : (address) => setState(() => _selectedDevice = address),
        ),
        const SizedBox(height: 10),
        _DarkActionButton(
          label: 'CONNECT',
          icon: Icons.bluetooth_connected_rounded,
          busy: _busy,
          onPressed: _connectBluetooth,
        ),
        const SizedBox(height: 9),
        OutlinedButton.icon(
          onPressed: _busy || _status == AuthStatus.authenticated
              ? null
              : _waitForBluetooth,
          icon: const Icon(Icons.sensors_rounded),
          label: const Text('WAIT FOR CONNECTION'),
          style: _outlinedButtonStyle,
        ),
      ],
    ),
  );

  Widget _statusCard() => Container(
    padding: const EdgeInsets.all(17),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: const Color(0xFFE2E8E3)),
    ),
    child: Row(
      children: [
        Container(
          width: 11,
          height: 11,
          decoration: BoxDecoration(
            color: _statusColor,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 11),
        const Expanded(child: _SmallLabel('AUTHENTICATION STATUS')),
        Text(
          _statusLabel,
          style: TextStyle(
            color: _statusColor,
            fontSize: 10,
            fontWeight: FontWeight.w800,
            letterSpacing: .8,
          ),
        ),
      ],
    ),
  );

  Widget _protocolLog() => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: const Color(0xFFE9EFEB),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SmallLabel('PROTOCOL LOG'),
        const SizedBox(height: 11),
        SizedBox(
          height: 150,
          child: _logs.isEmpty
              ? const Align(
                  alignment: Alignment.topLeft,
                  child: Text(
                    'Connection and challenge steps will appear here.',
                    style: TextStyle(color: Color(0xFF77817D), fontSize: 12),
                  ),
                )
              : ListView.builder(
                  reverse: true,
                  itemCount: _logs.length,
                  itemBuilder: (context, index) {
                    final log = _logs[_logs.length - index - 1];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 7),
                      child: Text(
                        log,
                        style: const TextStyle(
                          color: Color(0xFF34463F),
                          fontSize: 11,
                          height: 1.35,
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    ),
  );
}

class _AuthHeader extends StatelessWidget {
  const _AuthHeader({required this.onBack});
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      IconButton(
        onPressed: onBack,
        tooltip: 'Back',
        icon: const Icon(Icons.arrow_back_rounded),
      ),
      Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: const Color(0xFF173B33),
          borderRadius: BorderRadius.circular(13),
        ),
        child: const Icon(Icons.shield_rounded, color: Colors.white),
      ),
      const SizedBox(width: 12),
      const Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'AUTHENTICATION',
              style: TextStyle(
                color: Color(0xFF172321),
                fontSize: 15,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.05,
              ),
            ),
            SizedBox(height: 2),
            Text(
              'CHALLENGE RESPONSE',
              style: TextStyle(
                color: Color(0xFF77817D),
                fontSize: 10,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.1,
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

class _LocalAddressCard extends StatelessWidget {
  const _LocalAddressCard({required this.address});
  final String address;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(18, 17, 18, 18),
    decoration: BoxDecoration(
      color: const Color(0xFF173B33),
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: const Color(0xFF2C5148)),
    ),
    child: Row(
      children: [
        const Icon(Icons.phone_android_rounded, color: Color(0xFFB5C9C2)),
        const SizedBox(width: 12),
        const Expanded(
          child: Text(
            'THIS PHONE’S LOCAL IP',
            style: TextStyle(
              color: Color(0xFFB5C9C2),
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.1,
            ),
          ),
        ),
        Text(
          address,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 14,
            fontWeight: FontWeight.w700,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    ),
  );
}

class _DarkActionButton extends StatelessWidget {
  const _DarkActionButton({
    required this.label,
    required this.icon,
    required this.busy,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: FilledButton.icon(
      onPressed: busy ? null : onPressed,
      icon: busy
          ? const SizedBox(
              width: 17,
              height: 17,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            )
          : Icon(icon),
      label: Text(busy ? 'CONNECTING…' : label),
      style: FilledButton.styleFrom(
        backgroundColor: const Color(0xFF173B33),
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(vertical: 17, horizontal: 18),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(19)),
        textStyle: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.1,
        ),
      ),
    ),
  );
}

class _DisconnectButton extends StatelessWidget {
  const _DisconnectButton({required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: OutlinedButton.icon(
      onPressed: onPressed,
      icon: const Icon(Icons.link_off_rounded),
      label: const Text('DISCONNECT'),
      style: OutlinedButton.styleFrom(
        foregroundColor: const Color(0xFFB43F36),
        padding: const EdgeInsets.symmetric(vertical: 15),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        side: const BorderSide(color: Color(0xFFE2BDB9)),
        textStyle: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 1,
        ),
      ),
    ),
  );
}

class _ErrorNotice extends StatelessWidget {
  const _ErrorNotice({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(13),
    decoration: BoxDecoration(
      color: const Color(0xFFFFEAE8),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: const Color(0xFFF1C7C3)),
    ),
    child: Text(
      message,
      style: const TextStyle(color: Color(0xFF9B3932), fontSize: 12),
    ),
  );
}

class _LearningNote extends StatelessWidget {
  const _LearningNote();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(13),
    decoration: BoxDecoration(
      color: const Color(0xFFE9EFEB),
      borderRadius: BorderRadius.circular(15),
    ),
    child: const Text(
      'Learning simulation only. The bundled GSM-style triplets are shared sample data and are not suitable for production security.',
      style: TextStyle(color: Color(0xFF66716D), fontSize: 11, height: 1.4),
    ),
  );
}

class _SmallLabel extends StatelessWidget {
  const _SmallLabel(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => Text(
    label,
    style: const TextStyle(
      color: Color(0xFF75807C),
      fontSize: 10,
      fontWeight: FontWeight.w700,
      letterSpacing: 1.1,
    ),
  );
}

final ButtonStyle _outlinedButtonStyle = OutlinedButton.styleFrom(
  foregroundColor: const Color(0xFF173B33),
  minimumSize: const Size.fromHeight(48),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
  side: const BorderSide(color: Color(0xFFBACBC3)),
  textStyle: const TextStyle(
    fontSize: 10,
    fontWeight: FontWeight.w700,
    letterSpacing: 1,
  ),
);
