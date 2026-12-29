// Checks GitHub for a new build, downloads it inside the app and installs it.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

const _api =
    'https://api.github.com/repos/diproadhikary01-arch/QUBIC-ROGUEX/releases/latest';

const _blue = Color(0xFF1E90FF);

void _msg(BuildContext context, String text) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
}

Future<void> checkForUpdate(BuildContext context, {bool manual = false}) async {
  try {
    final info = await PackageInfo.fromPlatform();
    final current = int.tryParse(info.buildNumber) ?? 0;
    final res = await http.get(Uri.parse(_api));
    if (res.statusCode != 200) {
      if (manual) _msg(context, 'No release found (code ${res.statusCode})');
      return;
    }
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final tag = (data['tag_name'] ?? '').toString();
    final latest = int.tryParse(tag.replaceAll('build-', '')) ?? 0;
    if (latest <= current) {
      if (manual) {
        _showLatest(context, current);
      }
      return;
    }
    final assets = (data['assets'] as List?) ?? [];
    if (assets.isEmpty) {
      if (manual) _msg(context, 'The new build is not ready yet. Try later.');
      return;
    }
    final url = assets[0]['browser_download_url'].toString();
    if (!context.mounted) return;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _UpdateDialog(url, latest, current),
    );
  } catch (e) {
    if (manual) _msg(context, 'Update check failed: $e');
  }
}

// Shown when the person checks and already has the newest build
void _showLatest(BuildContext context, int build) {
  if (!context.mounted) return;
  showDialog<void>(
    context: context,
    builder: (d) => Dialog(
      backgroundColor: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.fromLTRB(22, 26, 22, 14),
        decoration: BoxDecoration(
          color: const Color(0xFF07101F),
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: _blue, width: 1.4),
          boxShadow: [
            BoxShadow(color: _blue.withOpacity(0.45), blurRadius: 28),
          ],
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.verified, color: _blue, size: 62),
          const SizedBox(height: 14),
          const Text("YOU'RE UP TO DATE",
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 2)),
          const SizedBox(height: 14),
          _buildBox('LATEST BUILD', build, true),
          const SizedBox(height: 10),
          TextButton(
              onPressed: () => Navigator.pop(d), child: const Text('OK')),
        ]),
      ),
    ),
  );
}

// Small card that shows one build number
Widget _buildBox(String label, int build, bool latest) {
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    decoration: BoxDecoration(
      color: latest ? _blue.withOpacity(0.18) : Colors.white10,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: latest ? _blue : Colors.white24),
    ),
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      Text(label,
          style: TextStyle(
              fontSize: 9,
              letterSpacing: 1.2,
              fontWeight: FontWeight.w700,
              color: latest ? _blue : Colors.white54)),
      const SizedBox(height: 2),
      Text('#$build',
          style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w900,
              color: latest ? Colors.white : Colors.white54)),
    ]),
  );
}

class _UpdateDialog extends StatefulWidget {
  final String url;
  final int latest;
  final int current;

  const _UpdateDialog(this.url, this.latest, this.current);

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  http.Client? _client;
  String? _file;
  String? _error;
  bool _busy = false;
  double? _progress;
  int _mb = 0;

