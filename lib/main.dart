import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'firebase_options.dart';

final auth = FirebaseAuth.instance;
final db = FirebaseFirestore.instance;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: firebaseOptions);
  runApp(const App());
}

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'QUBIC ROGUEX',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        colorSchemeSeed: const Color(0xFF00E676),
        useMaterial3: true,
      ),
      home: StreamBuilder<User?>(
        stream: auth.authStateChanges(),
        builder: (c, s) {
          if (s.connectionState == ConnectionState.waiting) {
            return const Scaffold(body: Center(child: CircularProgressIndicator()));
          }
          return s.data == null ? const LoginPage() : const Home();
        },
      ),
    );
  }
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final email = TextEditingController();
  final pass = TextEditingController();
  final name = TextEditingController();
  bool reg = false, busy = false;

  Future<void> go() async {
    setState(() => busy = true);
    try {
      if (reg) {
        final c = await auth.createUserWithEmailAndPassword(
            email: email.text.trim(), password: pass.text);
        await c.user!.updateDisplayName(name.text.trim());
        await db.collection('users').doc(c.user!.uid).set({
          'name': name.text.trim(),
          'email': email.text.trim(),
          'ffUid': '',
          'rank': '',
          'role': '',
        });
      } else {
        await auth.signInWithEmailAndPassword(
            email: email.text.trim(), password: pass.text);
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message ?? e.code)));
      }
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(children: [
            const Text('QUBIC ROGUEX',
                style: TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF00E676))),
            const SizedBox(height: 24),
            if (reg)
              TextField(
                  controller: name,
                  decoration: const InputDecoration(
                      labelText: 'Game name', border: OutlineInputBorder())),
            if (reg) const SizedBox(height: 12),
            TextField(
                controller: email,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                    labelText: 'Email', border: OutlineInputBorder())),
            const SizedBox(height: 12),
            TextField(
                controller: pass,
                obscureText: true,
                decoration: const InputDecoration(
                    labelText: 'Password (min 6)',
                    border: OutlineInputBorder())),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                  onPressed: busy ? null : go,
                  child: Text(reg ? 'Register' : 'Login')),
            ),
            TextButton(
                onPressed: () => setState(() => reg = !reg),
                child: Text(reg
                    ? 'Already have an account? Login'
                    : 'Create new account')),
          ]),
        ),
      ),
    );
  }
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int i = 0;
  @override
  Widget build(BuildContext context) {
    final pages = [const Inbox(), const ChatView('squad_room'), const Profile()];
    final titles = ['Inbox', 'Squad Room', 'Profile'];
    return Scaffold(
      appBar: AppBar(title: Text('QUBIC ROGUEX • ${titles[i]}')),
      body: pages[i],
      bottomNavigationBar: NavigationBar(
        selectedIndex: i,
        onDestinationSelected: (v) => setState(() => i = v),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.chat), label: 'Inbox'),
          NavigationDestination(icon: Icon(Icons.groups), label: 'Squad'),
          NavigationDestination(icon: Icon(Icons.person), label: 'Profile'),
        ],
      ),
    );
  }
}

class Inbox extends StatelessWidget {
  const Inbox({super.key});
  @override
  Widget build(BuildContext context) {
    final me = auth.currentUser!.uid;
    return StreamBuilder<QuerySnapshot>(
      stream: db.collection('users').snapshots(),
      builder: (c, s) {
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        final docs = s.data!.docs.where((d) => d.id != me).toList();
        if (docs.isEmpty) {
          return const Center(
              child: Text('No players yet. Ask your squad to register.'));
        }
        return ListView(
          children: docs.map((d) {
            final u = d.data() as Map<String, dynamic>;
            final n = (u['name'] ?? '?').toString();
            return ListTile(
              leading: CircleAvatar(child: Text(n.isEmpty ? '?' : n[0].toUpperCase())),
              title: Text(n),
              subtitle: Text('${u['rank'] ?? ''} ${u['role'] ?? ''}'.trim()),
              onTap: () {
                final ids = [me, d.id]..sort();
                Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => Scaffold(
                            appBar: AppBar(title: Text(n)),
                            body: ChatView(ids.join('_')))));
              },
            );
          }).toList(),
        );
      },
    );
  }
}

class ChatView extends StatefulWidget {
  final String chatId;
  const ChatView(this.chatId, {super.key});
  @override
  State<ChatView> createState() => _ChatViewState();
}

class _ChatViewState extends State<ChatView> {
  final ctrl = TextEditingController();

