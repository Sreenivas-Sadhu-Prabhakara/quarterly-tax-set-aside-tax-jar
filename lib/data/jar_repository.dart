import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/book.dart';

/// Reads and writes everything to the phone's own storage: one JSON document
/// under one key. No server, no sync; nothing in this class opens a socket.
class JarRepository {
  JarRepository(SharedPreferences prefs) : _prefs = prefs;

  /// For a phone that would not hand over its storage, and for tests. The app
  /// still runs and still adds up; it cannot keep anything, and says so.
  JarRepository.unavailable() : _prefs = null;

  /// Versioned, so a future format change can migrate instead of guessing.
  static const String storageKey = 'taxjar.data.v1';

  final SharedPreferences? _prefs;

  bool get isPersistent => _prefs != null;

  /// A missing, empty or corrupt document opens as an empty jar rather than
  /// an error the user cannot act on.
  AppData load() {
    final raw = _prefs?.getString(storageKey);
    if (raw == null || raw.isEmpty) return AppData.empty();
    try {
      return AppData.fromJson(jsonDecode(raw) as Object?);
    } on FormatException {
      return AppData.empty();
    }
  }

  /// Returns false if the platform refused to store it.
  Future<bool> save(AppData data) async {
    final prefs = _prefs;
    if (prefs == null) return false;
    return prefs.setString(storageKey, jsonEncode(data.toJson()));
  }

  Future<bool> clear() async => await _prefs?.remove(storageKey) ?? true;
}
