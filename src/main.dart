import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;
import 'package:permission_handler/permission_handler.dart';

const storage = FlutterSecureStorage();

Map<String, String> ghHeaders(String token) => {
      'Authorization': 'Bearer $token',
      'Accept': 'application/vnd.github+json',
      'Content-Type': 'application/json',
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

// ---------- 1. Login ----------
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
                  const SizedBox(height: 24),
                  const Text(
                    'Token nai? Browser-e github.com/settings/tokens e giye '
                    '"Generate new token (classic)" chap dao, "repo" tick dao, '
                    'token copy kore ekhane paste koro.',
                    style: TextStyle(color: Colors.grey),
                  ),
                ],
              ),
      ),
    );
  }
}

// ---------- 2. Repo list ----------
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

  Future<void> _newRepo() async {
    final nameCtrl = TextEditingController();
    bool priv = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Notun repo'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Repo-r naam'),
              ),
              SwitchListTile(
                title: const Text('Private'),
                value: priv,
                onChanged: (v) => setD(() => priv = v),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Create')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final name = nameCtrl.text.trim();
    if (name.isEmpty) return;
    final r = await http.post(Uri.parse('https://api.github.com/user/repos'),
        headers: ghHeaders(widget.token),
        body: jsonEncode({'name': name, 'private': priv, 'auto_init': true}));
    if (!mounted) return;
    if (r.statusCode == 201) {
      setState(() => loading = true);
      await _load();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              'Repo toiri hoyni (${r.statusCode}). Ei naam ager theke thakte pare.')));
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
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _newRepo,
        icon: const Icon(Icons.add),
        label: const Text('Notun repo'),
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

// ---------- 3. Upload ----------
class Item {
  final String repoPath;
  final String localPath;
  Item(this.repoPath, this.localPath);
}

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
  List<Item> items = [];
  final folderCtrl = TextEditingController();
  final msgCtrl = TextEditingController();
  final List<String> log = [];
  bool uploading = false;
  double progress = 0;

  Future<void> _pickFiles() async {
    final res = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (res != null) {
      setState(() => items = res.files
          .where((f) => f.path != null)
          .map((f) => Item(f.name, f.path!))
          .toList());
    }
  }

  Future<void> _pickFolder() async {
    try {
      var st = await Permission.manageExternalStorage.status;
      if (!st.isGranted) {
        st = await Permission.manageExternalStorage.request();
        if (!st.isGranted) {
          setState(() => log.add(
              '❌ "All files access" permission dao, tarpor abar folder select koro'));
          return;
        }
      }
      final dir = await FilePicker.platform.getDirectoryPath();
      if (dir == null) return;
      final base = dir.split('/').where((e) => e.isNotEmpty).last;
      final list = <Item>[];
      await for (final e
          in Directory(dir).list(recursive: true, followLinks: false)) {
        if (e is File) {
          final rel = e.path.substring(dir.length).replaceAll(RegExp(r'^/+'), '');
          if (rel.startsWith('.git/') || rel.contains('/.git/')) continue;
          list.add(Item('$base/$rel', e.path));
        }
      }
      setState(() {
        items = list;
        log.clear();
      });
    } catch (e) {
      setState(() => log.add('❌ Folder porte somossa: $e'));
    }
  }

  Future<void> _upload() async {
    setState(() {
      uploading = true;
      progress = 0;
      log.clear();
    });
    final h = ghHeaders(widget.token);
    final api = 'https://api.github.com/repos/${widget.fullName}';
    final prefix = folderCtrl.text.trim().replaceAll(RegExp(r'^/+|/+$'), '');
    final entries = <String, Map<String, String>>{};
    try {
      int done = 0;
      for (final it in items) {
        done++;
        final path = prefix.isEmpty ? it.repoPath : '$prefix/${it.repoPath}';
        final file = File(it.localPath);
        final size = await file.length();
        if (size > 50 * 1024 * 1024) {
          setState(() => log.add('⚠️ Boro file (50MB+), skip: $path'));
          continue;
        }
        final bytes = await file.readAsBytes();
        final r = await http.post(Uri.parse('$api/git/blobs'),
            headers: h,
            body: jsonEncode(
                {'content': base64Encode(bytes), 'encoding': 'base64'}));
        if (r.statusCode == 201) {
          entries[path] = {
            'path': path,
            'mode': '100644',
            'type': 'blob',
            'sha': jsonDecode(r.body)['sha'],
          };
        } else {
          setState(() => log.add('❌ $path (${r.statusCode})'));
        }
        setState(() => progress = done / items.length);
      }

      if (entries.isEmpty) {
        setState(() => log.add('Upload korar moto kono file nai'));
        return;
      }

      final ref = await http.get(
          Uri.parse('$api/git/ref/heads/${widget.branch}'),
          headers: h);
      if (ref.statusCode != 200) {
        setState(() => log.add('❌ Branch pawa jayni (${ref.statusCode})'));
        return;
      }
      final commitSha = jsonDecode(ref.body)['object']['sha'];
      final commit =
          await http.get(Uri.parse('$api/git/commits/$commitSha'), headers: h);
      final treeSha = jsonDecode(commit.body)['tree']['sha'];

      final tree = await http.post(Uri.parse('$api/git/trees'),
          headers: h,
          body: jsonEncode(
              {'base_tree': treeSha, 'tree': entries.values.toList()}));
      if (tree.statusCode != 201) {
        setState(() => log.add('❌ Tree toiri hoyni (${tree.statusCode})'));
        return;
      }
      final newTree = jsonDecode(tree.body)['sha'];

      final msg =
          msgCtrl.text.trim().isEmpty ? 'Upload from app' : msgCtrl.text.trim();
      final nc = await http.post(Uri.parse('$api/git/commits'),
          headers: h,
          body: jsonEncode({
            'message': msg,
            'tree': newTree,
            'parents': [commitSha]
          }));
      if (nc.statusCode != 201) {
        setState(() => log.add('❌ Commit hoyni (${nc.statusCode})'));
        return;
      }
      final newCommit = jsonDecode(nc.body)['sha'];

      final up = await http.patch(
          Uri.parse('$api/git/refs/heads/${widget.branch}'),
          headers: h,
          body: jsonEncode({'sha': newCommit}));
      if (up.statusCode == 200) {
        setState(() => log.add('✅ ${entries.length} ta file upload hoyeche'));
      } else {
        setState(() => log.add('❌ Branch update hoyni (${up.statusCode})'));
      }
    } catch (e) {
      setState(() => log.add('❌ Error: $e'));
    } finally {
      setState(() => uploading = false);
    }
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
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: uploading ? null : _pickFiles,
                    icon: const Icon(Icons.attach_file),
                    label: const Text('File'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: uploading ? null : _pickFolder,
                    icon: const Icon(Icons.folder),
                    label: const Text('Folder'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text('${items.length} ta file select kora ache'),
            const SizedBox(height: 6),
            FilledButton.icon(
              onPressed: (uploading || items.isEmpty) ? null : _upload,
              icon: const Icon(Icons.cloud_upload),
              label: Text(uploading ? 'Upload hocche...' : 'Upload'),
            ),
            if (uploading) ...[
              const SizedBox(height: 10),
              LinearProgressIndicator(value: progress),
            ],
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
