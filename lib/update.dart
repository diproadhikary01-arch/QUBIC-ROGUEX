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
        _msg(context, 'You are on the latest version (build $current)');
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

  // Shows what the installer answered, so we can find the real problem
  Future<void> _install() async {
    final path = _file;
    if (path == null) return;
    setState(() => _error = null);
    String info;
    try {
      final result = await OpenFilex.open(
        path,
        type: 'application/vnd.android.package-archive',
      ).timeout(const Duration(seconds: 10));
      info = '${result.type.name}: ${result.message}';
    } catch (e) {
      info = 'Error: $e';
    }
    if (mounted) setState(() => _error = info);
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
    return AlertDialog(
      title: const Text('Update available v2'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(ready
              ? 'Download complete. Tap Install. If Android asks, allow '
                  'this app to install updates, then tap Install again.'
              : 'Build ${widget.latest} is ready. You are on build '
                  '${widget.current}.'),
          if (_busy) ...[
            const SizedBox(height: 16),
            LinearProgressIndicator(value: _progress),
            const SizedBox(height: 6),
            Text('Downloading... $percent'),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(color: Colors.redAccent)),
          ],
        ],
      ),
      actions: [
        if (_error != null)
          TextButton(
            onPressed: () => launchUrl(Uri.parse(widget.url),
                mode: LaunchMode.externalApplication),
            child: const Text('Use browser'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(_busy ? 'Cancel' : 'Later'),
        ),
        if (!_busy)
          FilledButton(
            onPressed: ready ? _install : _download,
            child: Text(ready ? 'Install' : 'Update'),
          ),
      ],
    );
  }
}
