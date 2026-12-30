// Voice and video calls (Agora), for private chats, groups and General Chat.
// The call state of a chat is kept in <chat>/meta/call.
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:agora_rtc_engine/agora_rtc_engine.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:permission_handler/permission_handler.dart';

import 'notify.dart' show pushNotify;

final navigatorKey = GlobalKey<NavigatorState>();

// The server makes the key that lets this phone into the call
const _tokenUrl =
    'https://roguex-push.diproadhikary01.workers.dev/agora/token';

const _blue = Color(0xFF1E90FF);
const _bg = Color(0xFF050A14);
const _card = Color(0xFF0A1220);

typedef _Doc = DocumentReference<Map<String, dynamic>>;

final List<StreamSubscription<dynamic>> _subs = [];
final Set<String> _watched = {};
final Set<String> _rung = {};
bool _busy = false; // in a call, or starting one

String get _me => FirebaseAuth.instance.currentUser?.uid ?? '';
String get _myName =>
    FirebaseAuth.instance.currentUser?.displayName ?? 'Player';

bool _isDirect(String chatId) =>
    chatId != 'squad_room' && !chatId.startsWith('groups/');

_Doc _chat(String chatId) => FirebaseFirestore.instance
    .doc(chatId.startsWith('groups/') ? chatId : 'chats/$chatId');

_Doc _callDoc(String chatId) => _chat(chatId).collection('meta').doc('call');

// A call is live while somebody in it has checked in recently
bool _isLive(Map<String, dynamic>? data) {
  final members = data?['members'];
  if (members is! Map) return false;
  return members.values.any((m) {
    if (m is! Map) return false;
    final at = m['at'];
    if (at is! Timestamp) return true; // server time not filled in yet
    return DateTime.now().difference(at.toDate()).inSeconds < 70;
  });
}

void _say(String text) {
  final context = navigatorKey.currentContext;
  if (context == null) return;
  ScaffoldMessenger.maybeOf(context)
      ?.showSnackBar(SnackBar(content: Text(text)));
}

// ================= START / STOP LISTENING =================

Future<void> setupCalls() async {}

/// Rings for private and group calls while the app is open.
Future<void> startCalls() async {
  await stopCalls();
  final me = _me;
  if (me.isEmpty) return;
  final db = FirebaseFirestore.instance;

  _subs.add(db.collection('users').snapshots().listen((s) {
    for (final d in s.docs) {
      if (d.id != me) _watch(([me, d.id]..sort()).join('_'));
    }
  }, onError: (_) {}));

  _subs.add(db
      .collection('groups')
      .where('members', arrayContains: me)
      .snapshots()
      .listen((s) {
    for (final d in s.docs) {
      _watch('groups/${d.id}');
    }
  }, onError: (_) {}));
}

Future<void> stopCalls() async {
  for (final s in _subs) {
    s.cancel();
  }
  _subs.clear();
  _watched.clear();
}

void _watch(String chatId) {
  if (!_watched.add(chatId)) return;
  _subs.add(_callDoc(chatId).snapshots().listen((s) {
    final d = s.data();
    if (d == null || s.metadata.hasPendingWrites) return;
    final started = d['startedAt'];
    final channel = (d['channel'] ?? '').toString();
    if (d['by'] == _me || channel.isEmpty || started is! Timestamp) return;
    if (DateTime.now().difference(started.toDate()).inSeconds > 45) return;
    if (_busy || !_isLive(d) || !_rung.add(channel)) return;
    _ring(chatId, d);
  }, onError: (_) {}));
}

Future<void> _ring(String chatId, Map<String, dynamic> d) async {
  final context = navigatorKey.currentContext;
  if (context == null) return;
  final by = (d['byName'] ?? 'Player').toString();
  final title =
      _isDirect(chatId) ? by : (d['title'] ?? 'Group').toString();

  final accepted = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _Ringing(chatId, by, title, d['video'] == true),
  );
  if (accepted == true) {
    await startCall(chatId, title, d['video'] == true);
  }
}

class _Ringing extends StatefulWidget {
  final String chatId;
  final String by;
  final String title;
  final bool video;

  const _Ringing(this.chatId, this.by, this.title, this.video);

  @override
  State<_Ringing> createState() => _RingingState();
}

class _RingingState extends State<_Ringing> {
  StreamSubscription<dynamic>? sub;
  Timer? timer;

  @override
  void initState() {
    super.initState();
    timer = Timer(const Duration(seconds: 40), close);
    // Stop ringing when the caller hangs up
    sub = _callDoc(widget.chatId).snapshots().listen((s) {
      if (!_isLive(s.data())) close();
    }, onError: (_) {});
  }