  Future<void> _download() async {
    setState(() {
      _busy = true;
      _error = null;
      _progress = null;
      _mb = 0;
    });
    final client = http.Client();
    _client = client;
    IOSink? sink;
    try {
      final res = await client.send(http.Request('GET', Uri.parse(widget.url)));
      if (res.statusCode != 200) {
        throw Exception('Server said ${res.statusCode}');
      }
      final total = res.contentLength ?? 0;
      final file = File('${Directory.systemTemp.path}/qubic_update.apk');
      sink = file.openWrite();
      var got = 0;
      var shown = -1;
      await for (final part in res.stream) {
        sink.add(part);
        got += part.length;
        // Redraw only when the percent or the size changes
        final step = total > 0 ? got * 100 ~/ total : got ~/ (1024 * 1024);
        if (step != shown && mounted) {
          shown = step;
          setState(() {
            _progress = total > 0 ? got / total : null;
            _mb = got ~/ (1024 * 1024);
          });
        }
      }
      await sink.close();
      sink = null;
      if (total > 0 && got != total) throw Exception('Download incomplete');
      if (!mounted) return;
      setState(() {
        _file = file.path;
        _busy = false;
      });
      await _install();
    } catch (e) {
      try {
        await sink?.close();
      } catch (_) {}
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Download failed. Check your internet and try again.';
        });
      }
    } finally {
      client.close();
    }
  }

  // Shows a message only when the installer reports a problem
  Future<void> _install() async {
    final path = _file;
    if (path == null) return;
    setState(() => _error = null);
    String? problem;
    try {
      final result = await OpenFilex.open(
        path,
        type: 'application/vnd.android.package-archive',
      ).timeout(const Duration(seconds: 10));
      if (result.type != ResultType.done) problem = result.message;
    } catch (e) {
      problem = 'Error: $e';
    }
    if (mounted) setState(() => _error = problem);
  }

  @override
  void dispose() {
    _client?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ready = _file != null;
    final percent =
        _progress == null ? '$_mb MB' : '${(_progress! * 100).floor()}%';
    return Dialog(
      backgroundColor: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.fromLTRB(22, 24, 22, 12),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF0B2244), Color(0xFF050A14)],
          ),
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: _blue, width: 1.4),
          boxShadow: [
            BoxShadow(color: _blue.withOpacity(0.45), blurRadius: 28),
          ],
        ),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 76,
              height: 76,
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.black,
                border: Border.all(color: _blue, width: 2),
                boxShadow: [
                  BoxShadow(color: _blue.withOpacity(0.6), blurRadius: 18),
                ],
              ),
              child: ClipOval(child: Image.asset('assets/icon.png')),
            ),
            const SizedBox(height: 16),
            Text(ready ? 'READY TO INSTALL' : 'NEW UPDATE',
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 2.5)),
            const SizedBox(height: 4),
            const Text('QUBIC ROGUEX',
                style: TextStyle(
                    color: _blue,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 3)),
            const SizedBox(height: 16),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Flexible(child: _buildBox('YOUR BUILD', widget.current, false)),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Icon(Icons.double_arrow, color: _blue),
              ),
              Flexible(child: _buildBox('LATEST BUILD', widget.latest, true)),
            ]),
            const SizedBox(height: 16),
            Text(
                ready
                    ? 'Your upgrade is locked and loaded. If Android asks, '
                        'allow installs, then tap Install Now again.'
                    : 'A sharper, stronger version is here. Gear up and '
                        'stay ahead with your squad.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, height: 1.5)),
            const SizedBox(height: 10),
            const Text('Together We Rise',
                style: TextStyle(color: _blue, fontStyle: FontStyle.italic)),
            if (_busy) ...[
              const SizedBox(height: 18),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                    value: _progress,
                    minHeight: 8,
                    color: _blue,
                    backgroundColor: Colors.white12),
              ),
              const SizedBox(height: 8),
              Text('Powering up... $percent'),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.redAccent)),
              TextButton(
                onPressed: () => launchUrl(Uri.parse(widget.url),
                    mode: LaunchMode.externalApplication),
                child: const Text('Use browser'),
              ),
            ],
            const SizedBox(height: 18),
            if (!_busy)
              SizedBox(
                width: double.infinity,
                height: 50,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                      backgroundColor: _blue, foregroundColor: Colors.white),
                  onPressed: ready ? _install : _download,
                  child: Text(ready ? 'INSTALL NOW' : 'UPGRADE NOW',
                      style: const TextStyle(
                          fontWeight: FontWeight.w800, letterSpacing: 2)),
                ),
              ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(_busy ? 'Cancel' : 'Maybe later',
                  style: const TextStyle(color: Colors.white54)),
            ),
          ]),
        ),
      ),
    );
  }
}
