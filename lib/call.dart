// Voice and video calls (Agora), for private chats, groups and General Chat.
// A call keeps running when its screen is closed; a notification controls it.
// The call state of a chat is kept in <chat>/meta/call.
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:agora_rtc_engine/agora_rtc_engine.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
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
bool _starting = false;
bool _screenOpen = false;
Future<void>? _closing; // the last call, while it is shutting down

/// The call this phone is in now.
final ValueNotifier<_CallSession?> _active = ValueNotifier(null);

/// Running calls of my chats, by chat id.
final ValueNotifier<Map<String, Map<String, dynamic>>> _calls =
    ValueNotifier({});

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

Future<void> setupCalls() async {
  FlutterForegroundTask.initCommunicationPort();
  FlutterForegroundTask.addTaskDataCallback(_fromNotification);
  FlutterForegroundTask.init(
    androidNotificationOptions: AndroidNotificationOptions(
      channelId: 'ongoing_call',
      channelName: 'Ongoing call',
      onlyAlertOnce: true,
    ),
    iosNotificationOptions: const IOSNotificationOptions(),
    foregroundTaskOptions: ForegroundTaskOptions(
      eventAction: ForegroundTaskEventAction.nothing(),
      allowWifiLock: true,
      allowAutoRestart: false,
      stopWithTask: true,
    ),
  );
}

// A button of the call notification, or the notification itself
void _fromNotification(Object data) {
  final call = _active.value;
  if (call == null) return;
  if (data == 'mute') call.toggleMute();
  if (data == 'end') call.end();
  if (data == 'open') _openScreen();
}

/// Rings for private and group calls while the app is open.
Future<void> startCalls() async {
  _unwatch();
  final me = _me;
  if (me.isEmpty) return;
  final db = FirebaseFirestore.instance;

  _watch('squad_room');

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

void _unwatch() {
  for (final s in _subs) {
    s.cancel();
  }
  _subs.clear();
  _watched.clear();
  _calls.value = {};
}

/// Call on sign out.
Future<void> stopCalls() async {
  _unwatch();
  await _active.value?.end();
}

void _watch(String chatId) {
  if (!_watched.add(chatId)) return;
  _subs.add(_callDoc(chatId).snapshots().listen((s) {
    final d = s.data();
    final all = Map<String, Map<String, dynamic>>.from(_calls.value);
    if (d == null || !_isLive(d)) {
      all.remove(chatId);
    } else {
      all[chatId] = d;
    }
    _calls.value = all;

    // General Chat does not ring
    if (chatId == 'squad_room') return;
    if (d == null || s.metadata.hasPendingWrites) return;
    final started = d['startedAt'];
    final channel = (d['channel'] ?? '').toString();
    if (d['by'] == _me || channel.isEmpty || started is! Timestamp) return;
    if (DateTime.now().difference(started.toDate()).inSeconds > 45) return;
    if (_starting || _active.value != null) return;
    if (!_isLive(d) || !_rung.add(channel)) return;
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
    final caller = _calls.value[widget.chatId]?['by']?.toString() ?? '';
    return Dialog.fullscreen(
      backgroundColor: _bg,
      child: SafeArea(
        child: Column(children: [
          const Spacer(),
          _Face(caller, widget.by, 64),
          const SizedBox(height: 20),
          Text(widget.by,
              textAlign: TextAlign.center,
              style:
                  const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Text(
              [
                widget.video ? 'Incoming video call' : 'Incoming voice call',
                if (widget.title != widget.by) widget.title,
              ].join('  •  '),
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white60)),
          const Spacer(flex: 2),
          Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            _Round(Icons.call_end, 'Decline', Colors.redAccent,
                () => Navigator.pop(context, false),
                size: 68),
            _Round(widget.video ? Icons.videocam : Icons.call, 'Join',
                Colors.green, () => Navigator.pop(context, true),
                size: 68),
          ]),
          const SizedBox(height: 40),
        ]),
      ),
    );
  }
}

// ================= START OR JOIN =================

/// Joins the live call of a chat, or starts a new one.
Future<void> startCall(String chatId, String title, bool video) async {
  final running = _active.value;
  if (running != null && running.chatId == chatId) {
    _openScreen();
    return;
  }
  if (running != null || _starting) {
    _say('You are already in a call');
    return;
  }
  _starting = true;
  try {
    await _closing;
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
    // Without this the call still works, only the notification is hidden
    await Permission.notification.request();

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

    final session = _CallSession(
      chatId: chatId,
      title: title,
      channel: channel,
      video: isVideo,
      agoraUid: agoraUid,
    );
    _active.value = session;
    session.start();
    _openScreen();
  } catch (e) {
    _say('Could not start the call: $e');
  } finally {
    _starting = false;
  }
}

void _openScreen() {
  final call = _active.value;
  final navigator = navigatorKey.currentState;
  if (call == null || navigator == null || _screenOpen) return;
  _screenOpen = true;
  navigator
      .push(MaterialPageRoute(builder: (_) => _CallScreen(call)))
      .whenComplete(() => _screenOpen = false);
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

// ================= JOIN BAR =================

/// Shown at the top of a chat while its call is running.
class CallBanner extends StatefulWidget {
  final String chatId;
  final String title;

  const CallBanner(this.chatId, this.title, {super.key});

  @override
  State<CallBanner> createState() => _CallBannerState();
}

class _CallBannerState extends State<CallBanner> {
  Timer? timer;

  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([_calls, _active]),
      builder: (context, _) {
        final data = _calls.value[widget.chatId];
        if (data == null || !_isLive(data)) return const SizedBox.shrink();
        return _JoinBar(widget.chatId, widget.title, data);
      },
    );
  }
}