  void close() {
    if (!mounted) return;
    final route = ModalRoute.of(context);
    if (route != null && route.isActive) {
      Navigator.of(context).removeRoute(route);
    }
  }

  @override
  void dispose() {
    sub?.cancel();
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: _card,
      title: Text(widget.video ? 'Incoming video call' : 'Incoming voice call'),
      content: Text(widget.title == widget.by
          ? '${widget.by} is calling you'
          : '${widget.by} started a call in ${widget.title}'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Decline',
              style: TextStyle(color: Colors.redAccent)),
        ),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: Colors.green),
          icon: Icon(widget.video ? Icons.videocam : Icons.call),
          label: const Text('Join'),
          onPressed: () => Navigator.pop(context, true),
        ),
      ],
    );
  }
}

// ================= START OR JOIN =================

/// Joins the live call of a chat, or starts a new one.
Future<void> startCall(String chatId, String title, bool video) async {
  if (_busy) {
    _say('You are already in a call');
    return;
  }
  _busy = true;
  try {
    final ref = _callDoc(chatId);
    final agoraUid = Random().nextInt(0x7ffffffe) + 1;
    final mine = {
      'at': FieldValue.serverTimestamp(),
      'name': _myName,
      'agora': agoraUid,
    };

    // Ask before touching the call, so a refusal does not ring anyone
    final current = (await ref.get()).data();
    final wantsVideo = _isLive(current) ? current!['video'] == true : video;
    final granted = await [
      Permission.microphone,
      if (wantsVideo) Permission.camera,
    ].request();
    if (granted.values.any((s) => !s.isGranted)) {
      _say('Allow microphone and camera to make calls');
      return;
    }

    var channel = '';
    var isVideo = video;
    var created = false;
    await FirebaseFirestore.instance.runTransaction((tx) async {
      final data = (await tx.get(ref)).data();
      if (_isLive(data)) {
        channel = data!['channel'].toString();
        isVideo = data['video'] == true;
        created = false;
        tx.update(ref, {'members.$_me': mine});
      } else {
        // A random name, so outsiders cannot guess the channel
        channel = FirebaseFirestore.instance.collection('calls').doc().id;
        isVideo = video;
        created = true;
        tx.set(ref, {
          'channel': channel,
          'video': video,
          'by': _me,
          'byName': _myName,
          'title': title,
          'startedAt': FieldValue.serverTimestamp(),
          'members': {_me: mine},
        });
      }
    });
    _rung.add(channel);

    if (created) _announce(chatId, isVideo);

    await navigatorKey.currentState?.push(
      MaterialPageRoute(
        builder: (_) => CallScreen(
          chatId: chatId,
          title: title,
          channel: channel,
          video: isVideo,
          agoraUid: agoraUid,
        ),
      ),
    );
  } catch (e) {
    _say('Could not start the call: $e');
  } finally {
    _busy = false;
  }
}

// A chat message tells everyone, with the usual push notification
Future<void> _announce(String chatId, bool video) async {
  try {
    final msg = await _chat(chatId).collection('messages').add({
      'text': video
          ? '📹 Video call started. Tap the call button to join.'
          : '📞 Voice call started. Tap the call button to join.',
      'type': 'text',
      'url': '',
      'fileName': '',
      'uid': _me,
      'name': _myName,
      'time': FieldValue.serverTimestamp(),
      'announce': false,
      'mentions': <String>[],
    });
    await pushNotify(msg.path);
  } catch (e) {
    debugPrint('call message failed: $e');
  }
}

// ================= CALL BUTTONS =================

/// Call buttons of one chat. With [menu] it is one button that asks
/// for voice or video. It turns green while a call is running.
class CallButtons extends StatefulWidget {
  final String chatId;
  final String title;
  final bool menu;

  const CallButtons({
    required this.chatId,
    required this.title,
    this.menu = false,
    super.key,
  });

  @override
  State<CallButtons> createState() => _CallButtonsState();
}

class _CallButtonsState extends State<CallButtons> {
  StreamSubscription<dynamic>? sub;
  Timer? timer;
  Map<String, dynamic>? data;

