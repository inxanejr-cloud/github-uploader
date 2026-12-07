import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;

const storage = FlutterSecureStorage();

Map<String, String> ghHeaders(String token) => {
      'Authorization': 'Bearer $token',
      'Accept': 'application/vnd.github+json',
    };

void main() => runApp(const MyApp());

class MyApp extends StatelessWidget {
  const MyApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'GitHub Uploader',
        theme: ThemeData(colorSchemeSeed: Colors.blue, useMaterial3: true),
        home: const LoginPage(),
      );
}

// ---------- 1. Login screen ----------
class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final ctrl = TextEditingController();
  bool loading = true;
  String? error;

  @override
  void initState() {
    super.initState();
    _autoLogin();
  }

  Future<void> _autoLogin() async {
    final saved = await storage.read(key: 'token');
    if (saved != null) {
      await _login(saved);
    } else {
      setState(() => loading = false);
    }
  }

  Future<void> _login(String token) async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final r = await http.get(Uri.parse('https://api.github.com/user'),
          headers: ghHeaders(token));
      if (r.statusCode == 200) {
        await storage.write(key: 'token', value: token);
        final name = jsonDecode(r.body)['login'];
        if (!mounted) return;
        Navigator.pushReplacement(
            context,
            MaterialPageRoute(
                builder: (_) => ReposPage(token: token, user: name)));
      } else {
        setState(() {
          error = 'Token thik na (code ${r.statusCode})';
          loading = false;
        });
      }
    } catch (e) {
      setState(() {
        error = 'Internet somossa: $e';
        loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('GitHub Login')),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  TextField(
                    controller: ctrl,
                    obscureText: true,
                    decoration: const InputDecoration(
                        labelText: 'Personal Access Token',
                        border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 12),
                  if (error != null)
                    Text(error!, style: const TextStyle(color: Colors.red)),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () => _login(ctrl.text.trim()),
                    child: const Text('Login'),
                  ),
                ],
              ),
      ),
    );
  }
}

// ---------- 2. Repo list screen ----------
class ReposPage extends StatefulWidget {
  final String token;
  final String user;
  const ReposPage({super.key, required this.token, required this.user});
  @override
  State<ReposPage> createState() => _ReposPageState();
}

class _ReposPageState extends State<ReposPage> {
  List repos = [];
  bool loading = true;
  String? error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await http.get(
          Uri.parse(
              'https://api.github.com/user/repos?per_page=100&sort=updated'),
          headers: ghHeaders(widget.token));
      if (r.statusCode == 200) {
        setState(() {
          repos = jsonDecode(r.body);
          loading = false;
        });
      } else {
        setState(() {
          error = 'Repo load hoyni (${r.statusCode})';
          loading = false;
        });
      }
    } catch (e) {
      setState(() {
        error = '$e';
        loading = false;
      });
    }
  }

  Future<void> _logout() async {
    await storage.delete(key: 'token');
    if (!mounted) return;
    Navigator.pushReplacement(
        context, MaterialPageRoute(builder: (_) => const LoginPage()));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Hi, ${widget.user}'),
        actions: [
          IconButton(onPressed: _logout, icon: const Icon(Icons.logout))
        ],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : error != null
              ? Center(child: Text(error!))
              : ListView.builder(
                  itemCount: repos.length,
                  itemBuilder: (_, i) {
                    final repo = repos[i];
                    return ListTile(
                      leading: Icon(repo['private'] == true
                          ? Icons.lock
                          : Icons.folder_open),
                      title: Text(repo['name']),
                      onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => UploadPage(
                                    token: widget.token,
                                    fullName: repo['full_name'],
                                    branch: repo['default_branch'],
                                  ))),
                    );
                  },
                ),
    );
  }
}

// ---------- 3. Upload screen ----------
class UploadPage extends StatefulWidget {
  final String token;
  final String fullName;
  final String branch;
  const UploadPage(
      {super.key,
      required this.token,
      required this.fullName,
      required this.branch});
  @override
  State<UploadPage> createState() => _UploadPageState();
}

class _UploadPageState extends State<UploadPage> {
  List<PlatformFile> files = [];
  final folderCtrl = TextEditingController();
  final msgCtrl = TextEditingController();
  final List<String> log = [];
  bool uploading = false;

  Future<void> _pick() async {
    final res = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (res != null) setState(() => files = res.files);
  }

  Future<void> _upload() async {
    setState(() {
      uploading = true;
      log.clear();
    });
    final folder = folderCtrl.text.trim().replaceAll(RegExp(r'^/+|/+$'), '');
    for (final f in files) {
      final path = folder.isEmpty ? f.name : '$folder/${f.name}';
      final url = Uri.parse(
          'https://api.github.com/repos/${widget.fullName}/contents/${Uri.encodeFull(path)}');
      try {
        // File ager theke thakle tar "sha" lagbe (update korar jonno)
        String? sha;
        final g = await http.get(
            url.replace(queryParameters: {'ref': widget.branch}),
            headers: ghHeaders(widget.token));
        if (g.statusCode == 200) sha = jsonDecode(g.body)['sha'];

        final bytes = await File(f.path!).readAsBytes();
        final body = {
          'message': msgCtrl.text.isEmpty ? 'Upload $path' : msgCtrl.text,
          'content': base64Encode(bytes),
          'branch': widget.branch,
          if (sha != null) 'sha': sha,
        };
        final p = await http.put(url,
            headers: ghHeaders(widget.token), body: jsonEncode(body));
        if (p.statusCode == 200 || p.statusCode == 201) {
          setState(() => log.add('✅ $path'));
        } else {
          setState(() => log.add('❌ $path (${p.statusCode})'));
        }
      } catch (e) {
        setState(() => log.add('❌ $path: $e'));
      }
    }
    setState(() => uploading = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.fullName)),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            TextField(
              controller: folderCtrl,
              decoration: const InputDecoration(
                  labelText: 'Repo-r vitore folder (khali rakhle root-e)',
                  border: OutlineInputBorder()),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: msgCtrl,
              decoration: const InputDecoration(
                  labelText: 'Commit message (optional)',
                  border: OutlineInputBorder()),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: uploading ? null : _pick,
              icon: const Icon(Icons.attach_file),
              label: Text('File select koro (${files.length} ta select)'),
            ),
            FilledButton.icon(
              onPressed: (uploading || files.isEmpty) ? null : _upload,
              icon: const Icon(Icons.cloud_upload),
              label: Text(uploading ? 'Upload hocche...' : 'Upload'),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: ListView(
                children: log.map((l) => Text(l)).toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
