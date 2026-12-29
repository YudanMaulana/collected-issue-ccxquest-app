import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/theme.dart';
import '../helpers/file_save_helper.dart';
import '../services/ai_chat_service.dart';

class AiChatScreen extends StatefulWidget {
  final String baseUrl;
  const AiChatScreen({
    super.key,
    this.baseUrl = 'https://server.choclatosxquest.web.id/api',
  });

  @override
  State<AiChatScreen> createState() => _AiChatScreenState();
}

class _AiChatScreenState extends State<AiChatScreen> {
  static const String aiTitle = 'CHOCOLATOS X-QUEST AI';

  late final AiChatService _service;
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  List<Map<String, dynamic>> _sessions = [];
  List<Map<String, dynamic>> _messages = [];
  List<Map<String, dynamic>> _memories = [];
  List<String> _availableModels = ['hermes3:3b'];
  String _selectedModel = 'hermes3:3b';

  int? _activeSessionId;
  String _activeSessionTitle = 'Percakapan Baru';
  bool _ollamaOnline = false;
  bool _loading = true;
  bool _sending = false;
  Map<String, dynamic> _knowledge = {};

  final Set<String> _downloadingUrls = <String>{};

  static const List<String> _quickPrompts = [
    'Apa saja issue pending aktif saat ini?',
    'Ceritakan histori issue CI234 dan CI385',
    'Tarik rekap data issue bulan November ke XLSX',
    'Ringkas isi SOP issue CI414',
    'Cek checklist IT SUPPORT minggu ini',
  ];

  List<String> _extractXlsxUrls(Map<String, dynamic> msg) {
    final urls = <String>{};
    final dls = msg['downloads'];
    if (dls is List) {
      for (final item in dls) {
        if (item is Map && item['download_url'] != null) {
          final sanitized = FileSaveHelper.sanitizeUploadUrl(
            item['download_url'].toString(),
            apiBaseUrl: widget.baseUrl,
          );
          if (sanitized.isNotEmpty) urls.add(sanitized);
        }
      }
    }
    final content = msg['content']?.toString() ?? '';
    final regex = RegExp(r'''(https?:\/\/[^\s\)\]\>"']+\.xlsx|\/uploads\/[^\s\)\]\>"']+\.xlsx)''', caseSensitive: false);
    for (final m in regex.allMatches(content)) {
      final raw = m.group(1) ?? '';
      if (raw.isNotEmpty) {
        urls.add(FileSaveHelper.sanitizeUploadUrl(raw, apiBaseUrl: widget.baseUrl));
      }
    }
    return urls.toList();
  }

