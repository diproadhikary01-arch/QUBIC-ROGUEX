import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:google_sign_in/google_sign_in.dart';

const blue = Color(0xFF1E90FF);

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final email = TextEditingController();
  final pass = TextEditingController();
  final name = TextEditingController();

  bool reg = false, busy = false, hide = true;

  Future<void> go() async {
    if (busy) return;

    setState(() => busy = true);

    final auth = FirebaseAuth.instance;

    try {
      if (reg) {
        final c = await auth.createUserWithEmailAndPassword(
          email: email.text.trim(),
          password: pass.text,
        );

        await c.user!.updateDisplayName(name.text.trim());

        await FirebaseFirestore.instance
            .collection('users')
            .doc(c.user!.uid)
            .set({
          'name': name.text.trim(),
          'email': email.text.trim(),
          'ffUid': '',
          'role': '',
        });
      } else {
        await auth.signInWithEmailAndPassword(
          email: email.text.trim(),
          password: pass.text,
        );
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message ?? e.code)),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  Future<void> google() async {
    if (busy) return;

    setState(() => busy = true);

    try {
      final googleSignIn = GoogleSignIn();
      // Sign out first so the account list is shown every time
      await googleSignIn.signOut();
      final account = await googleSignIn.signIn();
      if (account == null) return; // The user closed the account list

      final auth = await account.authentication;
      final c = await FirebaseAuth.instance.signInWithCredential(
        GoogleAuthProvider.credential(
          accessToken: auth.accessToken,
          idToken: auth.idToken,
        ),
      );
      final user = c.user!;

      final doc =
          FirebaseFirestore.instance.collection('users').doc(user.uid);
      final data = (await doc.get()).data() ?? <String, dynamic>{};

      // The "last seen" ping may create the document first, so check the name
      if ((data['name'] ?? '').toString().isEmpty) {
        await doc.set({
          'name': user.displayName ?? 'Player',
          'email': user.email ?? '',
          'ffUid': '',
          'role': '',
        }, SetOptions(merge: true));
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message ?? e.code)),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  Widget field(
    TextEditingController c,
    String hint,
    IconData icon, {
    bool isPass = false,
    TextInputType? type,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: const Color(0xFF0A1220),
        borderRadius: BorderRadius.circular(40),
        border: Border.all(color: blue.withOpacity(0.7)),
        boxShadow: [
          BoxShadow(
            color: blue.withOpacity(0.25),
            blurRadius: 12,
          ),
        ],
      ),
      child: TextField(
        controller: c,
        obscureText: isPass && hide,
        keyboardType: type,
        style: const TextStyle(color: Colors.white),
        decoration: InputDecoration(
          border: InputBorder.none,
          hintText: hint,
          hintStyle: const TextStyle(color: Colors.grey),
          prefixIcon: Icon(icon, color: Colors.white),
          suffixIcon: isPass
              ? IconButton(
                  icon: Icon(
                    hide ? Icons.visibility_off : Icons.visibility,
                    color: Colors.grey,
                  ),
                  onPressed: () {
                    setState(() => hide = !hide);
                  },
                )
              : null,
          contentPadding: const EdgeInsets.symmetric(vertical: 18),
        ),
      ),
    );
  }

  @override
  void dispose() {
    email.dispose();
    pass.dispose();
    name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      resizeToAvoidBottomInset: true,

      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              keyboardDismissBehavior:
                  ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.symmetric(
                horizontal: 24,
                vertical: 24,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: constraints.maxHeight - 48,
                ),
                child: IntrinsicHeight(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Image.asset(
                        'assets/icon.png',
                        height: 180,
                        errorBuilder: (_, __, ___) =>
                            const Icon(
                          Icons.shield,
                          size: 120,
                          color: blue,
                        ),
                      ),

                      const SizedBox(height: 12),

                      RichText(
                        text: const TextSpan(
                          style: TextStyle(
                            fontSize: 34,
                            fontWeight: FontWeight.w900,
                            fontStyle: FontStyle.italic,
                          ),
                          children: [
                            TextSpan(
                              text: 'QUBIC ',
                              style: TextStyle(color: Colors.white),
                            ),
                            TextSpan(
                              text: 'ROGUEX',
                              style: TextStyle(color: blue),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 8),

                      Text(
                        reg ? 'CREATE ACCOUNT' : 'WELCOME BACK',
                        style: const TextStyle(
                          color: Colors.white,
                          letterSpacing: 6,
                          fontStyle: FontStyle.italic,
                          fontWeight: FontWeight.w600,
                        ),
                      ),

                      const SizedBox(height: 32),

                      if (reg)
                        field(
                          name,
                          'Game Name',
                          Icons.person_outline,
                        ),

                      field(
                        email,
                        'Email Address',
                        Icons.mail_outline,
                        type: TextInputType.emailAddress,
                      ),

                      field(
                        pass,
                        'Password (min 6)',
                        Icons.lock_outline,
                        isPass: true,
                      ),

                      const SizedBox(height: 8),

                      GestureDetector(
                        onTap: busy ? null : go,
                        child: Container(
                          width: double.infinity,
                          height: 56,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(40),
                            gradient: const LinearGradient(
                              colors: [
                                Color(0xFF00A2FF),
                                Color(0xFF0050E6),
                              ],
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: blue.withOpacity(0.6),
                                blurRadius: 18,
                              ),
                            ],
                          ),
                          child: busy
                              ? const SizedBox(
                                  width: 24,
                                  height: 24,
                                  child: CircularProgressIndicator(
                                    color: Colors.white,
                                    strokeWidth: 2,
                                  ),
                                )
                              : Text(
                                  reg ? 'SIGN UP' : 'LOGIN',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                        ),
                      ),

                      const SizedBox(height: 16),

                      SizedBox(
                        width: double.infinity,
                        height: 56,
                        child: OutlinedButton(
                          onPressed: busy ? null : google,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            backgroundColor: const Color(0xFF0A1220),
                            side: BorderSide(color: blue.withOpacity(0.7)),
                            shape: const StadiumBorder(),
                          ),
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                'G',
                                style: TextStyle(
                                  color: blue,
                                  fontSize: 22,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              SizedBox(width: 12),
                              Text(
                                'Continue with Google',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                      const SizedBox(height: 24),

                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            reg
                                ? 'Already have an account? '
                                : "Don't have an account? ",
                            style: const TextStyle(
                              color: Colors.white70,
                            ),
                          ),

                          GestureDetector(
                            onTap: () {
                              setState(() => reg = !reg);
                            },
                            child: Text(
                              reg ? 'Login' : 'Sign Up',
                              style: const TextStyle(
                                color: blue,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
