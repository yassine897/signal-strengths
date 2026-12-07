import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'models/network_signal.dart';
import 'pages/auth_page.dart';
import 'services/signal_monitoring_service.dart';
import 'widgets/signal_bars.dart';

void main() => runApp(const SignalApp());

class SignalApp extends StatelessWidget {
  const SignalApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Signal Watch',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: const Color(0xFFF3F5F1),
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF167D65)),
      textTheme: const TextTheme(
        titleLarge: TextStyle(
          color: Color(0xFF172321),
          fontSize: 20,
          fontWeight: FontWeight.w700,
          letterSpacing: 0,
        ),
      ),
    ),
    home: const SignalHomePage(),
  );
}

class SignalHomePage extends StatefulWidget {
  const SignalHomePage({super.key});

  @override
  State<SignalHomePage> createState() => _SignalHomePageState();
}

class _SignalHomePageState extends State<SignalHomePage> {
  final SignalMonitoringService _service = SignalMonitoringService();
  StreamSubscription<NetworkSignal>? _subscription;
  NetworkSignal? _signal;
  String? _notice;
  bool _isLoading = true;
  bool _isSupported = true;

  @override
  void initState() {
    super.initState();
    _startMonitoring();
  }

  Future<void> _startMonitoring() async {
    await _subscription?.cancel();
    _subscription = null;

    setState(() {
      _signal = null;
      _isLoading = true;
      _notice = null;
      _isSupported = true;
    });

    try {
      final granted = await _service.requestPermission();
      if (!mounted) return;

      if (!granted) {
        setState(() {
          _isSupported = false;
          _notice = 'Grant phone permission to read mobile signal strength.';
          _isLoading = false;
        });
        return;
      }

      _subscription = _service.signals.listen(
        (signal) {
          if (!mounted) return;
          setState(() {
            _signal = signal;
            _notice = signal.message;
            _isLoading = false;
          });
        },
        onError: (Object error) {
          if (!mounted) return;
          setState(() {
            _notice = 'Signal readings are unavailable on this device.';
            _isLoading = false;
          });
        },
      );
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() {
        _isSupported = error.code != 'unsupported';
        _notice = error.message ?? 'Signal monitoring is unavailable.';
        _isLoading = false;
      });
    } on MissingPluginException {
      if (!mounted) return;
      setState(() {
        _isSupported = false;
        _notice = 'Live signal readings are available on Android only.';
        _isLoading = false;
      });
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final signal = _signal;
    final signalColor = signal?.qualityColor ?? const Color(0xFF167D65);
    return Scaffold(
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
                      _TopBar(onRefresh: _startMonitoring),
                      const SizedBox(height: 32),
                      _SignalPanel(
                        signal: signal,
                        color: signalColor,
                        isLoading: _isLoading,
                      ),
                      if (_notice != null) ...[
                        const SizedBox(height: 14),
                        _Notice(
                          message: _notice!,
                          supported: _isSupported,
                          onRetry: _startMonitoring,
                        ),
                      ],
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Expanded(
                            child: _MetricTile(
                              label: 'SIGNAL LEVEL',
                              value: signal?.dbm == null
                                  ? '--'
                                  : '${signal!.dbm} dBm',
                              icon: Icons.graphic_eq_rounded,
                              accent: const Color(0xFF167D65),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _MetricTile(
                              label: 'STRENGTH',
                              value: signal?.dbm == null
                                  ? '--'
                                  : '${signal!.percentage}%',
                              icon: Icons.bolt_rounded,
                              accent: const Color(0xFFD87B35),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      _DetailsPanel(signal: signal),
                      const SizedBox(height: 14),
                      _AuthenticationButton(
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const AuthPage(),
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 18),
                      const _Footnote(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AuthenticationButton extends StatelessWidget {
  const _AuthenticationButton({required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: FilledButton.icon(
      onPressed: onPressed,
      icon: const Icon(Icons.shield_rounded),
      label: const Text('AUTHENTICATION'),
      style: FilledButton.styleFrom(
        backgroundColor: const Color(0xFF173B33),
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(vertical: 19, horizontal: 18),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        textStyle: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.1,
        ),
      ),
    ),

    

  );
  
  
  
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.onRefresh});
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: const Color(0xFF173B33),
          borderRadius: BorderRadius.circular(13),
        ),
        child: const Icon(Icons.cell_tower_rounded, color: Colors.white),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'SIGNAL WATCH',
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontSize: 15, letterSpacing: 1.1),
            ),
            const SizedBox(height: 2),
            const Text(
              'NETWORK MONITOR',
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
      IconButton(
        onPressed: onRefresh,
        tooltip: 'Reconnect to signal monitor',
        icon: const Icon(Icons.refresh_rounded),
      ),
    ],
  );
}

class _SignalPanel extends StatelessWidget {
  const _SignalPanel({
    required this.signal,
    required this.color,
    required this.isLoading,
  });
  final NetworkSignal? signal;
  final Color color;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final available = signal?.dbm != null;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 24),
      decoration: BoxDecoration(
        color: const Color(0xFF173B33),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFF2C5148)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'CURRENT CONNECTION',
                  style: TextStyle(
                    color: Color(0xFFB5C9C2),
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.25,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFF285348),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: isLoading
                            ? Colors.amber
                            : const Color(0xFF78D9A5),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      isLoading ? 'CONNECTING' : 'LIVE',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 9,
                        fontWeight: FontWeight.w700,
                        letterSpacing: .7,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 26),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      signal?.connectionName ?? 'Waiting for signal',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 23,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      signal?.technology ?? 'NETWORK NOT DETECTED',
                      style: const TextStyle(
                        color: Color(0xFFB5C9C2),
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        letterSpacing: .9,
                      ),
                    ),
                  ],
                ),
              ),
              SignalBars(
                bars: available ? signal!.bars : 0,
                color: available ? color : const Color(0xFF70827D),
                barWidth: 12,
                maxHeight: 55,
              ),
            ],
          ),
          const SizedBox(height: 23),
          const Divider(color: Color(0xFF31534A), height: 1),
          const SizedBox(height: 20),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                available ? '${signal!.dbm}' : '--',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 48,
                  height: 1,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(left: 8, bottom: 5),
                child: Text(
                  'dBm',
                  style: TextStyle(
                    color: Color(0xFFB5C9C2),
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const Spacer(),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    available ? signal!.quality : 'No Signal',
                    style: TextStyle(
                      color: available ? color : Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    available
                        ? '${signal!.percentage}% strength'
                        : 'No reading',
                    style: const TextStyle(
                      color: Color(0xFFB5C9C2),
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.label,
    required this.value,
    required this.icon,
    required this.accent,
  });
  final String label;
  final String value;
  final IconData icon;
  final Color accent;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 112),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: const Color(0xFFE2E8E3)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 17, color: accent),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Color(0xFF75807C),
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                  letterSpacing: .8,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 17),
        Text(
          value,
          style: const TextStyle(
            color: Color(0xFF172321),
            fontSize: 22,
            fontWeight: FontWeight.w700,
            letterSpacing: 0,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    ),
  );
}

