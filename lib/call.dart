import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:zego_uikit_prebuilt_call/zego_uikit_prebuilt_call.dart';
import 'package:zego_uikit_signaling_plugin/zego_uikit_signaling_plugin.dart';
import 'zego_config.dart';

final navigatorKey = GlobalKey<NavigatorState>();

Future<void> setupCalls() async {
  ZegoUIKitPrebuiltCallInvitationService().setNavigatorKey(navigatorKey);
  await ZegoUIKit().initLog();
}

Future<void> startCalls() async {
  final u = FirebaseAuth.instance.currentUser;
  if (u == null) return;
  await ZegoUIKitPrebuiltCallInvitationService().init(
    appID: zegoAppId,
    appSign: zegoAppSign,
    userID: u.uid,
    userName: u.displayName ?? 'Player',
    plugins: [ZegoUIKitSignalingPlugin()],
  );
}

Future<void> stopCalls() async {
  await ZegoUIKitPrebuiltCallInvitationService().uninit();
}

List<Widget> callButtons(String uid, String name) {
  Widget btn(bool video) => ZegoSendCallInvitationButton(
        isVideoCall: video,
        resourceID: 'zego_call',
        invitees: [ZegoUIKitUser(id: uid, name: name)],
        iconSize: const Size(36, 36),
        buttonSize: const Size(46, 46),
      );
  return [btn(false), btn(true)];
}
