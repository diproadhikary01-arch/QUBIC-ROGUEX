import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:agora_rtc_engine/agora_rtc_engine.dart';
import 'package:permission_handler/permission_handler.dart';
import 'agora_config.dart';

final navigatorKey = GlobalKey<NavigatorState>();
final _db = FirebaseFirestore.instance;
StreamSubscription? _sub;
bool _showing = false;

Future<void> setupCalls() async {}

Future<void> startCalls() async {
  final u = FirebaseAuth.instance.currentUser;
  if (u == null) return;
  _sub?.cancel();
  _sub = _db
      .collection('calls')
      .where('to', isEqualTo: u.uid)
      .where('status', isEqualTo: 'ringing')
      .snapshots()
      .listen((s) {
    if (s.docs.isEmpty || _showing) return;
    final d = s.docs.first;
    final ts = d.data()['time'] as Timestamp?;
    if (ts != null &&
        DateTime.now().difference(ts.toDate()).inSeconds > 60) {
      return;
    }
    _showing = true;
    navigatorKey.currentState
        ?.push(MaterialPageRoute(builder: (_) => IncomingCall(d.id, d.data())))
        .then((_) => _showing = false);
  });
}

Future<void> stopCalls() async {
  await _sub?.cancel();
  _sub = null;
}

Future<void> placeCall(
    BuildContext context, String toUid, String toName, bool video) async {
  final u = FirebaseAuth.instance.currentUser!;
  final ref = await _db.collection('calls').add({
    'from': u.uid,
    'fromName': u.displayName ?? 'Player',
    'to': toUid,
    'video': video,
    'status': 'ringing',
    'channel': 'call_${DateTime.now().millisecondsSinceEpoch}',
    'time': FieldValue.serverTimestamp(),
  });
  if (!context.mounted) return;
  Navigator.push(
      context,
      MaterialPageRoute(
          builder: (_) => CallScreen(ref.id, toName, video, caller: true)));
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

class IncomingCall extends StatelessWidget {
  final String id;
  final Map<String, dynamic> data;
  const IncomingCall(this.id, this.data, {super.key});

  @override
  Widget build(BuildContext context) {
    final video = data['video'] == true;
    final name = (data['fromName'] ?? 'Player').toString();
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _db.collection('calls').doc(id).snapshots(),
      builder: (c, s) {
        final st = s.data?.data()?['status'];
        if (st == 'ended' || st == 'declined') {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted) Navigator.of(context).maybePop();
          });
        }
        return Scaffold(
          backgroundColor: const Color(0xFF050A14),
          body: SafeArea(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(video ? Icons.videocam : Icons.call,
                    size: 70, color: const Color(0xFF1E90FF)),
                const SizedBox(height: 20),
                Text(name,
                    style: const TextStyle(
                        fontSize: 30, fontWeight: FontWeight.bold)),
                Text(video ? 'Incoming video call' : 'Incoming voice call',
                    style: const TextStyle(color: Colors.white60)),
                const SizedBox(height: 60),
                Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                  FloatingActionButton(
                    heroTag: 'decline',
                    backgroundColor: Colors.red,
                    onPressed: () async {
                      await _db
                          .collection('calls')
                          .doc(id)
                          .update({'status': 'declined'});
                      if (context.mounted) Navigator.pop(context);
                    },
                    child: const Icon(Icons.call_end, color: Colors.white),
                  ),
                  FloatingActionButton(
                    heroTag: 'accept',
                    backgroundColor: Colors.green,
                    onPressed: () async {
                      await _db
                          .collection('calls')
                          .doc(id)
                          .update({'status': 'accepted'});
                      if (!context.mounted) return;
                      Navigator.pushReplacement(
                          context,
                          MaterialPageRoute(
                              builder: (_) =>
                                  CallScreen(id, name, video, caller: false)));
                    },
                    child: const Icon(Icons.call, color: Colors.white),
                  ),
                ]),
              ],
            ),
          ),
        );
      },
    );
  }
}

class CallScreen extends StatefulWidget {
  final String id;
  final String name;
  final bool video;
  final bool caller;
  const CallScreen(this.id, this.name, this.video,
      {required this.caller, super.key});
  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  RtcEngine? engine;
  int? remoteUid;
  bool joined = false, muted = false, camOff = false;
  String status = 'Connecting...';
  StreamSubscription? sub;

