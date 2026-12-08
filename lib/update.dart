import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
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
    final url = assets.isNotEmpty
        ? assets[0]['browser_download_url'].toString()
        : data['html_url'].toString();
    if (!context.mounted) return;
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Update available'),
        content: Text(
            'Build $latest is ready. You are on build $current. Update now to get the latest features.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Later')),
          FilledButton(
              onPressed: () {
                launchUrl(Uri.parse(url),
                    mode: LaunchMode.externalApplication);
                Navigator.pop(context);
              },
              child: const Text('Update')),
        ],
      ),
    );
  } catch (e) {
    if (manual) _msg(context, 'Update check failed: $e');
  }
}
