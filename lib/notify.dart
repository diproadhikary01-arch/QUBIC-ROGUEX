import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;

// URL of the Cloudflare Worker
const _workerUrl = 'https://roguex-push.diproadhikary01.workers.dev';

final _plugin = FlutterLocalNotificationsPlugin();
final List<StreamSubscription> _subs = [];
final Map<String, bool> _primed = {};
int _id = 0;

// A channel's sound cannot change after creation, so a new sound needs a new id
const _sound = RawResourceAndroidNotificationSound('msg_sound');
const _channel = AndroidNotificationChannel('msgs_tung', 'Messages',
    description: 'New message alerts',
    importance: Importance.high,
    sound: _sound);

// A call push has no "notification" part, so this runs and rings the phone
const _callId = 777;
const _callSound =
    UriAndroidNotificationSound('content://settings/system/ringtone');
const _callChannel = AndroidNotificationChannel(
    'incoming_calls', 'Incoming calls',
    description: 'Rings for a call',
    importance: Importance.max,
    sound: _callSound,
    audioAttributesUsage: AudioAttributesUsage.notificationRingtone);

@pragma('vm:entry-point')
Future<void> _onBackgroundPush(RemoteMessage m) async {
  if (m.data['kind'] != 'call') return;
  final plugin = FlutterLocalNotificationsPlugin();
  await plugin.initialize(const InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher')));
  await plugin.show(
    _callId,
    m.data['title'] ?? 'Incoming call',
    'Tap to open and answer',
    NotificationDetails(
      android: AndroidNotificationDetails(
        _callChannel.id,
        _callChannel.name,
        importance: Importance.max,
        priority: Priority.max,
        category: AndroidNotificationCategory.call,
        sound: _callSound,
        audioAttributesUsage: AudioAttributesUsage.notificationRingtone,
        fullScreenIntent: true,
        additionalFlags: Int32List.fromList([4]), // repeat the ringtone
        timeoutAfter: 45000,
      ),
    ),
  );
}

// Held so that it keeps listening
AppLifecycleListener? _resume;

Future<void> initNotifications() async {
  FirebaseMessaging.onBackgroundMessage(_onBackgroundPush);
  await _plugin.initialize(const InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher')));
  final android = _plugin.resolvePlatformSpecificImplementation<
      AndroidFlutterLocalNotificationsPlugin>();
  // The channel must exist before a push arrives while the app is closed
  await android?.createNotificationChannel(_channel);
  await android?.createNotificationChannel(_callChannel);
  // Opening the app stops the ringing; the app shows its own call screen
  await _plugin.cancel(_callId);
  _resume = AppLifecycleListener(onResume: () => _plugin.cancel(_callId));
  await android?.requestNotificationsPermission();
  // Every phone joins this topic to hear about app updates.
  // Not awaited, so a slow network cannot delay app start.
  FirebaseMessaging.instance.subscribeToTopic('updates').catchError((e) {
    debugPrint('topic failed: $e');
  });
}

/// Asks the server to notify the receivers of a message that was just saved.
Future<void> pushNotify(String messagePath) async {
  try {
    final token = await FirebaseAuth.instance.currentUser?.getIdToken();
    if (token == null) return;
    final res = await http
        .post(Uri.parse(_workerUrl),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'path': messagePath}))
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      debugPrint('push failed: ${res.statusCode} ${res.body}');
    }
  } catch (e) {
    debugPrint('push failed: $e');
  }
}

Future<void> _saveToken(String uid, String token) {
  return FirebaseFirestore.instance
      .collection('users')
      .doc(uid)
      .set({'fcmToken': token}, SetOptions(merge: true));
}

/// Call before sign out so this phone stops receiving this account's messages.
Future<void> clearPushToken() async {
  final uid = FirebaseAuth.instance.currentUser?.uid;
  if (uid == null) return;
  try {
    await FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .update({'fcmToken': FieldValue.delete()}).timeout(
            const Duration(seconds: 5));
  } catch (e) {
    debugPrint('token clear failed: $e');
  }
}

Future<void> _show(String title, String body) {
  return _plugin.show(
    _id++,
    title,
    body,
    const NotificationDetails(
      android: AndroidNotificationDetails('msgs_tung', 'Messages',
          channelDescription: 'New message alerts',
          sound: _sound,
          importance: Importance.high,
          priority: Priority.high),
    ),
  );
}

