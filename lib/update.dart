// Checks GitHub for a new build, downloads it inside the app and installs it.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

// Web links, not api.github.com, so the 60 per hour API limit does not apply
const _repo = 'https://github.com/diproadhikary01-arch/QUBIC-ROGUEX';

const _blue = Color(0xFF1E90FF);
const _wait = Duration(seconds: 15);

// releases/latest redirects to releases/tag/build-N
Future<int> _latestBuild() async {
  final client = http.Client();
  try {
    final req = http.Request('GET', Uri.parse('$_repo/releases/latest'))
      ..followRedirects = false;
    final res = await client.send(req).timeout(_wait);
    final match = RegExp(r'/tag/build-(\d+)$')
        .firstMatch(res.headers['location'] ?? '');
    if (match == null) throw Exception('No release link');
    return int.parse(match.group(1)!);
  } finally {
    client.close();
  }
}

// Finds the APK link of one release; null if it is not uploaded yet
Future<String?> _apkUrl(int build) async {
  final res = await http
      .get(Uri.parse('$_repo/releases/expanded_assets/build-$build'))
      .timeout(_wait);
  if (res.statusCode != 200) throw Exception('No asset list');
  final match = RegExp(r'href="([^"]+\.apk)"').firstMatch(res.body);
  if (match == null) return null;
  return Uri.parse('https://github.com').resolve(match.group(1)!).toString();
}

Future<void> checkForUpdate(BuildContext context, {bool manual = false}) async {
  try {
    final info = await PackageInfo.fromPlatform();
    final current = int.tryParse(info.buildNumber) ?? 0;
    final latest = await _latestBuild();
    if (latest <= current) {
      if (manual && context.mounted) _showLatest(context, current);
      return;
    }
    final url = await _apkUrl(latest);
    if (!context.mounted) return;
    if (url == null) {
      if (manual) {
        _showNotice(context, Icons.hourglass_top, 'Almost There',
            'The new build is still being prepared. Try again shortly.');
      }
      return;
    }
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _UpdateDialog(url, latest, current),
    );
  } catch (e) {
    debugPrint('Update check failed: $e');
    if (manual && context.mounted) {
      _showNotice(context, Icons.wifi_off, 'Signal Lost',
          'Could not check for updates. Check your internet and try again.',
          onRetry: () => checkForUpdate(context, manual: true));
    }
  }
}

// Shown when the person already has the newest build
void _showLatest(BuildContext context, int build) {
  _showNotice(context, Icons.verified, 'Peak Version',
      'Your QUBIC ROGUEX experience is running the latest version.',
      build: build);
}

// One glowing popup for every result of a manual check
void _showNotice(BuildContext context, IconData icon, String title, String text,
    {int? build, VoidCallback? onRetry}) {
  showDialog<void>(
    context: context,
    builder: (d) => Dialog(
      backgroundColor: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.fromLTRB(22, 28, 22, 18),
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
            // The icon pops in once when the popup opens
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.4, end: 1),
              duration: const Duration(milliseconds: 500),
              curve: Curves.easeOutBack,
              builder: (_, scale, child) =>
                  Transform.scale(scale: scale, child: child),
              child: Icon(icon, color: _blue, size: 72),
            ),
            const SizedBox(height: 16),
            Text(title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1)),
            const SizedBox(height: 10),
            Text(text,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, height: 1.5)),
            if (build != null) ...[
              const SizedBox(height: 16),
              _buildBox('Build', build, true),
            ],
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: _blue, foregroundColor: Colors.white),
                onPressed: () {
                  Navigator.pop(d);
                  onRetry?.call();
                },
                child: Text(onRetry == null ? 'Continue' : 'Retry',
                    style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
            if (onRetry != null)
              TextButton(
                onPressed: () => Navigator.pop(d),
                child: const Text('Close',
                    style: TextStyle(color: Colors.white54)),
              ),
          ]),
        ),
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