  Future<void> _downloadAndSaveXlsx(String rawUrl, String filename) async {
    if (_downloadingUrls.contains(rawUrl)) return;
    setState(() => _downloadingUrls.add(rawUrl));
    try {
      final permitted = await FileSaveHelper.ensureStoragePermission();
      if (!permitted) {
        if (!mounted) return;
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: AppTheme.cardBg,
            title: const Text('Izin Penyimpanan Diperlukan', style: TextStyle(color: AppTheme.textPrimary)),
            content: const Text(
              'Aplikasi memerlukan izin akses penyimpanan untuk menyimpan file Excel ke folder Download.',
              style: TextStyle(color: AppTheme.textSecondary, fontSize: 13),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('TUTUP', style: TextStyle(color: AppTheme.textSecondary)),
              ),
              ElevatedButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  FileSaveHelper.openAppSettings();
                },
                style: ElevatedButton.styleFrom(backgroundColor: AppTheme.accentYellow),
                child: const Text('BUKA PENGATURAN', style: TextStyle(color: AppTheme.primaryNavy, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        );
        return;
      }

      final uri = Uri.parse(rawUrl);
      final resp = await http.get(uri).timeout(const Duration(seconds: 45));
      if (resp.statusCode != 200) {
        throw Exception('Server mengembalikan HTTP ${resp.statusCode}');
      }

      final savedPath = await FileSaveHelper.saveXlsxToDownloads(filename, resp.bodyBytes);
      final tempDir = await getTemporaryDirectory();
      final tempFile = File('${tempDir.path}/$filename');
      await tempFile.writeAsBytes(resp.bodyBytes, flush: true);

      if (!mounted) return;
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppTheme.cardBg,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Row(
            children: [
              Icon(Icons.check_circle_outline, color: AppTheme.statusSolved, size: 24),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'File Excel Tersimpan',
                  style: TextStyle(color: AppTheme.textPrimary, fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                filename,
                style: const TextStyle(color: Colors.greenAccent, fontSize: 13, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              const Text(
                'Lokasi Simpan:',
                style: TextStyle(color: AppTheme.accentYellow, fontSize: 11, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppTheme.background,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppTheme.borderNavy),
                ),
                child: Text(
                  savedPath,
                  style: const TextStyle(color: AppTheme.textSecondary, fontSize: 11, fontFamily: 'monospace'),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                Share.shareXFiles([XFile(tempFile.path)], text: 'Rekap Excel $filename');
              },
              child: const Text('BAGIKAN / BUKA', style: TextStyle(color: Colors.greenAccent, fontWeight: FontWeight.bold)),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('TUTUP', style: TextStyle(color: AppTheme.accentYellow, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) {
        _showSnack('Gagal mengunduh $filename: $e', isError: true);
        final fallbackUri = Uri.tryParse(rawUrl);
        if (fallbackUri != null) {
          launchUrl(fallbackUri, mode: LaunchMode.externalApplication);
        }
      }
    } finally {
      if (mounted) setState(() => _downloadingUrls.remove(rawUrl));
    }
  }

  @override
  void initState() {
    super.initState();
    _service = AiChatService(baseUrl: widget.baseUrl);
    _initData();
  }

  @override
  void dispose() {
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Map<String, dynamic> _welcomeMessage() => {
        'role': 'assistant',
        'content':
            'Halo! Saya $aiTitle (model hermes3:3b) yang terhubung ke database SQLite issue, SOP PDF/DOCX, checklist harian, dan Hermes Memory.\n\nTanyakan apa saja — percakapan otomatis tersimpan di riwayat & bisa diubah judulnya kapan saja.',
        'toolTrace': <dynamic>[],
      };

  Future<void> _initData() async {
    setState(() => _loading = true);
    try {
      final results = await Future.wait([
        _service.getStatus().catchError((_) => <String, dynamic>{}),
        _service.getSessions().catchError((_) => <Map<String, dynamic>>[]),
        _service.getMemories().catchError((_) => <Map<String, dynamic>>[]),
      ]);

      final status = results[0] as Map<String, dynamic>;
      final sessions = results[1] as List<Map<String, dynamic>>;
      final memories = results[2] as List<Map<String, dynamic>>;

      final models = (status['models'] as List<dynamic>? ?? [])
          .map((e) => (e as Map<String, dynamic>)['name'].toString())
          .toList();

      setState(() {
        _ollamaOnline = status['ollamaOnline'] == true;
        _knowledge = (status['knowledge'] as Map<String, dynamic>?) ?? {};
        if (models.isNotEmpty) {
          _availableModels = models;
          final def = status['defaultModel']?.toString() ?? 'hermes3:3b';
          _selectedModel = models.contains(def) ? def : models.first;
        }
        _sessions = sessions;
        _memories = memories;
      });

      if (sessions.isNotEmpty) {
        await _loadSession(sessions.first['id'] as int);
      } else {
        setState(() {
          _messages = [_welcomeMessage()];
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _refreshSessions() async {
    try {
      final sessions = await _service.getSessions();
      if (mounted) setState(() => _sessions = sessions);
    } catch (_) {}
  }

  Future<void> _loadSession(int sessionId) async {
    try {
      final data = await _service.getSessionDetail(sessionId);
      final session = data['session'] as Map<String, dynamic>;
      final msgs = (data['messages'] as List<dynamic>? ?? [])
          .cast<Map<String, dynamic>>();
      if (!mounted) return;
      setState(() {
        _activeSessionId = session['id'] as int;
        _activeSessionTitle = session['title']?.toString() ?? 'Percakapan Baru';
        _messages = msgs.isNotEmpty ? msgs : [_welcomeMessage()];
      });
      _scrollToBottom();
    } catch (e) {
      _showSnack('Gagal membuka riwayat: $e', isError: true);
    }
  }

  Future<void> _createNewSession() async {
    try {
      final created = await _service.createSession(
        title: 'Percakapan Baru',
        model: _selectedModel,
      );
      await _refreshSessions();
      if (!mounted) return;
      setState(() {
        _activeSessionId = created['id'] as int;
        _activeSessionTitle = created['title']?.toString() ?? 'Percakapan Baru';
        _messages = [_welcomeMessage()];
      });
    } catch (e) {
      _showSnack('Gagal membuat chat baru: $e', isError: true);
    }
  }

  Future<void> _showRenameDialog(int sessionId, String currentTitle) async {
    final controller = TextEditingController(text: currentTitle);
    final newTitle = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.cardBg,
        title: const Text('Ubah Judul Percakapan', style: TextStyle(fontSize: 16)),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Masukkan judul percakapan...',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
    controller.dispose();

    if (newTitle == null || newTitle.isEmpty) return;
    try {
      final updated = await _service.renameSession(sessionId, newTitle);
      await _refreshSessions();
      if (!mounted) return;
      if (_activeSessionId == sessionId) {
        setState(() {
          _activeSessionTitle = updated['title']?.toString() ?? newTitle;
        });
      }
      _showSnack('Judul percakapan diperbarui.');
    } catch (e) {
      _showSnack('Gagal ubah judul: $e', isError: true);
    }
  }

  Future<void> _deleteSession(int sessionId) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.cardBg,
        title: const Text('Hapus Percakapan?', style: TextStyle(fontSize: 16)),
        content: const Text('Riwayat pesan pada percakapan ini akan dihapus permanen.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (ok != true) return;

    try {
      await _service.deleteSession(sessionId);
      final sessions = await _service.getSessions();
      if (!mounted) return;
      setState(() => _sessions = sessions);
      if (_activeSessionId == sessionId) {
        if (sessions.isNotEmpty) {
          await _loadSession(sessions.first['id'] as int);
        } else {
          setState(() {
            _activeSessionId = null;
            _activeSessionTitle = 'Percakapan Baru';
            _messages = [_welcomeMessage()];
          });
        }
      }
      _showSnack('Percakapan dihapus.');
    } catch (e) {
      _showSnack('Gagal menghapus: $e', isError: true);
    }
  }

  Future<void> _sendMessage([String? customText]) async {
    final text = (customText ?? _inputController.text).trim();
    if (text.isEmpty || _sending) return;

    if (customText == null) _inputController.clear();
    setState(() {
      _messages.add({'role': 'user', 'content': text});
      _sending = true;
    });
    _scrollToBottom();

    try {
      final res = await _service.sendMessage(
        sessionId: _activeSessionId,
        message: text,
        model: _selectedModel,
      );

      if (!mounted) return;
      setState(() {
        if (res['session_id'] != null) {
          _activeSessionId = res['session_id'] as int;
        }
        if (res['session_title'] != null) {
          _activeSessionTitle = res['session_title'].toString();
        }
        _messages.add({
          'role': 'assistant',
          'content': res['answer']?.toString() ?? '',
          'toolTrace': res['toolTrace'] ?? <dynamic>[],
          'downloads': res['downloads'] ?? <dynamic>[],
          'durationMs': res['durationMs'],
          'model': res['model'] ?? _selectedModel,
        });
      });
      await _refreshSessions();
      if (res['memoriesUpdated'] == true) {
        final mems = await _service.getMemories();
        if (mounted) setState(() => _memories = mems);
      }
      _scrollToBottom();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _messages.add({
          'role': 'assistant',
          'content': 'Gagal menghubungi $aiTitle: $e',
          'toolTrace': <dynamic>[],
        });
      });
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? Colors.red.shade700 : AppTheme.statusSolved,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  void _openHistorySheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.cardBg,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.65,
          maxChildSize: 0.9,
          builder: (_, scrollCtrl) => Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 12, 10),
                child: Row(
                  children: [
                    const Icon(Icons.history, color: AppTheme.accentYellow),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Riwayat Chat (${_sessions.length})',
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                    ),
                    ElevatedButton.icon(
                      onPressed: () async {
                        Navigator.pop(ctx);
                        await _createNewSession();
                      },
                      icon: const Icon(Icons.add, size: 16),
                      label: const Text('Baru', style: TextStyle(fontSize: 12)),
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(color: AppTheme.borderNavy, height: 1),
              Expanded(
                child: _sessions.isEmpty
                    ? const Center(
                        child: Text(
                          'Belum ada riwayat percakapan.',
                          style: TextStyle(color: AppTheme.textSecondary),
                        ),
                      )
                    : ListView.separated(
                        controller: scrollCtrl,
                        padding: const EdgeInsets.all(12),
                        itemCount: _sessions.length,
                        separatorBuilder: (context, index) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final s = _sessions[idx];
                          final sid = s['id'] as int;
                          final title = s['title']?.toString() ?? 'Percakapan';
                          final isActive = sid == _activeSessionId;
                          return Container(
                            decoration: BoxDecoration(
                              color: isActive
                                  ? AppTheme.accentYellow.withValues(alpha: 0.12)
                                  : AppTheme.background,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isActive ? AppTheme.accentYellow : AppTheme.borderNavy,
                              ),
                            ),
                            child: ListTile(
                              onTap: () async {
                                Navigator.pop(ctx);
                                await _loadSession(sid);
                              },
                              title: Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                  color: isActive ? AppTheme.accentYellow : AppTheme.textPrimary,
                                ),
                              ),
                              subtitle: Text(
                                '${s['message_count'] ?? 0} pesan • ${s['model'] ?? 'hermes3:3b'}',
                                style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    icon: const Icon(Icons.edit_outlined, size: 18, color: AppTheme.accentYellow),
                                    tooltip: 'Ubah judul',
                                    onPressed: () async {
                                      Navigator.pop(ctx);
                                      await _showRenameDialog(sid, title);
                                    },
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.delete_outline, size: 18, color: Colors.redAccent),
                                    tooltip: 'Hapus',
                                    onPressed: () async {
                                      Navigator.pop(ctx);
                                      await _deleteSession(sid);
                                    },
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openMemorySheet() {
    final topicCtrl = TextEditingController(text: 'umum');
    final contentCtrl = TextEditingController();
    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.cardBg,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: 16,
          bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.psychology, color: AppTheme.statusSolved),
                  const SizedBox(width: 8),
                  Text(
                    'Hermes Memory (${_memories.length})',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ..._memories.map(
                (m) => Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppTheme.background,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppTheme.borderNavy),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${m['memory_key']} (${m['topic']})',
                              style: const TextStyle(
                                color: AppTheme.accentYellow,
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              m['content']?.toString() ?? '',
                              style: const TextStyle(fontSize: 12, color: AppTheme.textPrimary),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline, size: 18, color: Colors.redAccent),
                        onPressed: () async {
                          await _service.deleteMemory(m['id'] as int);
                          final updated = await _service.getMemories();
                          if (mounted) setState(() => _memories = updated);
                          if (ctx.mounted) Navigator.pop(ctx);
                        },
                      ),
                    ],
                  ),
                ),
              ),
              const Divider(color: AppTheme.borderNavy),
              const Text('Tambah Pengetahuan Baru:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              TextField(
                controller: topicCtrl,
                decoration: const InputDecoration(hintText: 'Topik (misal CI234 / umum)'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: contentCtrl,
                maxLines: 2,
                decoration: const InputDecoration(hintText: 'Tulis catatan atau SOP lapangan...'),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () async {
                    if (contentCtrl.text.trim().isEmpty) return;
                    await _service.saveMemory(
                      topic: topicCtrl.text.trim().isEmpty ? 'umum' : topicCtrl.text.trim(),
                      content: contentCtrl.text.trim(),
                    );
                    final updated = await _service.getMemories();
                    if (mounted) setState(() => _memories = updated);
                    if (ctx.mounted) Navigator.pop(ctx);
                    _showSnack('Pengetahuan disimpan ke Hermes Memory.');
                  },
                  icon: const Icon(Icons.add),
                  label: const Text('Simpan ke Memori'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              aiTitle,
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, letterSpacing: 0.6),
            ),
            Text(
              _activeSessionTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: AppTheme.accentYellow),
            ),
          ],
        ),
        actions: [
          if (_activeSessionId != null)
            IconButton(
              icon: const Icon(Icons.edit_outlined, color: AppTheme.accentYellow, size: 20),
              tooltip: 'Ubah judul percakapan',
              onPressed: () => _showRenameDialog(_activeSessionId!, _activeSessionTitle),
            ),
          IconButton(
            icon: const Icon(Icons.history, size: 21),
            tooltip: 'Riwayat Percakapan',
            onPressed: _openHistorySheet,
          ),
          IconButton(
            icon: const Icon(Icons.psychology_outlined, size: 21),
            tooltip: 'Hermes Memory',
            onPressed: _openMemorySheet,
          ),
          IconButton(
            icon: const Icon(Icons.add_comment_outlined, size: 20, color: AppTheme.accentYellow),
            tooltip: 'Percakapan Baru',
            onPressed: _createNewSession,
          ),
        ],
      ),
      body: Column(
        children: [
          // Status & Model Info Strip
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: const BoxDecoration(
              color: AppTheme.cardBg,
              border: Border(bottom: BorderSide(color: AppTheme.borderNavy)),
            ),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: _ollamaOnline ? AppTheme.statusSolved : Colors.redAccent,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '${_knowledge['unique_issues'] ?? '-'} kode • ${_knowledge['daily_logs'] ?? '-'} log • ${_knowledge['sop_docs'] ?? '-'} SOP',
                    style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: _availableModels.contains(_selectedModel) ? _selectedModel : _availableModels.first,
                    dropdownColor: AppTheme.cardBg,
                    style: const TextStyle(fontSize: 11, color: AppTheme.accentYellow, fontWeight: FontWeight.bold),
                    items: _availableModels
                        .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                        .toList(),
                    onChanged: (val) {
                      if (val != null) setState(() => _selectedModel = val);
                    },
                  ),
                ),
              ],
            ),
          ),

          // Quick Suggestions
          SizedBox(
            height: 44,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              itemCount: _quickPrompts.length,
              separatorBuilder: (context, index) => const SizedBox(width: 8),
              itemBuilder: (_, idx) => ActionChip(
                backgroundColor: AppTheme.cardBg,
                side: const BorderSide(color: AppTheme.borderNavy),
                label: Text(
                  _quickPrompts[idx],
                  style: const TextStyle(fontSize: 11, color: AppTheme.textPrimary),
                ),
                onPressed: _sending ? null : () => _sendMessage(_quickPrompts[idx]),
              ),
            ),
          ),

          // Chat Messages
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator(color: AppTheme.accentYellow))
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.all(14),
                    itemCount: _messages.length + (_sending ? 1 : 0),
                    itemBuilder: (_, idx) {
                      if (_sending && idx == _messages.length) {
                        return Align(
                          alignment: Alignment.centerLeft,
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppTheme.cardBg,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: AppTheme.borderNavy),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.accentYellow),
                                ),
                                SizedBox(width: 10),
                                Text(
                                  '$aiTitle sedang analisa tools...',
                                  style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                                ),
                              ],
                            ),
                          ),
                        );
                      }

                      final msg = _messages[idx];
                      final isUser = msg['role'] == 'user';
                      final trace = (msg['toolTrace'] as List<dynamic>? ?? []);
                      final durationMs = msg['durationMs'];

                      return Align(
                        alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
                        child: Container(
                          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.85),
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: isUser ? AppTheme.accentYellow : AppTheme.cardBg,
                            borderRadius: BorderRadius.circular(14),
                            border: isUser ? null : Border.all(color: AppTheme.borderNavy),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (!isUser) ...[
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.auto_awesome, size: 13, color: AppTheme.accentYellow),
                                    const SizedBox(width: 4),
                                    const Text(
                                      aiTitle,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                        color: AppTheme.accentYellow,
                                      ),
                                    ),
                                    if (durationMs != null) ...[
                                      const SizedBox(width: 6),
                                      Text(
                                        '(${((durationMs as num) / 1000).toStringAsFixed(1)}s)',
                                        style: const TextStyle(fontSize: 10, color: AppTheme.textSecondary),
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 6),
                              ],
                              SelectableText(
                                msg['content']?.toString() ?? '',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  height: 1.4,
                                  color: isUser ? AppTheme.primaryNavy : AppTheme.textPrimary,
                                  fontWeight: isUser ? FontWeight.w600 : FontWeight.normal,
                                ),
                              ),
                              if (!isUser) ...() {
                                final xlsxUrls = _extractXlsxUrls(msg);
                                if (xlsxUrls.isEmpty) return <Widget>[];
                                return [
                                  const SizedBox(height: 10),
                                  ...xlsxUrls.map((u) {
                                    final name = Uri.tryParse(u)?.pathSegments.lastOrNull ?? 'Rekap.xlsx';
                                    final isBusy = _downloadingUrls.contains(u);
                                    return Padding(
                                      padding: const EdgeInsets.only(bottom: 6),
                                      child: InkWell(
                                        onTap: isBusy ? null : () => _downloadAndSaveXlsx(u, name),
                                        borderRadius: BorderRadius.circular(12),
                                        child: Container(
                                          width: double.infinity,
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                                          decoration: BoxDecoration(
                                            color: Colors.green.withValues(alpha: 0.14),
                                            borderRadius: BorderRadius.circular(12),
                                            border: Border.all(color: Colors.greenAccent.withValues(alpha: 0.4)),
                                          ),
                                          child: Row(
                                            children: [
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFF15803D),
                                                  borderRadius: BorderRadius.circular(8),
                                                ),
                                                child: const Row(
                                                  mainAxisSize: MainAxisSize.min,
                                                  children: [
                                                    Icon(Icons.table_chart_rounded, size: 14, color: Colors.white),
                                                    SizedBox(width: 4),
                                                    Text(
                                                      'XLSX',
                                                      style: TextStyle(
                                                        fontSize: 10,
                                                        fontWeight: FontWeight.w800,
                                                        color: Colors.white,
                                                        letterSpacing: 0.5,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              const SizedBox(width: 10),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      name,
                                                      style: const TextStyle(
                                                        fontSize: 12,
                                                        fontWeight: FontWeight.w700,
                                                        color: Colors.greenAccent,
                                                      ),
                                                      maxLines: 1,
                                                      overflow: TextOverflow.ellipsis,
                                                    ),
                                                    const Text(
                                                      'File Excel (.xlsx) • Ketuk untuk simpan',
                                                      style: TextStyle(fontSize: 10, color: AppTheme.textSecondary),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Container(
                                                padding: const EdgeInsets.all(6),
                                                decoration: BoxDecoration(
                                                  color: Colors.greenAccent.withValues(alpha: 0.16),
                                                  borderRadius: BorderRadius.circular(8),
                                                ),
                                                child: isBusy
                                                    ? const SizedBox(
                                                        width: 16,
                                                        height: 16,
                                                        child: CircularProgressIndicator(
                                                          strokeWidth: 2,
                                                          color: Colors.greenAccent,
                                                        ),
                                                      )
                                                    : const Icon(
                                                        Icons.download_rounded,
                                                        size: 18,
                                                        color: Colors.greenAccent,
                                                      ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    );
                                  }),
                                ];
                              }(),
                              if (!isUser && trace.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                ExpansionTile(
                                  tilePadding: EdgeInsets.zero,
                                  dense: true,
                                  title: Text(
                                    'Hermes Tool Calls (${trace.length})',
                                    style: const TextStyle(fontSize: 11, color: AppTheme.accentYellow),
                                  ),
                                  children: trace.map((t) {
                                    final map = t as Map<String, dynamic>;
                                    return Container(
                                      width: double.infinity,
                                      margin: const EdgeInsets.only(bottom: 4),
                                      padding: const EdgeInsets.all(6),
                                      decoration: BoxDecoration(
                                        color: AppTheme.background,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        '${map['tool']} (${map['durationMs']}ms) → ${map['summary']}',
                                        style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),

          // Input Bar
          Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            decoration: const BoxDecoration(
              color: AppTheme.cardBg,
              border: Border(top: BorderSide(color: AppTheme.borderNavy)),
            ),
            child: SafeArea(
              top: false,
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _inputController,
                      minLines: 1,
                      maxLines: 3,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _sendMessage(),
                      decoration: const InputDecoration(
                        hintText: 'Tanya $aiTitle...',
                        contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  CircleAvatar(
                    radius: 22,
                    backgroundColor: AppTheme.accentYellow,
                    child: IconButton(
                      icon: const Icon(Icons.send_rounded, color: AppTheme.primaryNavy, size: 20),
                      onPressed: _sending ? null : () => _sendMessage(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
