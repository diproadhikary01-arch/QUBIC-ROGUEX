// Voice messages: recording bar and player.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:record/record.dart';

const _blue = Color(0xFF4C8DD9);
const _maxSeconds = 30 * 60; // 30 minutes

String _clock(int seconds) =>
    '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

/// Replaces the message input while recording. Starts at once.
class VoiceRecordBar extends StatefulWidget {
  final VoidCallback onCancel;
  final void Function(String path, int seconds) onSend;

  const VoiceRecordBar({
    required this.onCancel,
    required this.onSend,
    super.key,
  });

  @override
  State<VoiceRecordBar> createState() => _VoiceRecordBarState();
}

class _VoiceRecordBarState extends State<VoiceRecordBar> {
  final _recorder = AudioRecorder();
  final _player = AudioPlayer();
  final List<StreamSubscription<dynamic>> _subs = [];
  StreamSubscription<Amplitude>? _levelSub;
  Timer? _timer;
  final List<double> _levels = []; // loudness, 0 to 1
  int _seconds = 0;
  bool _ready = false;
  bool _done = false;

  // Set once recording has stopped, so it can be heard before sending
  String? _path;
  bool _playing = false;
  Duration _position = Duration.zero;
  Duration _length = Duration.zero;

  @override
  void initState() {
    super.initState();
    _subs.add(_player.onPlayerStateChanged.listen((s) {
      if (mounted) setState(() => _playing = s == PlayerState.playing);
    }));
    _subs.add(_player.onPositionChanged.listen((d) {
      if (mounted) setState(() => _position = d);
    }));
    _subs.add(_player.onDurationChanged.listen((d) {
      if (mounted) setState(() => _length = d);
    }));
    _subs.add(_player.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _position = Duration.zero);
    }));
    _start();
  }

  Future<void> _start() async {
    try {
      if (!await _recorder.hasPermission()) {
        _fail('Allow the microphone to send voice messages');
        return;
      }
      if (!mounted) return;
      final path = '${Directory.systemTemp.path}/voice_'
          '${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          bitRate: 32000,
          sampleRate: 22050,
          numChannels: 1,
        ),
        path: path,
      );
      if (!mounted) return;
      setState(() => _ready = true);
      _levelSub?.cancel();
      _levelSub = _recorder
          .onAmplitudeChanged(const Duration(milliseconds: 150))
          .listen((a) {
        // Silence is about -45 dB, loud speech about 0 dB
        final level = ((a.current + 45) / 45).clamp(0.0, 1.0).toDouble();
        if (mounted) setState(() => _levels.add(level.isNaN ? 0 : level));
      }, onError: (_) {});
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => _seconds++);
        if (_seconds >= _maxSeconds) _review();
      });
    } catch (e) {
      _fail('Could not record: $e');
    }
  }

  void _fail(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    widget.onCancel();
  }

  Future<String?> _stopRecording() async {
    _timer?.cancel();
    _levelSub?.cancel();
    return _recorder.stop();
  }

  // Stops recording and shows the player
  Future<void> _review() async {
    if (_done || !_ready || _path != null) return;
    _ready = false;
    try {
      final path = await _stopRecording();
      if (path == null || _seconds < 1) {
        widget.onCancel();
        return;
      }
      await _player.setReleaseMode(ReleaseMode.stop);
      await _player.setSource(DeviceFileSource(path));
      if (mounted) setState(() => _path = path);
    } catch (e) {
      _fail('Could not record: $e');
    }
  }

  Future<void> _playPause() async {
    try {
      if (_playing) {
        await _player.pause();
      } else {
        await _player.resume();
      }
    } catch (e) {
      debugPrint('preview failed: $e');
    }
  }

  int get _total => _length.inMilliseconds > 0
      ? _length.inMilliseconds
      : _seconds * 1000;

  void _seek(double part) {
    final to = Duration(milliseconds: (_total * part.clamp(0.0, 1.0)).round());
    setState(() => _position = to);
    _player.seek(to).catchError((_) {});
  }

  // Throws the recording away and records a new one
  Future<void> _again() async {
    await _player.stop();
    _delete(_path);
    if (!mounted) return;
    setState(() {
      _path = null;
      _seconds = 0;
      _levels.clear();
      _position = Duration.zero;
      _length = Duration.zero;
    });
    await _start();
  }

  void _delete(String? path) {
    if (path != null) File(path).delete().then((_) {}, onError: (_) {});
  }

  Future<void> _send() async {
    if (_done) return;
    final reviewed = _path;
    if (reviewed == null && !_ready) return;
    _done = true;
    try {
      if (reviewed != null) await _player.stop();
      final path = reviewed ?? await _stopRecording();
      if (path == null || _seconds < 1) {
        widget.onCancel();
        return;
      }
      widget.onSend(path, _seconds);
    } catch (e) {
      _fail('Could not record: $e');
    }
  }

  Future<void> _cancel() async {
    if (_done) return;
    _done = true;
    _timer?.cancel();
    _levelSub?.cancel();
    try {
      if (_path != null) {
        _delete(_path);
      } else {
        await _recorder.cancel();
      }
    } catch (_) {}
    widget.onCancel();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _levelSub?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _player.dispose();
    _recorder.dispose();
    super.dispose();
  }

  Widget _icon(IconData icon, String tip, Color color, VoidCallback? onTap) {
    return IconButton(
      visualDensity: VisualDensity.compact,
      tooltip: tip,
      icon: Icon(icon, color: color),
      onPressed: onTap,
    );
  }

  @override
  Widget build(BuildContext context) {
    final review = _path != null;
    final shown = !review || _playing || _position > Duration.zero
        ? (review ? _position.inSeconds : _seconds)
        : _seconds;
    final progress =
        review && _total > 0 ? _position.inMilliseconds / _total : 1.0;

    return Row(
      children: [
        _icon(Icons.delete, 'Delete', Colors.redAccent, _cancel),
        if (review) _icon(Icons.refresh, 'Record again', _blue, _again),
        Expanded(
          child: Container(
            height: 48,
            padding: const EdgeInsets.only(left: 4, right: 12),
            decoration: BoxDecoration(
              color: const Color(0xFF1456C8),
              borderRadius: BorderRadius.circular(30),
            ),
            child: Row(children: [
              if (review)
                _icon(_playing ? Icons.pause : Icons.play_arrow,
                    _playing ? 'Pause' : 'Play', Colors.white, _playPause)
              else
                _icon(Icons.stop_circle, 'Stop and listen', Colors.white,
                    _ready ? _review : null),
              const SizedBox(width: 4),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) => GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    // Tap or slide to listen from any point
                    onTapDown: review
                        ? (d) => _seek(d.localPosition.dx / box.maxWidth)
                        : null,
                    onHorizontalDragUpdate: review
                        ? (d) => _seek(d.localPosition.dx / box.maxWidth)
                        : null,
                    child: CustomPaint(
                      size: Size(box.maxWidth, 30),
                      painter: _Wave(List.of(_levels), progress, live: !review),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(_clock(shown),
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            ]),
          ),
        ),
        const SizedBox(width: 6),
        IconButton.filled(
          tooltip: 'Send',
          style: IconButton.styleFrom(
            backgroundColor: _blue,
            foregroundColor: Colors.white,
          ),
          icon: const Icon(Icons.send),
          onPressed: (_ready || review) ? _send : null,
        ),
      ],
    );
  }
}