  @override
  void initState() {
    super.initState();
    listen();
    // A crashed call sends no update, so check again now and then
    timer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() {});
    });
  }

  void listen() {
    sub = _callDoc(widget.chatId).snapshots().listen((s) {
      if (mounted) setState(() => data = s.data());
    }, onError: (_) {});
  }

  @override
  void didUpdateWidget(CallButtons old) {
    super.didUpdateWidget(old);
    if (old.chatId != widget.chatId) {
      sub?.cancel();
      data = null;
      listen();
    }
  }

  @override
  void dispose() {
    sub?.cancel();
    timer?.cancel();
    super.dispose();
  }

  void call(bool video) => startCall(widget.chatId, widget.title, video);

  void choose() {
    showModalBottomSheet(
      context: context,
      backgroundColor: _card,
      builder: (sheet) => SafeArea(
        child: Wrap(children: [
          for (final video in [false, true])
            ListTile(
              leading:
                  Icon(video ? Icons.videocam : Icons.call, color: _blue),
              title: Text(video ? 'Video call' : 'Voice call'),
              onTap: () {
                Navigator.pop(sheet);
                call(video);
              },
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final live = _isLive(data);
    final color = live ? Colors.greenAccent : _blue;

    Widget button(IconData icon, String tip, VoidCallback onTap) {
      return IconButton(
        visualDensity: VisualDensity.compact,
        tooltip: tip,
        icon: Icon(icon, color: color),
        onPressed: onTap,
      );
    }

    // A running call is joined with one tap
    if (widget.menu) {
      return button(
        Icons.call,
        live ? 'Join call' : 'Call',
        live ? () => call(false) : choose,
      );
    }
    return Row(mainAxisSize: MainAxisSize.min, children: [
      button(Icons.call, 'Voice call', () => call(false)),
      button(Icons.videocam, 'Video call', () => call(true)),
    ]);
  }
}

// ================= CALL SCREEN =================

class CallScreen extends StatefulWidget {
  final String chatId;
  final String title;
  final String channel;
  final bool video;
  final int agoraUid;

  const CallScreen({
    required this.chatId,
    required this.title,
    required this.channel,
    required this.video,
    required this.agoraUid,
    super.key,
  });

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  final RtcEngine engine = createAgoraRtcEngine();
  final Map<int, VideoViewController?> remotes = {};
  VideoViewController? local;

  Map<int, String> names = {};
  StreamSubscription<dynamic>? sub;
  Timer? heartbeat;
  Timer? noAnswer;
  late final Future<void> joining;

  String status = 'Connecting...';
  bool muted = false;
  bool cameraOff = false;
  late bool speaker = widget.video;

  @override
  void initState() {
    super.initState();
    final ref = _callDoc(widget.chatId);
    final me = _me;

    heartbeat = Timer.periodic(const Duration(seconds: 20), (_) {
      ref.update({'members.$me.at': FieldValue.serverTimestamp()}).catchError(
          (_) {});
    });

    sub = ref.snapshots().listen((s) {
      final members = s.data()?['members'];
      if (members is! Map || !mounted) return;
      setState(() {
        names = {
          for (final m in members.values)
            if (m is Map && m['agora'] is int)
              m['agora'] as int: (m['name'] ?? 'Player').toString(),
        };
      });
    }, onError: (_) {});

    // A private call ends if nobody answers
    if (_isDirect(widget.chatId)) {
      noAnswer = Timer(const Duration(seconds: 45), () {
        if (remotes.isEmpty) {
          _say('No answer');
          hangUp();
        }
      });
    }

    joining = join();
  }

  void show(String text) {
    if (mounted) setState(() => status = text);
  }

  Future<({String appId, String token})> fetchKey() async {
    final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
    final res = await http
        .post(Uri.parse(_tokenUrl),
            headers: {
              'Authorization': 'Bearer $idToken',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'chatId': widget.chatId}))
        .timeout(const Duration(seconds: 15));
    Object? data;
    try {
      data = jsonDecode(res.body);
    } catch (_) {} // the old server answers in plain text
    if (data is Map && data['token'] is String && data['appId'] is String) {
      return (appId: data['appId'] as String, token: data['token'] as String);
    }
    throw (data is Map ? data['error'] : null) ??
        'call server is not ready (${res.statusCode})';
  }

  Future<void> join() async {
    try {
      final key = await fetchKey();
      if (!mounted) return;
      await engine.initialize(RtcEngineContext(
        appId: key.appId,
        channelProfile: ChannelProfileType.channelProfileCommunication,
      ));

      engine.registerEventHandler(RtcEngineEventHandler(
        onJoinChannelSuccess: (connection, elapsed) => show(''),
        onUserJoined: (connection, uid, elapsed) {
          if (!mounted) return;
          noAnswer?.cancel();
          setState(() {
            remotes[uid] = widget.video
                ? VideoViewController.remote(
                    rtcEngine: engine,
                    canvas: VideoCanvas(uid: uid),
                    connection: RtcConnection(channelId: widget.channel),
                  )
                : null;
          });
        },
        onUserOffline: (connection, uid, reason) {
          if (!mounted) return;
          setState(() => remotes.remove(uid));
          if (remotes.isEmpty && _isDirect(widget.chatId)) hangUp();
        },
        onConnectionStateChanged: (connection, state, reason) {
          if (state == ConnectionStateType.connectionStateFailed) {
            show('Connection failed: ${reason.name}');
          }
        },
        onError: (code, message) => show('Call error: ${code.name}'),
      ));

      await engine.enableAudio();
      await engine.setDefaultAudioRouteToSpeakerphone(widget.video);
      if (widget.video) {
        await engine.enableVideo();
        await engine.startPreview();
        local = VideoViewController(
          rtcEngine: engine,
          canvas: const VideoCanvas(uid: 0),
        );
        if (mounted) setState(() {});
      }
      if (!mounted) return;

      await engine.joinChannel(
        token: key.token,
        channelId: widget.channel,
        uid: widget.agoraUid,
        options: ChannelMediaOptions(
          clientRoleType: ClientRoleType.clientRoleBroadcaster,
          publishMicrophoneTrack: true,
          publishCameraTrack: widget.video,
          autoSubscribeAudio: true,
          autoSubscribeVideo: widget.video,
        ),
      );
    } catch (e) {
      show('Could not connect: $e');
    }
  }

  void hangUp() {
    if (!mounted) return;
    final route = ModalRoute.of(context);
    if (route != null && route.isActive) {
      Navigator.of(context).removeRoute(route);
    }
  }

  // Runs after joining has finished, also if the user left early
  Future<void> leave() async {
    try {
      await joining;
      await engine.leaveChannel();
      await engine.release();
    } catch (e) {
      debugPrint('leave failed: $e');
    }
  }

  @override
  void dispose() {
    heartbeat?.cancel();
    noAnswer?.cancel();
    sub?.cancel();
    _callDoc(widget.chatId)
        .update({'members.$_me': FieldValue.delete()}).catchError((_) {});
    leave();
    super.dispose();
  }

  Widget tile(String name, VideoViewController? view) {
    return Container(
      // Keeps each video with its own person when somebody leaves
      key: ObjectKey(view ?? name),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _blue.withOpacity(0.3), width: 1.2),
      ),
      child: Stack(fit: StackFit.expand, children: [
        if (view != null)
          AgoraVideoView(controller: view)
        else
          Center(
            child: CircleAvatar(
              radius: 34,
              backgroundColor: const Color(0xFF0F1E36),
              child: Text(name.isEmpty ? '?' : name[0].toUpperCase(),
                  style: const TextStyle(
                      fontSize: 26, fontWeight: FontWeight.bold)),
            ),
          ),
        Positioned(
          left: 10,
          bottom: 8,
          child: Text(name,
              style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  shadows: [Shadow(blurRadius: 6)])),
        ),
      ]),
    );
  }

  Widget round(IconData icon, VoidCallback onTap, {Color color = _card}) {
    return IconButton.filled(
      style: IconButton.styleFrom(
        backgroundColor: color,
        foregroundColor: Colors.white,
        fixedSize: const Size(56, 56),
      ),
      icon: Icon(icon),
      onPressed: onTap,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tiles = [
      tile('You', cameraOff ? null : local),
      for (final e in remotes.entries) tile(names[e.key] ?? 'Player', e.value),
    ];
    final info = status.isNotEmpty
        ? status
        : remotes.isEmpty
            ? 'Waiting for others...'
            : '${remotes.length + 1} in call';

    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        automaticallyImplyLeading: false,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(widget.title,
              style:
                  const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          Text(info,
              style: const TextStyle(fontSize: 12, color: Colors.white54)),
        ]),
      ),
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: GridView.count(
              padding: const EdgeInsets.all(12),
              crossAxisCount: tiles.length > 2 ? 2 : 1,
              childAspectRatio: tiles.length == 2 ? 1.1 : 0.8,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              children: tiles,
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                round(muted ? Icons.mic_off : Icons.mic, () {
                  setState(() => muted = !muted);
                  engine.muteLocalAudioStream(muted);
                }),
                round(speaker ? Icons.volume_up : Icons.hearing, () {
                  setState(() => speaker = !speaker);
                  engine.setEnableSpeakerphone(speaker);
                }),
                if (widget.video) ...[
                  round(cameraOff ? Icons.videocam_off : Icons.videocam, () {
                    setState(() => cameraOff = !cameraOff);
                    engine.muteLocalVideoStream(cameraOff);
                  }),
                  round(Icons.cameraswitch, () => engine.switchCamera()),
                ],
                round(Icons.call_end, hangUp, color: Colors.redAccent),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}
