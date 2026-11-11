import 'package:flutter/material.dart';

enum SignalSource { mobile, wifi, unavailable }

extension SignalSourceLabel on SignalSource {
  String get label => switch (this) {
    SignalSource.mobile => 'Mobile network',
    SignalSource.wifi => 'Wi-Fi',
    SignalSource.unavailable => 'Unavailable',
  };
}

class NetworkSignal {
  const NetworkSignal({
    required this.source,
    required this.technology,
    required this.dbm,
    required this.message,
    required this.updatedAt,
  });

  final SignalSource source;
  final String technology;
  final int? dbm;
  final String? message;
  final DateTime updatedAt;

  factory NetworkSignal.fromMap(Map<Object?, Object?> map) {
    final sourceValue = map['source'];
    final source = switch (sourceValue) {
      String sourceString => switch (sourceString.toLowerCase()) {
        'wifi' || 'wi-fi' => SignalSource.wifi,
        'mobile' || 'cellular' || 'cellular network' => SignalSource.mobile,
        _ => SignalSource.unavailable,
      },
      SignalSource signalSource => signalSource,
      _ => SignalSource.unavailable,
    };

    final rawDbm = map['dbm'];
    int? parsedDbm;
    if (rawDbm is num) {
      parsedDbm = rawDbm.toInt();
    } else if (rawDbm is String) {
      parsedDbm = int.tryParse(rawDbm.trim());
    }

    final technologyValue = map['technology'];
    final technology = technologyValue is String && technologyValue.trim().isNotEmpty
        ? technologyValue
        : 'Unknown network';

    final messageValue = map['message'];

    return NetworkSignal(
      source: source,
      technology: technology,
      dbm: parsedDbm != null && parsedDbm > -200 ? parsedDbm : null,
      message: messageValue is String ? messageValue : null,
      updatedAt: DateTime.now(),
    );
  }

  String get connectionName => switch (source) {
    SignalSource.wifi => 'Wi-Fi',
    SignalSource.mobile => 'Mobile data',
    SignalSource.unavailable => 'No connection',
  };

  int get percentage {
    if (dbm == null) return 0;
    return (((dbm! + 120) / 70) * 100).round().clamp(0, 100);
  }

  int get bars {
    if (dbm == null) return 0;
    if (percentage >= 80) return 5;
    if (percentage >= 60) return 4;
    if (percentage >= 40) return 3;
    if (percentage >= 20) return 2;
    return 1;
  }

  String get quality {
    if (dbm == null) return 'No Signal';
    if (percentage >= 80) return 'Excellent';
    if (percentage >= 60) return 'Good';
    if (percentage >= 40) return 'Fair';
    return 'Weak';
  }

  Color get qualityColor {
    if (dbm == null) return const Color(0xFF77817D);
    if (percentage >= 60) return const Color(0xFF78D9A5);
    if (percentage >= 40) return const Color(0xFFF2C36B);
    return const Color(0xFFF08A68);
  }

  String get updatedAtLabel {
    final hour = updatedAt.hour.toString().padLeft(2, '0');
    final minute = updatedAt.minute.toString().padLeft(2, '0');
    final second = updatedAt.second.toString().padLeft(2, '0');
    return '$hour:$minute:$second';
  }
}
