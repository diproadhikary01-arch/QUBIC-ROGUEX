import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

final _fs = FirebaseFirestore.instance;

/// uid -> 'owner' | 'admin'. There is exactly one owner (config/admin).
final ValueNotifier<Map<String, String>> staffMap =
    ValueNotifier<Map<String, String>>({});

StreamSubscription? _usersSub;
StreamSubscription? _ownerSub;
String _ownerUid = '';
Set<String> _admins = {};

void _rebuild() {
  final m = <String, String>{};
  for (final id in _admins) {
    m[id] = 'admin';
  }
  if (_ownerUid.isNotEmpty) m[_ownerUid] = 'owner';
  staffMap.value = m;
}

void startStaffListener() {
  _usersSub?.cancel();
  _ownerSub?.cancel();
  _ownerSub = _fs.collection('config').doc('admin').snapshots().listen((d) {
    _ownerUid = (d.data()?['uid'] ?? '').toString();
    _rebuild();
  }, onError: (_) {});
  _usersSub = _fs.collection('users').snapshots().listen((s) {
    final a = <String>{};
    for (final d in s.docs) {
      if ((d.data()['staff'] ?? '').toString() == 'admin') a.add(d.id);
    }
    _admins = a;
    _rebuild();
  }, onError: (_) {});
}

void stopStaffListener() {
  _usersSub?.cancel();
  _ownerSub?.cancel();
  _usersSub = null;
  _ownerSub = null;
  _ownerUid = '';
  _admins = {};
  staffMap.value = {};
}

/// True only for the one app owner (config/admin).
Stream<bool> ownerStream() {
  final uid = FirebaseAuth.instance.currentUser?.uid;
  return _fs
      .collection('config')
      .doc('admin')
      .snapshots()
      .map((d) => d.data()?['uid'] == uid)
      .handleError((_) {});
}

/// True for the owner AND for anyone given the Admin role.
/// Use this for maps, leaderboard, announcements and other management.
Stream<bool> managerStream() {
  final uid = FirebaseAuth.instance.currentUser?.uid;
  late StreamController<bool> c;
  StreamSubscription? a;
  StreamSubscription? b;
  bool owner = false, staff = false;
  void emit() {
    if (!c.isClosed) c.add(owner || staff);
  }

  c = StreamController<bool>(
    onListen: () {
      a = ownerStream().listen((v) {
        owner = v;
        emit();
      }, onError: (_) {});
      if (uid != null) {
        b = _fs.collection('users').doc(uid).snapshots().listen((d) {
          final st = (d.data()?['staff'] ?? '').toString();
          staff = st == 'admin' || st == 'owner';
          emit();
        }, onError: (_) {});
      }
    },
    onCancel: () {
      a?.cancel();
      b?.cancel();
    },
  );
  return c.stream;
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
