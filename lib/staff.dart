import 'dart:async';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

/// uid -> 'owner' | 'admin' (only staff are in the map)
final ValueNotifier<Map<String, String>> staffMap =
    ValueNotifier<Map<String, String>>({});

StreamSubscription? _staffSub;

void startStaffListener() {
  _staffSub?.cancel();
  _staffSub = FirebaseFirestore.instance
      .collection('users')
      .snapshots()
      .listen((s) {
    final m = <String, String>{};
    for (final d in s.docs) {
      final st = (d.data()['staff'] ?? '').toString();
      if (st == 'owner' || st == 'admin') m[d.id] = st;
    }
    staffMap.value = m;
  }, onError: (_) {});
}

void stopStaffListener() {
  _staffSub?.cancel();
  _staffSub = null;
  staffMap.value = {};
}

/// Small OWNER / ADMIN tag. Shows nothing for normal members.
class StaffBadge extends StatelessWidget {
  final String uid;
  final double size;
  const StaffBadge({required this.uid, this.size = 11, super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Map<String, String>>(
      valueListenable: staffMap,
      builder: (context, m, _) {
        final st = m[uid];
        if (st == null) return const SizedBox.shrink();
        final owner = st == 'owner';
        final c = owner ? const Color(0xFFFFC107) : const Color(0xFF1E90FF);
        return Container(
          padding: EdgeInsets.symmetric(horizontal: size * 0.6, vertical: 2),
          decoration: BoxDecoration(
            color: c.withOpacity(0.15),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: c, width: 1),
          ),
          child: Text(
            owner ? 'OWNER' : 'ADMIN',
            style: TextStyle(
              color: c,
              fontSize: size,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.5,
            ),
          ),
        );
      },
    );
  }
}
