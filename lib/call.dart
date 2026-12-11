import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:url_launcher/url_launcher.dart';

final navigatorKey = GlobalKey<NavigatorState>();

Future<void> setupCalls() async {}

Future<void> startCalls() async {}

Future<void> stopCalls() async {}

Future<void> placeCall(
    BuildContext context, String otherUid, String otherName, bool video) async {
  final me = FirebaseAuth.instance.currentUser!;
  final ids = [me.uid, otherUid]..sort();
  final chatId = ids.join('_');
  final room =
      'roguex${DateTime.now().millisecondsSinceEpoch}${me.uid.substring(0, 4)}';
  final config = video
      ? '#config.prejoinPageEnabled=false'
      : '#config.startWithVideoMuted=true&config.prejoinPageEnabled=false';
  final url = 'https://meet.jit.si/$room$config';
  final who = me.displayName ?? 'Player';

  await FirebaseFirestore.instance
      .collection('chats')
      .doc(chatId)
      .collection('messages')
      .add({
    'text': '',
    'type': 'video',
    'url': url,
    'fileName': video
        ? '$who started a video call. Tap to join'
        : '$who started a voice call. Tap to join',
    'uid': me.uid,
    'name': who,
    'time': FieldValue.serverTimestamp(),
  });

  final ok =
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open the call. Install Jitsi Meet.')));
  }
}

List<Widget> callButtons(String uid, String name) => [
      Builder(
          builder: (c) => IconButton(
              icon: const Icon(Icons.call, color: Color(0xFF1E90FF)),
              onPressed: () => placeCall(c, uid, name, false))),
      Builder(
          builder: (c) => IconButton(
              icon: const Icon(Icons.videocam, color: Color(0xFF1E90FF)),
              onPressed: () => placeCall(c, uid, name, true))),
    ];