/// Running private calls, shown at the top of the Inbox.
class InboxCalls extends StatefulWidget {
  const InboxCalls({super.key});

  @override
  State<InboxCalls> createState() => _InboxCallsState();
}

class _InboxCallsState extends State<InboxCalls> {
  Timer? timer;

  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([_calls, _active]),
      builder: (context, _) {
        return Column(mainAxisSize: MainAxisSize.min, children: [
          for (final e in _calls.value.entries)
            if (_isDirect(e.key) && _isLive(e.value))
              _JoinBar(
                e.key,
                (e.value['by'] == _me ? e.value['title'] : e.value['byName'])
                        ?.toString() ??
                    'Player',
                e.value,
                showName: true,
                key: ValueKey(e.key),
              ),
        ]);
      },
    );
  }
}

class _JoinBar extends StatelessWidget {
  final String chatId;
  final String title;
  final Map<String, dynamic> data;
  final bool showName;

  const _JoinBar(this.chatId, this.title, this.data,
      {this.showName = false, super.key});

  @override
  Widget build(BuildContext context) {
    final video = data['video'] == true;
    final mine = _active.value?.chatId == chatId;
    final kind = video ? 'Video call' : 'Voice call';
    final count = (data['members'] as Map?)?.length ?? 0;
    final started = data['startedAt'];
    final time = started is Timestamp
        ? TimeOfDay.fromDateTime(started.toDate()).format(context)
        : '';
    void open() => startCall(chatId, title, video);

    return Material(
      color: const Color(0xFF0B2A1C),
      child: InkWell(
        onTap: open,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 10, 8),
          child: Row(children: [
            Icon(video ? Icons.videocam : Icons.call,
                color: Colors.greenAccent),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(showName ? title : kind,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                    Text(
                        [
                          if (showName) kind,
                          if (time.isNotEmpty) time,
                          '$count in call',
                        ].join('  •  '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 12, color: Colors.white60)),
                  ]),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Colors.green,
                foregroundColor: Colors.white,
                visualDensity: VisualDensity.compact,
              ),
              onPressed: open,
              child: Text(mine ? 'Return' : 'Join'),
            ),
          ]),
        ),
      ),
    );
  }
}

// ================= THE CALL ITSELF =================

// The notification needs this small task to report its buttons
@pragma('vm:entry-point')
void callServiceMain() {
  FlutterForegroundTask.setTaskHandler(_CallTask());
}

class _CallTask extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {}

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}

  @override
  void onNotificationButtonPressed(String id) {
    FlutterForegroundTask.sendDataToMain(id);
  }

  @override
  void onNotificationPressed() {
    FlutterForegroundTask.sendDataToMain('open');
  }
}

class _CallSession extends ChangeNotifier {
  final String chatId;
  final String title;
  final String channel;
  final bool video;
  final int agoraUid;

  _CallSession({
    required this.chatId,
    required this.title,
    required this.channel,
    required this.video,
    required this.agoraUid,
  });

  final String me = _me;
  final RtcEngine engine = createAgoraRtcEngine();
  final Set<int> remotes = {};
  Map<int, ({String uid, String name})> people = {};

  StreamSubscription<dynamic>? sub;
  Timer? heartbeat;
  Timer? noAnswer;
  Future<void>? joining;
  Future<void>? ending;

