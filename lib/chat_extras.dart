// Reply, seen, typing and pinned message for every chat.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

const _blue = Color(0xFF1E90FF);

/// Short text of a message, used by reply and pin.
String previewText(Map<String, dynamic> m) {
  final text = (m['text'] ?? '').toString().replaceAll('\n', ' ').trim();
  if (text.isNotEmpty) {
    return text.length > 80 ? '${text.substring(0, 80)}...' : text;
  }
  final type = (m['type'] ?? '').toString();
  if (type == 'image') return 'Photo';
  if (type == 'video') return 'Video';
  if (type == 'audio') return 'Voice message';
  return 'File';
}

/// The "call started" messages are only for the push, so they are not shown.
bool isCallNote(Map<String, dynamic> m) {
  final text = (m['text'] ?? '').toString();
  return text.startsWith('📞 Voice call started') ||
      text.startsWith('📹 Video call started');
}

/// Short name of a call, as this player sees it.
String callLabel(Map<String, dynamic> m) {
  final video = (m['text'] ?? '').toString().startsWith('📹');
  final kind = video ? 'video' : 'audio';
  final mine = m['uid'] == FirebaseAuth.instance.currentUser?.uid;
  if (m['missed'] == true && !mine) return 'Missed $kind call';
  final name = video ? 'Video call' : 'Audio call';
  return m['missed'] == true ? '$name • No answer' : name;
}

/// For the Inbox: a call message with the short name as its text.
Map<String, dynamic> shortCall(Map<String, dynamic> m) {
  if (!isCallNote(m)) return m;
  final icon = (m['text'] ?? '').toString().startsWith('📹') ? '📹' : '📞';
  return {...m, 'text': '$icon ${callLabel(m)}'};
}

/// The small line for a call inside a chat.
class CallNote extends StatelessWidget {
  final Map<String, dynamic> m;

  const CallNote(this.m, {super.key});

  @override
  Widget build(BuildContext context) {
    final video = (m['text'] ?? '').toString().startsWith('📹');
    final mine = m['uid'] == FirebaseAuth.instance.currentUser?.uid;
    final missed = m['missed'] == true;
    final t = m['time'];
    final time = t is Timestamp
        ? '  •  ${TimeOfDay.fromDateTime(t.toDate()).format(context)}'
        : '';
    // In a group, say who called
    final who = mine ? '' : '  •  ${m['name'] ?? 'Player'}';
    return Align(
      alignment: Alignment.center,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: Colors.white10,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(video ? Icons.videocam : Icons.call,
              size: 15,
              color: missed ? Colors.redAccent : const Color(0xFF1E90FF)),
          const SizedBox(width: 6),
          Flexible(
            child: Text('${callLabel(m)}$who$time',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: Colors.white70)),
          ),
        ]),
      ),
    );
  }
}

/// Live "typing" and "seen" data of one chat.
class ChatSignals extends ChangeNotifier {
  final DocumentReference<Map<String, dynamic>> chat;

