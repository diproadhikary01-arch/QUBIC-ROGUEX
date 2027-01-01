// Puts the newest chat on top of the inbox and counts unread messages.
import 'chat_extras.dart' show isCallNote;
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

typedef _Snap = QueryDocumentSnapshot<Map<String, dynamic>>;

// Only the newest messages of each chat are looked at
const _limit = 30;

class InboxFeed extends StatefulWidget {
  final String me;
  final List<_Snap> users;
  final Widget Function(List<_Snap> users, Map<String, String> unread) builder;

  const InboxFeed({
    required this.me,
    required this.users,
    required this.builder,
    super.key,
  });

  @override
  State<InboxFeed> createState() => _InboxFeedState();
}

class _InboxFeedState extends State<InboxFeed> {
  final List<StreamSubscription<dynamic>> _subs = [];
  final Set<String> _watched = {};
  final Map<String, List<Map<String, dynamic>>> _messages = {};
  final Map<String, Timestamp> _seen = {};
  // Counts wait for the "seen" data, so they do not flash on start
  final Set<String> _seenLoaded = {};

  @override
  void initState() {
    super.initState();
    _watch();
  }

  @override
  void didUpdateWidget(InboxFeed oldWidget) {
    super.didUpdateWidget(oldWidget);
    _watch();
  }

  void _watch() {
    for (final user in widget.users) {
      final uid = user.id;
      if (!_watched.add(uid)) continue;
      final ids = [widget.me, uid]..sort();
      final chat =
          FirebaseFirestore.instance.collection('chats').doc(ids.join('_'));

      _subs.add(chat
          .collection('messages')
          .orderBy('time', descending: true)
          .limit(_limit)
          .snapshots()
          .listen((s) {
        if (mounted) {
          setState(() => _messages[uid] = [
                for (final d in s.docs)
                  if (!isCallNote(d.data())) d.data()
              ]);
        }
      }, onError: (_) {}));

      _subs.add(chat.collection('meta').doc('state').snapshots().listen((s) {
        final seen = s.data()?['seen'];
        final mine = seen is Map ? seen[widget.me] : null;
        final at = mine is Map ? mine['at'] : null;
        if (mounted) {
          setState(() {
            _seenLoaded.add(uid);
            if (at is Timestamp) _seen[uid] = at;
          });
        }
      }, onError: (_) {
        if (mounted) setState(() => _seenLoaded.add(uid));
      }));
    }
  }

  // A message just sent has no server time yet, so it counts as now
  int _time(Map<String, dynamic> m) {
    final t = m['time'];
    return t is Timestamp
        ? t.microsecondsSinceEpoch
        : DateTime.now().microsecondsSinceEpoch;
  }

  int _lastTime(String uid) {
    final list = _messages[uid];
    return list == null || list.isEmpty ? 0 : _time(list.first);
  }

  /// Messages from [uid] that are newer than what I saw or answered.
  String _unread(String uid) {
    if (!_seenLoaded.contains(uid)) return '';
    final seen = _seen[uid]?.microsecondsSinceEpoch ?? 0;
    var count = 0;
    for (final m in _messages[uid] ?? const <Map<String, dynamic>>[]) {
      // Newest first: stop at my own reply or at a seen message
      if (m['uid'] == widget.me || _time(m) <= seen) break;
      count++;
    }
    if (count == 0) return '';
    return count >= _limit ? '$_limit+' : '$count';
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final position = {
      for (var i = 0; i < widget.users.length; i++) widget.users[i].id: i
    };
    final order = [...widget.users];
    order.sort((a, b) {
      final byTime = _lastTime(b.id).compareTo(_lastTime(a.id));
      return byTime != 0 ? byTime : position[a.id]!.compareTo(position[b.id]!);
    });
    return widget.builder(
      order,
      {for (final u in widget.users) u.id: _unread(u.id)},
    );
  }
}

/// The blue circle with the number of new messages.
class UnreadCount extends StatelessWidget {
  final String text;

  const UnreadCount(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    if (text.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(left: 8, right: 4),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      constraints: const BoxConstraints(minWidth: 24),
      decoration: BoxDecoration(
        color: const Color(0xFF1E90FF),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w800,
          color: Colors.white,
        ),
      ),
    );
  }
}
