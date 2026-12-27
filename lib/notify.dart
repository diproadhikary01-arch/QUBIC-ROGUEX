import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;

// Cloudflare Worker-er URL ekhane boshao
const _workerUrl = 'https://roguex-push.diproadhikary01.workers.dev';

final _plugin = FlutterLocalNotificationsPlugin();
final List<StreamSubscription> _subs = [];
final Map<String, bool> _primed = {};
int _id = 0;

const _channel = AndroidNotificationChannel('msgs', 'Messages',
    description: 'New message alerts', importance: Importance.high);

Future<void> initNotifications() async {
  await _plugin.initialize(const InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher')));
  final android = _plugin.resolvePlatformSpecificImplementation<
      AndroidFlutterLocalNotificationsPlugin>();
  // The channel must exist before a push arrives while the app is closed
  await android?.createNotificationChannel(_channel);
  await android?.requestNotificationsPermission();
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
      android: AndroidNotificationDetails('msgs', 'Messages',
          channelDescription: 'New message alerts',
          importance: Importance.high,
          priority: Priority.high),
    ),
  );
}

void _listen(String key, Query<Map<String, dynamic>> q, String label) {
  final me = FirebaseAuth.instance.currentUser!.uid;
  _subs.add(q.snapshots().listen((s) {
    if (_primed[key] != true) {
      _primed[key] = true; // প্রথম লোডের পুরনো মেসেজ বাদ
      return;
    }
    // In the background the server push shows it, so do not show it twice
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null && state != AppLifecycleState.resumed) return;
    for (final c in s.docChanges) {
      if (c.type != DocumentChangeType.added) continue;
      final d = c.doc.data();
      if (d == null || d['uid'] == me) continue;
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

  // Squad Room
  _listen(
      'squad',
      db
          .collection('chats')
          .doc('squad_room')
          .collection('messages')
          .orderBy('time', descending: true)
          .limit(1),
      'Squad Room');

  // নিজের গ্রুপগুলো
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

  // ব্যক্তিগত চ্যাট: অন্য ইউজারদের সাথে
  final users = await db.collection('users').get();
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