// The bars of a recording
class _Wave extends CustomPainter {
  final List<double> levels;
  final double progress;
  final bool live;

  const _Wave(this.levels, this.progress, {required this.live});

  @override
  void paint(Canvas canvas, Size size) {
    const step = 5.0;
    final count = (size.width / step).floor();
    if (count <= 0) return;
    for (var i = 0; i < count; i++) {
      var level = 0.0;
      if (live) {
        // The newest sound comes in from the right
        final at = levels.length - count + i;
        if (at >= 0) level = levels[at];
      } else if (levels.isNotEmpty) {
        level = levels[i * levels.length ~/ count];
      }
      final height = 3.0 + level * (size.height - 3);
      final paint = Paint()
        ..color = i / count <= progress ? Colors.white : Colors.white38
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round;
      final x = i * step + 2;
      canvas.drawLine(Offset(x, (size.height - height) / 2),
          Offset(x, (size.height + height) / 2), paint);
    }
  }

  @override
  bool shouldRepaint(_Wave old) => true;
}

/// Play and pause one voice message.
class VoiceBubble extends StatefulWidget {
  final String url;
  final int seconds;

  const VoiceBubble(this.url, this.seconds, {super.key});

  @override
  State<VoiceBubble> createState() => _VoiceBubbleState();
}

class _VoiceBubbleState extends State<VoiceBubble> {
  // Only one voice message plays at a time
  static _VoiceBubbleState? _current;

  AudioPlayer? _player;
  final List<StreamSubscription<dynamic>> _subs = [];
  bool _playing = false;
  bool _started = false;
  Duration _position = Duration.zero;

  AudioPlayer _create() {
    final p = AudioPlayer();
    _subs.add(p.onPlayerStateChanged.listen((s) {
      if (mounted) setState(() => _playing = s == PlayerState.playing);
    }));
    _subs.add(p.onPositionChanged.listen((d) {
      if (mounted) setState(() => _position = d);
    }));
    _subs.add(p.onPlayerComplete.listen((_) {
      _started = false;
      if (mounted) setState(() => _position = Duration.zero);
    }));
    return p;
  }

  Future<void> _toggle() async {
    final p = _player ??= _create();
    try {
      if (_playing) {
        await p.pause();
        return;
      }
      if (_current != this) _current?._player?.pause();
      _current = this;
      if (_started) {
        await p.resume();
      } else {
        _started = true;
        await p.play(UrlSource(widget.url));
      }
    } catch (e) {
      _started = false;
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Could not play: $e')));
      }
    }
  }

  @override
  void dispose() {
    if (_current == this) _current = null;
    for (final s in _subs) {
      s.cancel();
    }
    _player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.seconds > 0 ? widget.seconds : 1;
    final at = _position.inSeconds;
    return SizedBox(
      width: 190,
      child: Row(
        children: [
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: Icon(
              _playing ? Icons.pause_circle_filled : Icons.play_circle_fill,
              size: 34,
              color: Colors.white,
            ),
            onPressed: _toggle,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: LinearProgressIndicator(
              value:
                  (_position.inMilliseconds / (total * 1000)).clamp(0.0, 1.0)
                      .toDouble(),
              color: Colors.white,
              backgroundColor: Colors.white24,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            _clock(_playing || at > 0 ? at : widget.seconds),
            style: const TextStyle(fontSize: 12),
          ),
        ],
      ),
    );
  }
}
