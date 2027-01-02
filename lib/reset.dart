// Password reset with a 6 digit email code (login and Change Password).
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

// Put your Cloudflare Worker address here, without a slash at the end
const _server = 'https://roguex-push.diproadhikary01.workers.dev';

const _blue = Color(0xFF1E90FF);

class ResetPassword extends StatefulWidget {
  final String email;
  const ResetPassword({super.key, this.email = ''});

  @override
  State<ResetPassword> createState() => _ResetPasswordState();
}

class _ResetPasswordState extends State<ResetPassword> {
  late final email = TextEditingController(text: widget.email);
  final code = TextEditingController();
  final pass = TextEditingController();
  final again = TextEditingController();
  bool sent = false, busy = false, hide = true;

  void say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<bool> call(String path, Map<String, String> data) async {
    setState(() => busy = true);
    try {
      final res = await http
          .post(Uri.parse('$_server/reset/$path'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode(data))
          .timeout(const Duration(seconds: 20));
      if (res.statusCode == 200 && jsonDecode(res.body)['ok'] == true) {
        return true;
      }
      say((jsonDecode(res.body)['error'] ?? 'Something went wrong').toString());
    } catch (_) {
      say('Could not reach the server. Try again.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
    return false;
  }

  Future<void> send() async {
    if (await call('send', {'email': email.text.trim()})) {
      if (!mounted) return;
      setState(() => sent = true);
      say('Code sent. Check Spam too.');
    }
  }

  Future<void> confirm() async {
    if (code.text.trim().length != 6) return say('Enter the 6 digit code');
    if (pass.text.length < 6) return say('Password needs 6 characters');
    if (pass.text != again.text) return say('Passwords do not match');
    final address = email.text.trim();
    final ok = await call('confirm', {
      'email': address,
      'code': code.text.trim(),
      'password': pass.text,
    });
    if (!ok || !mounted) return;

    // Keeps a logged-in player signed in with the new password
    final auth = FirebaseAuth.instance;
    if (auth.currentUser != null) {
      try {
        await auth.signInWithEmailAndPassword(
            email: address, password: pass.text);
      } catch (_) {}
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: const Color(0xFF07101F),
        icon: const Icon(Icons.verified, color: _blue, size: 60),
        title: const Text('Password Updated'),
        content: const Text('Your account is secured with the new password.',
            textAlign: TextAlign.center),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(d),
              child: const Text('Continue')),
        ],
      ),
    );
    if (mounted) Navigator.pop(context);
  }

  Widget field(TextEditingController c, String label, IconData icon,
      {bool secret = false, bool locked = false, TextInputType? type}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: TextField(
        controller: c,
        readOnly: locked,
        obscureText: secret && hide,
        keyboardType: type,
        style: const TextStyle(color: Colors.white),
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: Icon(icon, color: _blue),
          suffixIcon: secret
              ? IconButton(
                  icon: Icon(hide ? Icons.visibility_off : Icons.visibility),
                  onPressed: () => setState(() => hide = !hide),
                )
              : null,
          filled: true,
          fillColor: const Color(0xFF070D18),
          enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(30),
              borderSide: const BorderSide(color: _blue)),
          focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(30),
              borderSide: const BorderSide(color: _blue, width: 2)),
        ),
      ),
    );
  }

  @override
  void dispose() {
    email.dispose();
    code.dispose();
    pass.dispose();
    again.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF031428),
      appBar: AppBar(
          backgroundColor: const Color(0xFF031428),
          title: const Text('Reset Password')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        const Icon(Icons.lock_reset, color: _blue, size: 80),
        const SizedBox(height: 12),
        const Text('Forgot your password?',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        const Text('We will email you a 6 digit code',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white60)),
        const SizedBox(height: 24),
        field(email, 'Email Address', Icons.mail_outline,
            locked: sent || widget.email.isNotEmpty,
            type: TextInputType.emailAddress),
        if (sent) ...[
          field(code, '6 digit code', Icons.pin, type: TextInputType.number),
          field(pass, 'New password', Icons.lock_outline, secret: true),
          field(again, 'Confirm password', Icons.lock, secret: true),
        ],
        SizedBox(
          height: 52,
          child: FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: _blue, foregroundColor: Colors.white),
            onPressed: busy ? null : (sent ? confirm : send),
            child: busy
                ? const CircularProgressIndicator(color: Colors.white)
                : Text(sent ? 'Update Password' : 'Send Code'),
          ),
        ),
        if (sent)
          TextButton(
              onPressed: busy ? null : send, child: const Text('Resend code')),
      ]),
    );
  }
}
