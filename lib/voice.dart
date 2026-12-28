// Voice messages: recording bar and player.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:record/record.dart';

const _blue = Color(0xFF1E90FF);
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
  Timer? _timer;
  int _seconds = 0;
  bool _ready = false;
  bool _done = false;

  @override
  void initState() {
    super.initState();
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
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => _seconds++);
        if (_seconds >= _maxSeconds) _send();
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

  Future<void> _send() async {
    if (_done || !_ready) return;
    _done = true;
    _timer?.cancel();
    try {
      final path = await _recorder.stop();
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
    try {
      await _recorder.cancel();
    } catch (_) {}
    widget.onCancel();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _recorder.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        IconButton(
          tooltip: 'Delete',
          icon: const Icon(Icons.delete, color: Colors.redAccent),
          onPressed: _cancel,
        ),
        const Icon(Icons.fiber_manual_record,
            color: Colors.redAccent, size: 14),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            _ready ? 'Recording  ${_clock(_seconds)}' : 'Starting...',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        IconButton.filled(
          tooltip: 'Send',
          style: IconButton.styleFrom(
            backgroundColor: _blue,
            foregroundColor: Colors.white,
          ),
          icon: const Icon(Icons.send),
          onPressed: _ready ? _send : null,
        ),
      ],
    );
  }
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