  bool initialized = false;
  bool previewing = false;
  bool muted = false;
  bool cameraOff = false;
  late bool speaker = video;
  String status = 'Connecting...';
  DateTime? connectedAt;

  bool get ended => ending != null;

  void start() {
    final ref = _callDoc(chatId);
    heartbeat = Timer.periodic(const Duration(seconds: 20), (_) {
      ref.update({'members.$me.at': FieldValue.serverTimestamp()}).catchError(
          (_) {});
    });

    sub = ref.snapshots().listen((s) {
      final members = s.data()?['members'];
      if (members is! Map) return;
      final found = <int, ({String uid, String name})>{};
      members.forEach((uid, m) {
        if (m is Map && m['agora'] is int) {
          found[m['agora'] as int] =
              (uid: '$uid', name: (m['name'] ?? 'Player').toString());
        }
      });
      people = found;
      update();
    }, onError: (_) {});

    // A private call ends if nobody answers
    if (_isDirect(chatId)) {
      noAnswer = Timer(const Duration(seconds: 45), () {
        if (remotes.isEmpty) {
          _say('No answer');
          end();
        }
      });
    }

    joining = join();
  }

  void update() {
    if (!ended) notifyListeners();
  }

  void show(String text) {
    status = text;
    update();
  }

  List<NotificationButton> get buttons => [
        NotificationButton(id: 'mute', text: muted ? 'Unmute' : 'Mute'),
        const NotificationButton(id: 'end', text: 'Disconnect'),
      ];

  String get noticeText =>
      '${video ? 'Video' : 'Voice'} call${muted ? '  •  Muted' : ''}';

  // Keeps the microphone working while another app is open
  Future<void> showNotice() async {
    try {
      final result = await FlutterForegroundTask.startService(
        serviceId: 700,
        serviceTypes: [
          ForegroundServiceTypes.microphone,
          if (video) ForegroundServiceTypes.camera,
        ],
        notificationTitle: title,
        notificationText: noticeText,
        notificationButtons: buttons,
        callback: callServiceMain,
      );
      if (result is ServiceRequestFailure) {
        debugPrint('call notification failed: ${result.error}');
      }
    } catch (e) {
      debugPrint('call notification failed: $e');
    }
  }

  Future<({String appId, String token})> fetchKey() async {
    final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
    final res = await http
        .post(Uri.parse(_tokenUrl),
            headers: {
              'Authorization': 'Bearer $idToken',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'chatId': chatId}))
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
      await showNotice();
      final key = await fetchKey();
      if (ended) return;
      await engine.initialize(RtcEngineContext(
        appId: key.appId,
        channelProfile: ChannelProfileType.channelProfileCommunication,
      ));
      initialized = true;

      engine.registerEventHandler(RtcEngineEventHandler(
        onJoinChannelSuccess: (connection, elapsed) => show(''),
        onUserJoined: (connection, uid, elapsed) {
          noAnswer?.cancel();
          connectedAt ??= DateTime.now();
          remotes.add(uid);
          update();
        },
        onUserOffline: (connection, uid, reason) {
          remotes.remove(uid);
          update();
          if (remotes.isEmpty && _isDirect(chatId)) end();
        },
        onConnectionStateChanged: (connection, state, reason) {
          if (state == ConnectionStateType.connectionStateFailed) {
            show('Connection failed: ${reason.name}');
          }
        },
        onError: (code, message) => show('Call error: ${code.name}'),
      ));

      await engine.enableAudio();
      await engine.setDefaultAudioRouteToSpeakerphone(speaker);
      if (video) {
        await engine.enableVideo();
        await engine.startPreview();
        previewing = true;
        update();
      }
      if (ended) return;

      await engine.joinChannel(
        token: key.token,
        channelId: channel,
        uid: agoraUid,
        options: ChannelMediaOptions(
          clientRoleType: ClientRoleType.clientRoleBroadcaster,
          publishMicrophoneTrack: true,
          publishCameraTrack: video,
          autoSubscribeAudio: true,
          autoSubscribeVideo: video,
        ),
      );
      // Mute may have been pressed while connecting
      if (muted) await engine.muteLocalAudioStream(true);
    } catch (e) {
      show('Could not connect: $e');
    }
  }

  void toggleMute() {
    muted = !muted;
    if (initialized) engine.muteLocalAudioStream(muted);
    FlutterForegroundTask.updateService(
      notificationText: noticeText,
      notificationButtons: buttons,
    );
    update();
  }

  void toggleSpeaker() {
    if (!initialized) return;
    speaker = !speaker;
    engine.setEnableSpeakerphone(speaker);
    update();
  }

  void toggleCamera() {
    if (!initialized) return;
    cameraOff = !cameraOff;
    engine.muteLocalVideoStream(cameraOff);
    update();
  }

  Future<void> end() {
    if (ending != null) return ending!;
    final done = Completer<void>();
    ending = _closing = done.future;
    _shutDown().whenComplete(done.complete);
    return done.future;
  }

  Future<void> _shutDown() async {
    heartbeat?.cancel();
    noAnswer?.cancel();
    sub?.cancel();
    if (_active.value == this) _active.value = null;
    _callDoc(chatId)
        .update({'members.$me': FieldValue.delete()}).catchError((_) {});
    try {
      await joining;
      if (initialized) {
        await engine.leaveChannel();
        await engine.release();
      }
    } catch (e) {
      debugPrint('leave failed: $e');
    }
    await FlutterForegroundTask.stopService();
  }
}

