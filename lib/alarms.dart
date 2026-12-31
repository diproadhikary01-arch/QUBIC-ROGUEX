// Sets an alarm on this phone for every match of my private groups.
import 'dart:async';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

typedef _Docs = List<QueryDocumentSnapshot<Map<String, dynamic>>>;

const _tag = 'match:'; // marks our alarms among other notifications
// A channel's sound cannot change after creation, so a new sound needs a new id
const _channel = 'match_alarm_voice';

final _plugin = FlutterLocalNotificationsPlugin();
final List<StreamSubscription<dynamic>> _subs = [];
Map<String, String>? _groups; // my groups: id and name
_Docs? _matches;
bool _complete = false; // the list came from the server, not only the phone
Future<void> _work = Future.value();

/// Keeps the alarms of this phone the same as the schedule.
Future<void> startAlarms() async {
  _unlisten();
  final me = FirebaseAuth.instance.currentUser?.uid;
  if (me == null) return;
  final db = FirebaseFirestore.instance;

  _subs.add(db
      .collection('groups')
      .where('members', arrayContains: me)
      .snapshots()
      .listen((s) {
    _groups = {
      for (final d in s.docs) d.id: (d.data()['name'] ?? 'Group').toString()
    };
    _sync();
  }, onError: (_) {}));

  _subs.add(db
      .collection('schedule')
      .where('at', isGreaterThan: Timestamp.now())
      .snapshots(includeMetadataChanges: true)
      .listen((s) {
    _matches = s.docs;
    _complete = !s.metadata.isFromCache;
    _sync();
  }, onError: (_) {}));
}

void _unlisten() {
  for (final s in _subs) {
    s.cancel();
  }
  _subs.clear();
  _groups = null;
  _matches = null;
}

/// Call on sign out: removes the alarms that have not rung yet.
Future<void> stopAlarms() async {
  _unlisten();
  try {
    for (final p in await _plugin.pendingNotificationRequests()) {
      if (p.payload?.startsWith(_tag) == true) await _plugin.cancel(p.id);
    }
  } catch (e) {
    debugPrint('alarm cancel failed: $e');
  }
}

// One change at a time
void _sync() {
  _work = _work.then((_) => _apply()).catchError((e) {
    debugPrint('alarm failed: $e');
  });
}

// The same match always gets the same number
int _idOf(String key) {
  var h = 0x811c9dc5;
  for (final c in key.codeUnits) {
    h = ((h ^ c) * 0x01000193) & 0xffffffff;
  }
  return (h & 0x3fffffff) | 0x40000000;
}

Future<void> _apply() async {
  final groups = _groups;
  final matches = _matches;
  if (groups == null || matches == null) return;

  final pending = {
    for (final p in await _plugin.pendingNotificationRequests())
      if (p.payload?.startsWith(_tag) == true) p.id: p.payload!
  };
  final wanted = <int>{};

  for (final d in matches) {
    final m = d.data();
    final group = groups[m['group']];
    final at = m['at'];
    if (group == null || at is! Timestamp) continue;
    final time = at.toDate();
    if (time.isBefore(DateTime.now().add(const Duration(seconds: 5)))) {
      continue;
    }
    final title = (m['title'] ?? 'Match').toString();
    final id = _idOf(d.id);
    final payload = '$_tag${d.id}:${at.seconds}:$_channel:$title';
    wanted.add(id);
    if (pending[id] == payload) continue;

    await _plugin.zonedSchedule(
      id,
      '⏰ $title',
      'Match time!  •  $group',
      tz.TZDateTime.from(time, tz.UTC),
      NotificationDetails(
        android: AndroidNotificationDetails(
          _channel,
          'Match alarm',
          channelDescription: 'Rings when a match of your group starts',
          icon: '@mipmap/ic_launcher',
          importance: Importance.max,
          priority: Priority.max,
          category: AndroidNotificationCategory.alarm,
          // Uses the alarm sound and volume, so it rings on silent too
          audioAttributesUsage: AudioAttributesUsage.alarm,
          // A voice that says "Match time"
          sound: const RawResourceAndroidNotificationSound('match_time'),
          additionalFlags: Int32List.fromList(<int>[4]), // repeat the sound
          timeoutAfter: 60000,
          actions: const [
            AndroidNotificationAction('stop', 'Stop', cancelNotification: true),
          ],
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.alarmClock,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      payload: payload,
    );
  }

  // Deleted matches ring no more
  if (!_complete) return;
  for (final id in pending.keys) {
    if (!wanted.contains(id)) await _plugin.cancel(id);
  }
}