  ChatSignals(this.chat) {
    _sub = _state.snapshots().listen(_read, onError: (_) {});
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _refresh());
  }

  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _sub;
  Timer? _timer;

  Map<String, dynamic> _seen = {};
  final Map<String, Object?> _lastAt = {};
  final Map<String, DateTime> _received = {};
  final Map<String, String> _names = {};
  bool _first = true;

  String typingText = '';

  DateTime? _sentTyping;
  int _sentSeen = 0;

  String get _me => FirebaseAuth.instance.currentUser?.uid ?? '';
  String get _myName =>
      FirebaseAuth.instance.currentUser?.displayName ?? 'Player';

  DocumentReference<Map<String, dynamic>> get _state =>
      chat.collection('meta').doc('state');

  DocumentReference<Map<String, dynamic>> get pinDoc =>
      chat.collection('meta').doc('pin');

  void _read(DocumentSnapshot<Map<String, dynamic>> s) {
    final data = s.data() ?? <String, dynamic>{};
    _seen = Map<String, dynamic>.from((data['seen'] as Map?) ?? {});
    final typing = Map<String, dynamic>.from((data['typing'] as Map?) ?? {});

    _received.removeWhere((uid, _) => !typing.containsKey(uid));
    _lastAt.removeWhere((uid, _) => !typing.containsKey(uid));

    typing.forEach((uid, value) {
      if (uid == _me || value is! Map) return;
      final at = value['at'];
      if (_lastAt[uid] != at) {
        _lastAt[uid] = at;
        _names[uid] = (value['name'] ?? 'Player').toString();
        // The first load can hold old entries, so only count later changes.
        if (!_first) _received[uid] = DateTime.now();
      }
    });
    _first = false;
    typingText = _typingNow();
    notifyListeners();
  }

  String _typingNow() {
    final now = DateTime.now();
    final names = [
      for (final e in _received.entries)
        if (now.difference(e.value).inSeconds < 6) _names[e.key] ?? 'Player'
    ];
    if (names.isEmpty) return '';
    if (names.length == 1) return '${names.first} is typing...';
    return '${names.join(', ')} are typing...';
  }

  void _refresh() {
    final text = _typingNow();
    if (text != typingText) {
      typingText = text;
      notifyListeners();
    }
  }

  /// The other people (uid and name) who have seen a message sent at [time].
  Map<String, String> seenBy(Timestamp time) {
    final names = <String, String>{};
    _seen.forEach((uid, value) {
      if (uid == _me || value is! Map) return;
      final at = value['at'];
      if (at is Timestamp && at.compareTo(time) >= 0) {
        names[uid] = (value['name'] ?? 'Player').toString();
      }
    });
    return names;
  }

  void markSeen(Timestamp time) {
    final stamp = time.microsecondsSinceEpoch;
    if (stamp <= _sentSeen || _me.isEmpty) return;
    _sentSeen = stamp;
    _state.set({
      'seen': {
        _me: {'at': time, 'name': _myName}
      }
    }, SetOptions(merge: true)).catchError((_) {});
  }

  void typing(String text) {
    if (_me.isEmpty) return;
    if (text.trim().isEmpty) {
      stopTyping();
      return;
    }
    final now = DateTime.now();
    final last = _sentTyping;
    if (last != null && now.difference(last).inSeconds < 4) return;
    _sentTyping = now;
    _state.set({
      'typing': {
        _me: {'at': FieldValue.serverTimestamp(), 'name': _myName}
      }
    }, SetOptions(merge: true)).catchError((_) {});
  }

  void stopTyping() {
    if (_sentTyping == null || _me.isEmpty) return;
    _sentTyping = null;
    _state.set({
      'typing': {_me: FieldValue.delete()}
    }, SetOptions(merge: true)).catchError((_) {});
  }

  Future<void> pin(String messageId) {
    return pinDoc.set({'id': messageId, 'by': _me});
  }

  Future<void> unpin() => pinDoc.delete();

  @override
  void dispose() {
    stopTyping();
    _sub?.cancel();
    _timer?.cancel();
    super.dispose();
  }
}

/// The pinned message at the top of a chat.
class PinBanner extends StatefulWidget {
  final ChatSignals signals;
  final CollectionReference<Map<String, dynamic>> messages;
  final bool canPin;

  const PinBanner(this.signals, this.messages, this.canPin, {super.key});

  @override
  State<PinBanner> createState() => _PinBannerState();
}

class _PinBannerState extends State<PinBanner> {
  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _pin =
      widget.signals.pinDoc.snapshots();

  String _id = '';
  Stream<DocumentSnapshot<Map<String, dynamic>>>? _message;

