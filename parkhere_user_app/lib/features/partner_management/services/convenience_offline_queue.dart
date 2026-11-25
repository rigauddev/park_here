import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Lightweight offline queue for the POS. It stores only command metadata and
/// product ids; no card, CVV or other payment credential is persisted.
class ConvenienceOfflineQueue {
  static const _key = 'servicehub_convenience_offline_queue';

  Future<List<Map<String, dynamic>>> read() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList(_key) ?? const [])
        .map((value) => jsonDecode(value))
        .whereType<Map>()
        .map((value) => Map<String, dynamic>.from(value))
        .toList();
  }

  Future<void> enqueue(Map<String, dynamic> payload) async {
    final prefs = await SharedPreferences.getInstance();
    final queue = await read();
    queue.add({
      'queued_at': DateTime.now().toUtc().toIso8601String(),
      ...payload,
    });
    await prefs.setStringList(_key, queue.map(jsonEncode).toList());
  }

  Future<void> replace(List<Map<String, dynamic>> queue) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_key, queue.map(jsonEncode).toList());
  }
}