// ================= CALL SCREEN =================

class _CallScreen extends StatefulWidget {
  final _CallSession call;

  const _CallScreen(this.call);

  @override
  State<_CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<_CallScreen> {
  _CallSession get call => widget.call;

  // Made for this screen, and made again when the screen is reopened
  VideoViewController? local;
  final Map<int, VideoViewController> remotes = {};
  Timer? clock;

  @override
  void initState() {
    super.initState();
    _active.addListener(closeWhenOver);
    clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => closeWhenOver());
  }

  void closeWhenOver() {
    if (!mounted || _active.value == call) return;
    final route = ModalRoute.of(context);
    if (route != null && route.isActive) {
      Navigator.of(context).removeRoute(route);
    }
  }

  @override
  void dispose() {
    _active.removeListener(closeWhenOver);
    clock?.cancel();
    super.dispose();
  }

  String get info {
    if (call.status.isNotEmpty) return call.status;
    if (call.remotes.isEmpty) {
      return _isDirect(call.chatId) ? 'Calling...' : 'Waiting for others...';
    }
    final d = DateTime.now().difference(call.connectedAt ?? DateTime.now());
    String two(int n) => n.toString().padLeft(2, '0');
    final time = '${two(d.inMinutes)}:${two(d.inSeconds % 60)}';
    return call.remotes.length > 1
        ? '$time  •  ${call.remotes.length + 1} in call'
        : time;
  }

  VideoViewController remoteView(int uid) => remotes.putIfAbsent(
        uid,
        () => VideoViewController.remote(
          rtcEngine: call.engine,
          canvas: VideoCanvas(uid: uid),
          connection: RtcConnection(channelId: call.channel),
        ),
      );

  VideoViewController? get localView {
    if (!call.previewing || call.cameraOff) {
      local = null;
      return null;
    }
    return local ??= VideoViewController(
      rtcEngine: call.engine,
      canvas: const VideoCanvas(uid: 0),
    );
  }

