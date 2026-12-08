import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

const _api =
    'https://api.github.com/repos/diproadhikary01-arch/QUBIC-ROGUEX/releases/latest';

Future<void> checkForUpdate(BuildContext context) async {
  try {
    final info = await PackageInfo.fromPlatform();
    final current = int.tryParse(info.buildNumber) ?? 0;
    final res = await http.get(Uri.parse(_api));
    if (res.statusCode != 200) return;
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final tag = (data['tag_name'] ?? '').toString();
    final latest = int.tryParse(tag.replaceAll('build-', '')) ?? 0;
    if (latest <= current) return;
    final assets = (data['assets'] as List?) ?? [];
    final url = assets.isNotEmpty
        ? assets[0]['browser_download_url'].toString()
        : data['html_url'].toString();
    if (!context.mounted) return;
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Update available'),
        content: const Text(
            'A new version of QUBIC ROGUEX is ready. Update now to get the latest features.'),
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
  } catch (_) {}
}