  void _open(Map<String, dynamic> m) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Pinned: ${m['name'] ?? ''}'),
        content: SingleChildScrollView(
          child: SelectableText((m['text'] ?? '').toString().isEmpty
              ? previewText(m)
              : m['text'].toString()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _pin,
      builder: (c, pin) {
        final id = (pin.data?.data()?['id'] ?? '').toString();
        if (id.isEmpty) return const SizedBox.shrink();
        if (id != _id) {
          _id = id;
          _message = widget.messages.doc(id).snapshots();
        }
        return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          key: ValueKey(id),
          stream: _message,
          builder: (c, s) {
            // Hidden when the pinned message was deleted
            final m = s.data?.data();
            if (m == null) return const SizedBox.shrink();
            return Material(
              color: const Color(0xFF0B1B33),
              child: InkWell(
                onTap: () => _open(m),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
                  child: Row(
                    children: [
                      const Icon(Icons.push_pin, color: _blue, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${m['name'] ?? ''}: ${previewText(m)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                      if (widget.canPin)
                        IconButton(
                          tooltip: 'Unpin',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () =>
                              widget.signals.unpin().catchError((_) {}),
                        )
                      else
                        const SizedBox(width: 8, height: 36),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// The quoted message inside a reply bubble.
class QuoteBox extends StatelessWidget {
  final String name;
  final String text;

  const QuoteBox(this.name, this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.fromLTRB(8, 5, 8, 5),
          decoration: const BoxDecoration(
            color: Colors.black26,
            border: Border(left: BorderSide(color: Colors.white70, width: 3)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(name,
                  style: const TextStyle(
                      fontSize: 11, fontWeight: FontWeight.bold)),
              Text(text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: Colors.white70)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Drag a message sideways to reply: others' to the right, mine to the left.
class SwipeToReply extends StatefulWidget {
  final bool mine;
  final VoidCallback onReply;
  final Widget child;

  const SwipeToReply({
    required this.mine,
    required this.onReply,
    required this.child,
    super.key,
  });

  @override
  State<SwipeToReply> createState() => _SwipeToReplyState();
}

class _SwipeToReplyState extends State<SwipeToReply> {
  static const _trigger = 55.0;
  static const _max = 80.0;

  double _dx = 0;
  bool _dragging = false;

  void _update(DragUpdateDetails d) {
    final next = widget.mine
        ? (_dx + d.delta.dx).clamp(-_max, 0.0)
        : (_dx + d.delta.dx).clamp(0.0, _max);
    // A short buzz when it is far enough to reply
    if (_dx.abs() < _trigger && next.abs() >= _trigger) {
      HapticFeedback.lightImpact();
    }
    setState(() => _dx = next.toDouble());
  }

  void _end() {
    final reply = _dx.abs() >= _trigger;
    setState(() {
      _dx = 0;
      _dragging = false;
    });
    if (reply) widget.onReply();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: (_) => setState(() => _dragging = true),
      onHorizontalDragUpdate: _update,
      onHorizontalDragEnd: (_) => _end(),
      onHorizontalDragCancel: _end,
      child: Stack(
        children: [
          if (_dx != 0)
            Positioned.fill(
              child: Align(
                alignment: widget.mine
                    ? Alignment.centerRight
                    : Alignment.centerLeft,
                child: Opacity(
                  opacity: (_dx.abs() / _trigger).clamp(0.0, 1.0).toDouble(),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 10),
                    child: Icon(Icons.reply, color: _blue, size: 22),
                  ),
                ),
              ),
            ),
          AnimatedContainer(
            duration: Duration(milliseconds: _dragging ? 0 : 180),
            curve: Curves.easeOut,
            transform: Matrix4.translationValues(_dx, 0, 0),
            child: widget.child,
          ),
        ],
      ),
    );
  }
}

/// Small round pictures of the people who have seen a message.
class SeenAvatars extends StatelessWidget {
  final Map<String, String> people;

  const SeenAvatars(this.people, {super.key});

  static const _max = 8;

  @override
  Widget build(BuildContext context) {
    final shown = people.entries.take(_max).toList();
    final more = people.length - shown.length;
    return Padding(
      padding: const EdgeInsets.only(top: 2, right: 4, bottom: 4),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (final p in shown)
          Padding(
            key: ValueKey(p.key),
            padding: const EdgeInsets.only(left: 3),
            child: _SeenAvatar(p.key, p.value),
          ),
        if (more > 0)
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Text('+$more',
                style: const TextStyle(fontSize: 11, color: Colors.white54)),
          ),
      ]),
    );
  }
}

class _SeenAvatar extends StatefulWidget {
  final String uid;
  final String name;

  const _SeenAvatar(this.uid, this.name);

  @override
  State<_SeenAvatar> createState() => _SeenAvatarState();
}

class _SeenAvatarState extends State<_SeenAvatar> {
  late final Stream<DocumentSnapshot<Map<String, dynamic>>> user =
      FirebaseFirestore.instance.collection('users').doc(widget.uid).snapshots();

  // Kept, so the picture is not decoded again on every rebuild
  String _photo = '';
  MemoryImage? _image;

  MemoryImage? image(String photo) {
    if (photo != _photo) {
      _photo = photo;
      try {
        _image = photo.isEmpty ? null : MemoryImage(base64Decode(photo));
      } catch (_) {
        _image = null;
      }
    }
    return _image;
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: user,
      builder: (context, s) {
        final picture = image((s.data?.data()?['photo'] ?? '').toString());
        final name = widget.name;
        return CircleAvatar(
          radius: 8,
          backgroundColor: const Color(0xFF0F1E36),
          backgroundImage: picture,
          child: picture == null
              ? Text(name.isEmpty ? '?' : name[0].toUpperCase(),
                  style: const TextStyle(
                      fontSize: 9, fontWeight: FontWeight.bold))
              : null,
        );
      },
    );
  }
}