  @override
  void initState() {
    super.initState();
    init();
  }

  Future<void> init() async {
    try {
      await [Permission.microphone, if (widget.video) Permission.camera]
          .request();
      final doc = await _db.collection('calls').doc(widget.id).get();
      final channel = (doc.data()?['channel'] ?? widget.id).toString();
      engine = createAgoraRtcEngine();
      await engine!.initialize(const RtcEngineContext(
          appId: agoraAppId,
          channelProfile: ChannelProfileType.channelProfileCommunication));
      engine!.registerEventHandler(RtcEngineEventHandler(
        onJoinChannelSuccess: (c, e) {
          if (mounted) {
            setState(() {
              joined = true;
              status = widget.caller ? 'Ringing...' : 'Connected';
            });
          }
        },
        onUserJoined: (c, uid, e) {
          if (mounted) setState(() {
                remoteUid = uid;
                status = 'Connected';
              });
        },
        onUserOffline: (c, uid, r) => hangup(),
      ));
      if (widget.video) {
        await engine!.enableVideo();
        await engine!.startPreview();
      } else {
        await engine!.enableAudio();
      }
      await engine!.joinChannel(
          token: '',
          channelId: channel,
          uid: 0,
          options: const ChannelMediaOptions());
      sub = _db.collection('calls').doc(widget.id).snapshots().listen((s) {
        final st = s.data()?['status'];
        if (st == 'ended' || st == 'declined') {
          if (mounted) {
            setState(() => status = 'Call ended');
            Future.delayed(const Duration(seconds: 1), leave);
          }
        }
      });
    } catch (e) {
      if (mounted) setState(() => status = 'Error: $e');
    }
  }

  Future<void> leave() async {
    sub?.cancel();
    try {
      await engine?.leaveChannel();
      await engine?.release();
    } catch (_) {}
    engine = null;
    if (mounted) Navigator.of(context).maybePop();
  }

  Future<void> hangup() async {
    try {
      await _db.collection('calls').doc(widget.id).update({'status': 'ended'});
    } catch (_) {}
    await leave();
  }

  @override
  void dispose() {
    sub?.cancel();
    engine?.release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF050A14),
      body: SafeArea(
        child: Stack(children: [
          Positioned.fill(
            child: widget.video && remoteUid != null && engine != null
                ? AgoraVideoView(
                    controller: VideoViewController.remote(
                        rtcEngine: engine!,
                        canvas: VideoCanvas(uid: remoteUid),
                        connection: RtcConnection(channelId: widget.id)))
                : Center(
                    child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.person,
                              size: 90, color: Color(0xFF1E90FF)),
                          const SizedBox(height: 14),
                          Text(widget.name,
                              style: const TextStyle(
                                  fontSize: 28, fontWeight: FontWeight.bold)),
                          Text(status,
                              style: const TextStyle(color: Colors.white60)),
                        ]),
                  ),
          ),
          if (widget.video && joined && engine != null)
            Positioned(
              right: 12,
              top: 12,
              width: 110,
              height: 150,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: AgoraVideoView(
                    controller: VideoViewController(
                        rtcEngine: engine!,
                        canvas: const VideoCanvas(uid: 0))),
              ),
            ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 30,
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
              FloatingActionButton(
                heroTag: 'mute',
                backgroundColor: muted ? Colors.white : Colors.white24,
                onPressed: () {
                  setState(() => muted = !muted);
                  engine?.muteLocalAudioStream(muted);
                },
                child: Icon(muted ? Icons.mic_off : Icons.mic,
                    color: muted ? Colors.black : Colors.white),
              ),
              FloatingActionButton(
                heroTag: 'end',
                backgroundColor: Colors.red,
                onPressed: hangup,
                child: const Icon(Icons.call_end, color: Colors.white),
              ),
              if (widget.video)
                FloatingActionButton(
                  heroTag: 'cam',
                  backgroundColor: camOff ? Colors.white : Colors.white24,
                  onPressed: () {
                    setState(() => camOff = !camOff);
                    engine?.muteLocalVideoStream(camOff);
                  },
                  child: Icon(camOff ? Icons.videocam_off : Icons.videocam,
                      color: camOff ? Colors.black : Colors.white),
                ),
            ]),
          ),
        ]),
      ),
    );
  }
}
