import 'package:flutter/foundation.dart';

import '../domain/book.dart';
import '../domain/dates.dart';
import '../domain/tax_rules.dart';
import 'jar_repository.dart';

/// Holds the open book and writes every change straight to the phone.
///
/// All the arithmetic lives in `lib/domain/`; this class only decides when to
/// save, where ids come from and what day it is.
class JarStore extends ChangeNotifier {
  JarStore(this._repository, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now,
      _data = _repository.load();

  final JarRepository _repository;
  final DateTime Function() _clock;

  AppData _data;
  AppData get data => _data;
  Book get book => _data.book;

  /// Today on the phone's own calendar.
  Day get today => Day.fromDateTime(_clock());

  bool get isPersistent => _repository.isPersistent;

  /// Set when the last write could not be stored, so the UI can say so
  /// instead of pretending the entry is safe.
  String? _saveError;
  String? get saveError => _saveError;

  int _sequence = 0;

  /// Ids only have to be unique inside one phone's book.
  String newId() {
    _sequence++;
    return 'e-${_clock().microsecondsSinceEpoch.toRadixString(36)}-$_sequence';
  }

  Future<void> _commit(AppData next) async {
    _data = next;
    notifyListeners();
    final ok = await _repository.save(next);
    final error = ok ? null : 'This phone would not store the last change.';
    if (error != _saveError) {
      _saveError = error;
      notifyListeners();
    }
  }

  Future<void> setCountry(Country country) =>
      _commit(_data.withActive(country));

  Future<void> saveEntry(Entry entry) =>
      _commit(_data.withBook(book.withEntry(entry)));

  Future<void> deleteEntry(String id) =>
      _commit(_data.withBook(book.withoutEntry(id)));

  Future<void> saveSettings(TaxSettings settings) =>
      _commit(_data.withBook(book.withSettings(settings)));

  /// Empties both books on this phone. There is no copy anywhere else, so the
  /// caller must confirm first.
  Future<void> deleteEverything() async {
    await _repository.clear();
    _data = AppData.empty();
    notifyListeners();
  }
}