class _DetailsPanel extends StatelessWidget {
  const _DetailsPanel({required this.signal});
  final NetworkSignal? signal;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(17, 15, 17, 15),
    decoration: BoxDecoration(
      color: const Color(0xFFE9EFEB),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      children: [
        _DetailRow(
          icon: signal?.source == SignalSource.wifi
              ? Icons.wifi_rounded
              : Icons.sim_card_rounded,
          label: 'Signal source',
          value: signal?.source.label ?? 'Not connected',
        ),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Divider(height: 1, color: Color(0xFFD6DFD9)),
        ),
        _DetailRow(
          icon: Icons.signal_cellular_alt_rounded,
          label: 'Network type',
          value: signal?.technology ?? '--',
        ),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Divider(height: 1, color: Color(0xFFD6DFD9)),
        ),
        _DetailRow(
          icon: Icons.update_rounded,
          label: 'Last update',
          value: signal?.updatedAtLabel ?? 'Waiting for reading',
        ),
      ],
    ),
  );
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.icon,
    required this.label,
    required this.value,
  });
  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 17, color: const Color(0xFF557067)),
      const SizedBox(width: 10),
      Expanded(
        child: Text(
          label,
          style: const TextStyle(fontSize: 12, color: Color(0xFF66716D)),
        ),
      ),
      Flexible(
        child: Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.right,
          style: const TextStyle(
            color: Color(0xFF263732),
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    ],
  );
}

class _Notice extends StatelessWidget {
  const _Notice({
    required this.message,
    required this.supported,
    required this.onRetry,
  });
  final String message;
  final bool supported;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
    decoration: BoxDecoration(
      color: const Color(0xFFFFF1DF),
      borderRadius: BorderRadius.circular(13),
      border: Border.all(color: const Color(0xFFF1D6B2)),
    ),
    child: Row(
      children: [
        const Icon(
          Icons.info_outline_rounded,
          size: 18,
          color: Color(0xFF9A5A1C),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            message,
            style: const TextStyle(color: Color(0xFF764B22), fontSize: 12),
          ),
        ),
        if (supported)
          IconButton(
            onPressed: onRetry,
            tooltip: 'Try again',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.refresh_rounded, size: 19),
          ),
      ],
    ),
  );
}

class _Footnote extends StatelessWidget {
  const _Footnote();

  @override
  Widget build(BuildContext context) => const Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(Icons.shield_outlined, size: 16, color: Color(0xFF73807B)),
      SizedBox(width: 8),
      Expanded(
        child: Text(
          'Readings come from Android system signal APIs. Device and carrier support can affect availability.',
          style: TextStyle(color: Color(0xFF73807B), fontSize: 11, height: 1.4),
        ),
      ),
    ],
  );
}