  void send() {
    final t = ctrl.text.trim();
    if (t.isEmpty) return;
    ctrl.clear();
    final u = auth.currentUser!;
    db.collection('chats').doc(widget.chatId).collection('messages').add({
      'text': t,
      'uid': u.uid,
      'name': u.displayName ?? 'Player',
      'time': FieldValue.serverTimestamp(),
    });
  }

  @override
  Widget build(BuildContext context) {
    final me = auth.currentUser!.uid;
    return Column(children: [
      Expanded(
        child: StreamBuilder<QuerySnapshot>(
          stream: db
              .collection('chats')
              .doc(widget.chatId)
              .collection('messages')
              .orderBy('time', descending: true)
              .limit(100)
              .snapshots(),
          builder: (c, s) {
            if (!s.hasData) return const Center(child: CircularProgressIndicator());
            final docs = s.data!.docs;
            return ListView.builder(
              reverse: true,
              padding: const EdgeInsets.all(8),
              itemCount: docs.length,
              itemBuilder: (c, i) {
                final m = docs[i].data() as Map<String, dynamic>;
                final mine = m['uid'] == me;
                return Align(
                  alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    margin: const EdgeInsets.symmetric(vertical: 3),
                    padding: const EdgeInsets.all(10),
                    constraints: BoxConstraints(
                        maxWidth: MediaQuery.of(context).size.width * 0.75),
                    decoration: BoxDecoration(
                      color: mine
                          ? Theme.of(context).colorScheme.primaryContainer
                          : Colors.grey.shade800,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (!mine)
                            Text(m['name'] ?? '',
                                style: const TextStyle(
                                    fontSize: 11,
                                    color: Color(0xFF00E676),
                                    fontWeight: FontWeight.bold)),
                          Text(m['text'] ?? ''),
                        ]),
                  ),
                );
              },
            );
          },
        ),
      ),
      SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Row(children: [
            Expanded(
                child: TextField(
                    controller: ctrl,
                    onSubmitted: (_) => send(),
                    decoration: const InputDecoration(
                        hintText: 'Message...', border: OutlineInputBorder()))),
            IconButton(onPressed: send, icon: const Icon(Icons.send)),
          ]),
        ),
      ),
    ]);
  }
}

class Profile extends StatefulWidget {
  const Profile({super.key});
  @override
  State<Profile> createState() => _ProfileState();
}

class _ProfileState extends State<Profile> {
  final uid = TextEditingController();
  String? rank, role;
  final ranks = ['Bronze', 'Silver', 'Gold', 'Platinum', 'Diamond', 'Heroic', 'Grandmaster'];
  final roles = ['Rusher', 'Sniper', 'Support', 'IGL', 'Leader'];

  @override
  void initState() {
    super.initState();
    db.collection('users').doc(auth.currentUser!.uid).get().then((d) {
      final u = d.data();
      if (u == null || !mounted) return;
      setState(() {
        uid.text = (u['ffUid'] ?? '').toString();
        rank = ranks.contains(u['rank']) ? u['rank'] : null;
        role = roles.contains(u['role']) ? u['role'] : null;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final u = auth.currentUser!;
    return ListView(padding: const EdgeInsets.all(16), children: [
      Center(
          child: CircleAvatar(
              radius: 40,
              child: Text((u.displayName ?? '?')[0].toUpperCase(),
                  style: const TextStyle(fontSize: 32)))),
      const SizedBox(height: 8),
      Center(
          child: Text(u.displayName ?? '',
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold))),
      Center(child: Text(u.email ?? '')),
      const SizedBox(height: 20),
      TextField(
          controller: uid,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
              labelText: 'Free Fire UID', border: OutlineInputBorder())),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(
          value: rank,
          decoration: const InputDecoration(labelText: 'Rank', border: OutlineInputBorder()),
          items: ranks.map((r) => DropdownMenuItem(value: r, child: Text(r))).toList(),
          onChanged: (v) => setState(() => rank = v)),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(
          value: role,
          decoration: const InputDecoration(labelText: 'Squad role', border: OutlineInputBorder()),
          items: roles.map((r) => DropdownMenuItem(value: r, child: Text(r))).toList(),
          onChanged: (v) => setState(() => role = v)),
      const SizedBox(height: 16),
      FilledButton(
          onPressed: () async {
            await db.collection('users').doc(u.uid).set({
              'name': u.displayName ?? '',
              'email': u.email ?? '',
              'ffUid': uid.text.trim(),
              'rank': rank ?? '',
              'role': role ?? '',
            }, SetOptions(merge: true));
            if (context.mounted) {
              ScaffoldMessenger.of(context)
                  .showSnackBar(const SnackBar(content: Text('Saved!')));
            }
          },
          child: const Text('Save')),
      OutlinedButton(onPressed: () => auth.signOut(), child: const Text('Logout')),
    ]);
  }
}