Map<String, dynamic>? _myData;

/// Chats that are muted right now. A timed mute stops counting when it ends.
Set<String> activeMutes(Map<String, dynamic>? data) {
  final until = data?['mutedUntil'];
  return {
    for (final key in List<String>.from(data?['muted'] ?? const []))
      if (until is! Map ||
          until[key] is! Timestamp ||
          (until[key] as Timestamp).toDate().isAfter(DateTime.now()))
        key
  };
}

Set<String> get mutedChats => activeMutes(_myData);

void _listen(String key, Query<Map<String, dynamic>> q, String label) {
  final me = FirebaseAuth.instance.currentUser?.uid;
  if (me == null) return; // signed out meanwhile
  _subs.add(q.snapshots().listen((s) {
    if (_primed[key] != true) {
      _primed[key] = true; // skip old messages from the first load
      return;
    }
    // In the background the server push shows it, so do not show it twice
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null && state != AppLifecycleState.resumed) return;
    for (final c in s.docChanges) {
      if (c.type != DocumentChangeType.added) continue;
      final d = c.doc.data();
      if (d == null || d['uid'] == me) continue;
      final chat = c.doc.reference.parent.parent!;
      if (mutedChats.contains(chat.parent.id == 'groups'
          ? 'groups/${chat.id}'
          : chat.id)) continue;
      if (c.doc.metadata.hasPendingWrites) continue;
      // Unsend can bring an old message back into the query
      final time = d['time'];
      if (time is Timestamp &&
          DateTime.now().difference(time.toDate()).inMinutes > 5) continue;
      final text = (d['text'] ?? '').toString();
      final type = (d['type'] ?? 'text').toString();
      final body = text.isNotEmpty
          ? text
          : (type == 'image'
              ? 'Sent a photo'
              : type == 'video'
                  ? 'Sent a video'
                  : type == 'audio'
                  ? 'Sent a voice message'
                  : 'Sent a file');
      final mentioned = (d['mentions'] as List?)?.contains(me) == true;
      _show(mentioned ? 'You were mentioned in $label' : '${d['name']} • $label',
          body);
    }
  }));
}

Future<void> startNotifications() async {
  stopNotifications();
  final u = FirebaseAuth.instance.currentUser;
  if (u == null) return;
  final db = FirebaseFirestore.instance;

  try {
    final token = await FirebaseMessaging.instance.getToken();
    if (token != null) await _saveToken(u.uid, token);
    _subs.add(FirebaseMessaging.instance.onTokenRefresh
        .listen((t) => _saveToken(u.uid, t)));
  } catch (e) {
    debugPrint('token failed: $e');
  }

  _subs.add(db.collection('users').doc(u.uid).snapshots().listen((d) {
    _myData = d.data();
  }));

  // Squad Room
  _listen(
      'squad',
      db
          .collection('chats')
          .doc('squad_room')
          .collection('messages')
          .orderBy('time', descending: true)
          .limit(1),
      'General Chat');

  // Groups I belong to
  _subs.add(db
      .collection('groups')
      .where('members', arrayContains: u.uid)
      .snapshots()
      .listen((gs) {
    for (final g in gs.docs) {
      final key = 'g_${g.id}';
      if (_primed.containsKey('sub_$key')) continue;
      _primed['sub_$key'] = true;
      _listen(
          key,
          db
              .collection('groups')
              .doc(g.id)
              .collection('messages')
              .orderBy('time', descending: true)
              .limit(1),
          (g.data()['name'] ?? 'Group').toString());
    }
  }));

  // Private chats with other users
  final QuerySnapshot<Map<String, dynamic>> users;
  try {
    users = await db.collection('users').get();
  } catch (e) {
    debugPrint('user list failed: $e');
    return;
  }
  // The player may have signed out while this was loading
  if (FirebaseAuth.instance.currentUser?.uid != u.uid) return;
  for (final o in users.docs) {
    if (o.id == u.uid) continue;
    final ids = [u.uid, o.id]..sort();
    _listen(
        'dm_${ids.join('_')}',
        db
            .collection('chats')
            .doc(ids.join('_'))
            .collection('messages')
            .orderBy('time', descending: true)
            .limit(1),
        'Message');
  }
}

void stopNotifications() {
  for (final s in _subs) {
    s.cancel();
  }
  _subs.clear();
  _primed.clear();
}
