import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client.dart';
import 'scoring_results.dart';

/// One phone scores a match at a time. The server decides who that is; this
/// remembers what it answered.
abstract final class ScoringLock {
  static String _device = '';
  static final Map<String, int> _epochs = {};
  static final Set<String> _current = {};

  /// Open matches this person may score; null until the server has answered.
  static final ValueNotifier<Set<String>?> mine = ValueNotifier(null);

  static bool? mayScore(String matchId) => mine.value?.contains(matchId);

  /// A number for this installation, so one account cannot score the same
  /// match on two phones.
  static Future<String> deviceId() async {
    if (_device.isNotEmpty) return _device;
    final prefs = await SharedPreferences.getInstance();
    var id = prefs.getString('scoring_device') ?? '';
    if (id.isEmpty) {
      final random = Random.secure();
      id = List.generate(4, (_) => random.nextInt(0x7fffffff).toRadixString(36)).join();
      await prefs.setString('scoring_device', id);
    }
    return _device = id;
  }

  /// The number to send with each save, or null while this phone is not scoring.
  static int? epochOf(String matchId) => _epochs[matchId];

  static Future<LockResult> acquire(
    ApiClient client,
    String matchId, {
    bool takeOver = false,
  }) async {
    final result = await client.lockMatch(
      matchId,
      await deviceId(),
      takeOver: takeOver,
    );
    if (result.granted) {
      _epochs[matchId] = result.epoch;
    } else if (result.state != ScoringLockState.offline) {
      release(matchId);
    }
    return result;
  }

  /// This phone has every ball of the match, so it may go on without asking.
  static bool isCurrent(String matchId) => _current.contains(matchId);
  static void markCurrent(String matchId) => _current.add(matchId);

  static void release(String matchId) {
    _epochs.remove(matchId);
    _current.remove(matchId);
  }

  static Future<void> refreshMine(ApiClient client) async {
    final ids = await client.scorableMatches();
    if (ids != null) mine.value = ids;
  }

  static void addMine(String matchId) => mine.value = {...?mine.value, matchId};

  /// Another person may sign in on this phone.
  static void clear() {
    _epochs.clear();
    _current.clear();
    mine.value = null;
  }
}
