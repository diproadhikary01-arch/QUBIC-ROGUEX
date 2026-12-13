import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

final _plugin = FlutterLocalNotificationsPlugin();
final List<StreamSubscription> _subs = [];
final Map<String, bool> _primed = {};
int _id = 0;

Future<void> initNotifications() async {
  await _plugin.initialize(const InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher')));
  await _plugin
      .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>()
      ?.requestNotificationsPermission();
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
    for (final c in s.docChanges) {
      if (c.type != DocumentChangeType.added) continue;
      final d = c.doc.data();
      if (d == null || d['uid'] == me) continue;
      if (c.doc.metadata.hasPendingWrites) continue;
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