  Widget tile(String uid, String name, VideoViewController? view) {
    return Container(
      // Keeps each video with its own person when somebody leaves
      key: ObjectKey(view ?? name),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Stack(fit: StackFit.expand, children: [
        if (view != null)
          AgoraVideoView(controller: view)
        else
          Center(child: _Face(uid, name, 34)),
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

  // Everyone who is in the call, apart from me
  List<({int agora, String uid, String name})> get others => [
        for (final a in call.remotes)
          (
            agora: a,
            uid: call.people[a]?.uid ?? '',
            name: call.people[a]?.name ?? 'Player',
          ),
      ];

  // One person, or nobody yet: a big picture in the middle
  Widget alone() {
    final direct = _isDirect(call.chatId);
    var uid = '';
    var name = call.title;
    if (others.isNotEmpty) {
      uid = others.first.uid;
      name = others.first.name;
    } else if (direct) {
      uid = call.chatId.split('_').firstWhere((x) => x != call.me,
          orElse: () => '');
    }
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        _Face(uid, name, 70),
        const SizedBox(height: 18),
        Text(name,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        Text(info, style: const TextStyle(color: Colors.white60)),
      ]),
    );
  }

  Widget stage() {
    final people = others;
    remotes.removeWhere((uid, _) => !call.remotes.contains(uid));

    if (!call.video) {
      if (people.length < 2) return alone();
    } else if (_isDirect(call.chatId)) {
      // Like Messenger: the other person fills the screen, I am in a corner
      final mine = localView;
      return Stack(fit: StackFit.expand, children: [
        if (people.isEmpty)
          mine != null ? AgoraVideoView(controller: mine) : alone()
        else
          AgoraVideoView(
              key: ValueKey(people.first.agora),
              controller: remoteView(people.first.agora)),
        if (people.isNotEmpty && mine != null)
          Positioned(
            right: 12,
            top: 12,
            width: 110,
            height: 160,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: AgoraVideoView(controller: mine),
            ),
          ),
      ]);
    }

    final tiles = [
      tile(call.me, 'You', call.video ? localView : null),
      for (final p in people)
        tile(p.uid, p.name, call.video ? remoteView(p.agora) : null),
    ];
    return GridView.count(
      padding: const EdgeInsets.all(12),
      crossAxisCount: tiles.length > 2 ? 2 : 1,
      childAspectRatio: tiles.length == 2 ? 1.1 : 0.8,
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      children: tiles,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: call,
      builder: (context, _) => Scaffold(
        backgroundColor: _bg,
        appBar: AppBar(
          backgroundColor: _bg,
          // Goes back to the app, the call keeps running
          leading: IconButton(
            tooltip: 'Minimize',
            icon: const Icon(Icons.keyboard_arrow_down, size: 32),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          title:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(call.title,
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            Text(info,
                style: const TextStyle(fontSize: 12, color: Colors.white54)),
          ]),
        ),
        body: SafeArea(
          child: Column(children: [
            Expanded(child: stage()),
            Container(
              margin: const EdgeInsets.all(12),
              padding: const EdgeInsets.symmetric(vertical: 14),
              decoration: BoxDecoration(
                color: _card,
                borderRadius: BorderRadius.circular(32),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _Round(call.muted ? Icons.mic_off : Icons.mic, 'Mute',
                      call.muted ? _blue : _button, call.toggleMute),
                  _Round(
                      call.speaker ? Icons.volume_up : Icons.hearing,
                      'Speaker',
                      call.speaker ? _blue : _button,
                      call.toggleSpeaker),
                  if (call.video) ...[
                    _Round(
                        call.cameraOff ? Icons.videocam_off : Icons.videocam,
                        'Camera',
                        call.cameraOff ? _blue : _button,
                        call.toggleCamera),
                    _Round(Icons.cameraswitch, 'Flip', _button, () {
                      if (call.initialized) call.engine.switchCamera();
                    }),
                  ],
                  _Round(Icons.call_end, 'End', Colors.redAccent, call.end),
                ],
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

const _button = Color(0xFF1A2740);

class _Round extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;
  final double size;

  const _Round(this.icon, this.label, this.color, this.onTap,
      {this.size = 54});

  @override
  Widget build(BuildContext context) {
    return Column(mainAxisSize: MainAxisSize.min, children: [
      IconButton.filled(
        style: IconButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          fixedSize: Size(size, size),
        ),
        tooltip: label,
        icon: Icon(icon),
        onPressed: onTap,
      ),
      const SizedBox(height: 4),
      Text(label,
          style: const TextStyle(fontSize: 11, color: Colors.white60)),
    ]);
  }
}

// The round profile picture of a player
class _Face extends StatefulWidget {
  final String uid;
  final String name;
  final double radius;

  const _Face(this.uid, this.name, this.radius);

  @override
  State<_Face> createState() => _FaceState();
}

class _FaceState extends State<_Face> {
  String photo = '';
  MemoryImage? image;
  StreamSubscription<dynamic>? sub;

  @override
  void initState() {
    super.initState();
    load();
  }

  void load() {
    sub?.cancel();
    photo = '';
    image = null;
    if (widget.uid.isEmpty) return;
    sub = FirebaseFirestore.instance
        .collection('users')
        .doc(widget.uid)
        .snapshots()
        .listen((s) {
      final next = (s.data()?['photo'] ?? '').toString();
      if (next == photo || !mounted) return;
      setState(() {
        photo = next;
        try {
          image = next.isEmpty ? null : MemoryImage(base64Decode(next));
        } catch (_) {
          image = null;
        }
      });
    }, onError: (_) {});
  }

  @override
  void didUpdateWidget(_Face old) {
    super.didUpdateWidget(old);
    if (old.uid != widget.uid) load();
  }

  @override
  void dispose() {
    sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.name;
    return CircleAvatar(
      radius: widget.radius,
      backgroundColor: const Color(0xFF0F1E36),
      backgroundImage: image,
      child: image == null
          ? Text(name.isEmpty ? '?' : name[0].toUpperCase(),
              style: TextStyle(
                  fontSize: widget.radius * 0.75, fontWeight: FontWeight.bold))
          : null,
    );
  }
}
