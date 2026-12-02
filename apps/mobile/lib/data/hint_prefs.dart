import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// What happened to one hint, kept on the phone.
class HintState {
  const HintState({this.shown = 0, this.dismissed = false, this.learned = false});

  /// How many times the hint was put on the screen.
  final int shown;

  /// The person closed it: never show it again.
  final bool dismissed;

  /// The person did what it teaches: never show it again.
  final bool learned;

  HintState copyWith({int? shown, bool? dismissed, bool? learned}) => HintState(
        shown: shown ?? this.shown,
        dismissed: dismissed ?? this.dismissed,
        learned: learned ?? this.learned,
      );

  Map<String, Object> toJson() => <String, Object>{'shown': shown, 'dismissed': dismissed, 'learned': learned};

  static HintState fromJson(Object? j) {
    if (j is! Map) {
      return const HintState();
    }
    final Object? shown = j['shown'];
    return HintState(
      shown: shown is int ? shown : 0,
      dismissed: j['dismissed'] == true,
      learned: j['learned'] == true,
    );
  }
}

abstract class HintRepository {
  Future<Map<String, HintState>> load();
  Future<void> save(Map<String, HintState> states);
}

class SharedPrefsHintRepository implements HintRepository {
  static const String _key = 'opengym-hints';

  @override
  Future<Map<String, HintState>> load() async {
    final SharedPreferences p = await SharedPreferences.getInstance();
    final String? raw = p.getString(_key);
    if (raw == null) {
      return <String, HintState>{};
    }
    final Object? data = jsonDecode(raw);
    if (data is! Map) {
      return <String, HintState>{};
    }
    return <String, HintState>{for (final MapEntry<dynamic, dynamic> e in data.entries) '${e.key}': HintState.fromJson(e.value)};
  }

  @override
  Future<void> save(Map<String, HintState> states) async {
    final SharedPreferences p = await SharedPreferences.getInstance();
    await p.setString(_key, jsonEncode(<String, Object>{for (final MapEntry<String, HintState> e in states.entries) e.key: e.value.toJson()}));
  }
}

class InMemoryHintRepository implements HintRepository {
  Map<String, HintState> states = <String, HintState>{};

  @override
  Future<Map<String, HintState>> load() async => Map<String, HintState>.of(states);

  @override
  Future<void> save(Map<String, HintState> s) async => states = Map<String, HintState>.of(s);
}
