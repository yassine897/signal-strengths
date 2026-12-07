import 'dart:math';

import 'package:flutter/services.dart';

class Triplet {
  const Triplet({required this.rand, required this.kc, required this.sres});

  final String rand;
  final String kc;
  final String sres;

  static final RegExp _randPattern = RegExp(r'^[0-9A-Fa-f]{32}$');
  static final RegExp _kcPattern = RegExp(r'^[0-9A-Fa-f]{16}$');
  static final RegExp _sresPattern = RegExp(r'^[0-9A-Fa-f]{8}$');

  static Triplet? parse(String line) {
    final fields = line.split(',').map((field) => field.trim()).toList();
    if (fields.length != 3 ||
        !_randPattern.hasMatch(fields[0]) ||
        !_kcPattern.hasMatch(fields[1]) ||
        !_sresPattern.hasMatch(fields[2])) {
      return null;
    }
    return Triplet(
      rand: fields[0].toUpperCase(),
      kc: fields[1].toUpperCase(),
      sres: fields[2].toUpperCase(),
    );
  }
}

class TripletService {
  static const String assetPath = 'assets/triplets.txt';

  final Random _random = Random.secure();
  List<Triplet>? _triplets;
  String? _lastRand;

  Future<List<Triplet>> load() async {
    final cached = _triplets;
    if (cached != null) return cached;

    final contents = await rootBundle.loadString(assetPath);
    final parsed = contents
        .split(RegExp(r'\r?\n'))
        .where((line) => line.trim().isNotEmpty)
        .map(Triplet.parse)
        .whereType<Triplet>()
        .toList(growable: false);
    if (parsed.isEmpty) {
      throw const FormatException('No valid triplets are available.');
    }
    _triplets = parsed;
    return parsed;
  }

  Future<Triplet> selectRandom() async {
    final triplets = await load();
    final available = triplets
        .where((triplet) => triplet.rand != _lastRand)
        .toList();
    final selected = available[_random.nextInt(available.length)];
    _lastRand = selected.rand;
    return selected;
  }

  Future<Triplet?> findByRand(String rand) async {
    final triplets = await load();
    for (final triplet in triplets) {
      if (triplet.rand.toUpperCase() == rand.toUpperCase()) return triplet;
    }
    return null;
  }
}
