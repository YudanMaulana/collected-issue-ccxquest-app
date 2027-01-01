import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/theme.dart';
import '../helpers/file_save_helper.dart';
import '../services/ai_chat_service.dart';

class AiChatScreen extends StatefulWidget {
  final String baseUrl;
  final bool openHistoryFirst;
  const AiChatScreen({
    super.key,
    this.baseUrl = 'https://server.choclatosxquest.web.id/api',
    this.openHistoryFirst = false,
  });

  @override
  State<AiChatScreen> createState() => _AiChatScreenState();
}

class _AiChatScreenState extends State<AiChatScreen> {
  static const String aiTitle = 'CHOCOLATOS X-QUEST AI';

  late final AiChatService _service;
  final TextEditingController _inputController = TextEditingController();
  final FocusNode _inputFocusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();

  List<Map<String, dynamic>> _sessions = [];
  List<Map<String, dynamic>> _messages = [];
  List<Map<String, dynamic>> _memories = [];
  String _selectedModel = 'hermes3:3b';

  int? _activeSessionId;
  String _activeSessionTitle = 'Percakapan Baru';
  int? _editingIndex;
  late bool _showingHistoryLanding;
  bool _ollamaOnline = false;
  bool _loading = true;
  bool _sending = false;
  String _progressStage = 'thinking';
  String _progressLabel = 'Thinking...';
  String _progressDetail = 'Memahami pertanyaan...';
  Map<String, dynamic> _knowledge = {};

  final Set<String> _downloadingUrls = <String>{};

  static const Map<String, String> _friendlyToolLabels = {
    'get_dashboard_summary': 'Ringkasan Dashboard',
    'search_issues': 'Pencarian Data Issue',
    'get_issue_history': 'Histori Kode Issue',
    'list_and_read_sop_docs': 'Baca Dokumen SOP',
    'get_checklist_and_officers': 'Cek Checklist Harian',
    'memory_store': 'Simpan Catatan Pengetahuan',
    'memory_recall': 'Ambil Catatan Pengetahuan',
    'export_issues_xlsx': 'Ekspor Laporan Excel (.xlsx)',
  };

  static const List<String> _quickPrompts = [
    'Apa saja issue pending aktif saat ini?',
    'Tarik dan rekap issue hari ini',
    'Buat rekap data issue bulan November ke XLSX',
    'Ceritakan histori issue CI234 dan CI385',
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
    final trace = msg['toolTrace'];
    if (trace is List) {
      for (final item in trace) {
        if (item is Map) {
          final summary = item['summary']?.toString() ?? '';
          final m = RegExp(r'\b(rekap_ai_[a-z0-9_]+\.xlsx)\b', caseSensitive: false).firstMatch(summary);
          if (m != null) {
            urls.add(
              FileSaveHelper.sanitizeUploadUrl(
                '/uploads/${m.group(1)}',
                apiBaseUrl: widget.baseUrl,
              ),
            );
          }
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
    _showingHistoryLanding = widget.openHistoryFirst;
    _service = AiChatService(baseUrl: widget.baseUrl);
    _initData();
  }

  @override
  void dispose() {
    _inputController.dispose();
    _inputFocusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Map<String, dynamic> _welcomeMessage() => {
        'role': 'assistant',
        'content':
            'Halo! Saya $aiTitle yang siap membantu menganalisa issue operasional, dokumen SOP, checklist harian, dan ekspor laporan Excel (.xlsx).\n\nTanyakan apa saja — percakapan otomatis tersimpan di riwayat & bisa diubah judulnya kapan saja.',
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
          final def = status['defaultModel']?.toString() ?? 'hermes3:3b';
          _selectedModel = models.contains(def) ? def : models.first;
        }
        _sessions = sessions;
        _memories = memories;
      });

      if (!widget.openHistoryFirst) {
        if (sessions.isNotEmpty) {
          await _loadSession(sessions.first['id'] as int);
        } else {
          setState(() {
            _messages = [_welcomeMessage()];
          });
        }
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
        _showingHistoryLanding = false;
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
        _showingHistoryLanding = false;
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

  Future<void> _copyMessage(String content) async {
    await Clipboard.setData(ClipboardData(text: content));
    _showSnack('Pesan disalin ke clipboard.');
  }

  void _startEditMessage(int index, String content) {
    setState(() {
      _editingIndex = index;
      _inputController.text = content;
    });
    _inputFocusNode.requestFocus();
    _inputController.selection = TextSelection.fromPosition(
      TextPosition(offset: _inputController.text.length),
    );
  }

  Future<void> _sendMessage([String? customText]) async {
    final text = (customText ?? _inputController.text).trim();
    if (text.isEmpty || _sending) return;

    final baseMessages = (_editingIndex != null && customText == null)
        ? _messages.sublist(0, _editingIndex!)
        : List<Map<String, dynamic>>.from(_messages);

    final historyPayload = baseMessages
        .where((m) =>
            (m['role'] == 'user' || m['role'] == 'assistant') &&
            m != _messages.firstOrNull)
        .map((m) => {
              'role': m['role'].toString(),
              'content': m['content']?.toString() ?? '',
            })
        .toList();

    if (customText == null) {
      _inputController.clear();
      _editingIndex = null;
    }
    setState(() {
      _messages = [
        ...baseMessages,
        {
          'role': 'user',
          'content': text,
          'created_at': DateTime.now().toUtc().toIso8601String(),
        },
      ];
      _progressStage = 'thinking';
      _progressLabel = 'Thinking...';
      _progressDetail = 'Memahami pertanyaan & merencanakan langkah';
      _sending = true;
    });
    _scrollToBottom();

    try {
      Map<String, dynamic>? finalRes;
      await for (final evt in _service.sendMessageStream(
        sessionId: _activeSessionId,
        message: text,
        history: historyPayload,
        model: _selectedModel,
      )) {
        if (!mounted) break;
        final type = evt['type']?.toString();
        if (type == 'status') {
          setState(() {
            _progressStage = evt['stage']?.toString() ?? 'working';
            _progressLabel = evt['label']?.toString() ?? 'Working...';
            _progressDetail = evt['detail']?.toString() ?? '';
          });
        } else if (type == 'done') {
          finalRes = (evt['data'] as Map?)?.cast<String, dynamic>();
        } else if (type == 'error') {
          throw Exception(evt['error']?.toString() ?? 'Gagal memproses AI.');
        }
      }

      if (!mounted) return;
      final res = finalRes ??
          await _service.sendMessage(
            sessionId: _activeSessionId,
            message: text,
            history: historyPayload,
            model: _selectedModel,
          );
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

  String _formatSessionTimestamp(dynamic rawTs) {
    final s = (rawTs ?? '').toString().trim();
    if (s.isEmpty) return '-';
    try {
      final normalized = RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$').hasMatch(s)
          ? '${s.replaceFirst(' ', 'T')}Z'
          : s;
      final utc = DateTime.parse(normalized).toUtc();
      final wib = utc.add(const Duration(hours: 7));
      final nowWib = DateTime.now().toUtc().add(const Duration(hours: 7));

      final ymd = '${wib.year}-${wib.month.toString().padLeft(2, '0')}-${wib.day.toString().padLeft(2, '0')}';
      final todayYmd =
          '${nowWib.year}-${nowWib.month.toString().padLeft(2, '0')}-${nowWib.day.toString().padLeft(2, '0')}';
      final yest = nowWib.subtract(const Duration(days: 1));
      final yestYmd =
          '${yest.year}-${yest.month.toString().padLeft(2, '0')}-${yest.day.toString().padLeft(2, '0')}';
      final hm = '${wib.hour.toString().padLeft(2, '0')}:${wib.minute.toString().padLeft(2, '0')}';

      if (ymd == todayYmd) return 'Hari ini $hm';
      if (ymd == yestYmd) return 'Kemarin $hm';
      const months = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
      final dd = wib.day.toString().padLeft(2, '0');
      final mmm = months[wib.month - 1];
      return wib.year == nowWib.year ? '$dd $mmm $hm' : '$dd $mmm ${wib.year} $hm';
    } catch (_) {
      return s;
    }
  }

  String _formatMessageTimeOnly(dynamic rawTs) {
    final s = (rawTs ?? '').toString().trim();
    if (s.isEmpty) return '';
    try {
      final normalized = RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$').hasMatch(s)
          ? '${s.replaceFirst(' ', 'T')}Z'
          : s;
      final utc = DateTime.parse(normalized).toUtc();
      final wib = utc.add(const Duration(hours: 7));
      return '${wib.hour.toString().padLeft(2, '0')}:${wib.minute.toString().padLeft(2, '0')}';
    } catch (_) {
      return '';
    }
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
                    'Catatan Pengetahuan (${_memories.length})',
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
                    _showSnack('Catatan pengetahuan berhasil disimpan.');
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
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            if (widget.openHistoryFirst && !_showingHistoryLanding) {
              setState(() => _showingHistoryLanding = true);
              _refreshSessions();
            } else {
              Navigator.of(context).pop();
            }
          },
        ),
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              aiTitle,
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, letterSpacing: 0.6),
            ),
            Text(
              _showingHistoryLanding ? 'Riwayat Percakapan (${_sessions.length})' : _activeSessionTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: AppTheme.accentYellow),
            ),
          ],
        ),
        actions: [
          if (!_showingHistoryLanding && _activeSessionId != null)
            IconButton(
              icon: const Icon(Icons.edit_outlined, color: AppTheme.accentYellow, size: 20),
              tooltip: 'Ubah judul percakapan',
              onPressed: () => _showRenameDialog(_activeSessionId!, _activeSessionTitle),
            ),
          if (!_showingHistoryLanding)
            IconButton(
              icon: const Icon(Icons.history, size: 21),
              tooltip: 'Riwayat Percakapan',
              onPressed: () {
                setState(() => _showingHistoryLanding = true);
                _refreshSessions();
              },
            ),
          IconButton(
            icon: const Icon(Icons.psychology_outlined, size: 21),
            tooltip: 'Catatan Pengetahuan',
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
          // Status Info Strip (No model/LLM selector exposed to client)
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
                Text(
                  _ollamaOnline ? 'AI Online' : 'AI Offline',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: _ollamaOnline ? AppTheme.statusSolved : Colors.redAccent,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '${_knowledge['unique_issues'] ?? '-'} kode • ${_knowledge['daily_logs'] ?? '-'} log • ${_knowledge['sop_docs'] ?? '-'} SOP',
                    style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                  ),
                ),
              ],
            ),
          ),

          if (_showingHistoryLanding) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _createNewSession,
                  icon: const Icon(Icons.add_comment_outlined, size: 18),
                  label: const Text('Mulai Percakapan Baru'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.accentYellow,
                    foregroundColor: AppTheme.primaryNavy,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    textStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator(color: AppTheme.accentYellow))
                  : _sessions.isEmpty
                      ? const Center(
                          child: Text(
                            'Belum ada riwayat percakapan.\nTekan tombol di atas untuk mulai bertanya.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: AppTheme.textSecondary),
                          ),
                        )
                      : RefreshIndicator(
                          onRefresh: _refreshSessions,
                          color: AppTheme.accentYellow,
                          child: ListView.separated(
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
                                      : AppTheme.cardBg,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: isActive ? AppTheme.accentYellow : AppTheme.borderNavy,
                                  ),
                                ),
                                child: ListTile(
                                  onTap: () => _loadSession(sid),
                                  leading: Icon(
                                    Icons.chat_bubble_outline_rounded,
                                    size: 20,
                                    color: isActive ? AppTheme.accentYellow : AppTheme.textSecondary,
                                  ),
                                  title: _MarqueeText(
                                    text: title,
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                      color: isActive ? AppTheme.accentYellow : AppTheme.textPrimary,
                                    ),
                                  ),
                                  subtitle: Padding(
                                    padding: const EdgeInsets.only(top: 2),
                                    child: Text(
                                      '${s['message_count'] ?? 0} pesan • ${_formatSessionTimestamp(s['updated_at'] ?? s['created_at'])}',
                                      style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        icon: const Icon(Icons.edit_outlined, size: 18, color: AppTheme.accentYellow),
                                        tooltip: 'Ubah judul',
                                        onPressed: () => _showRenameDialog(sid, title),
                                      ),
                                      IconButton(
                                        icon: const Icon(Icons.delete_outline, size: 18, color: Colors.redAccent),
                                        tooltip: 'Hapus',
                                        onPressed: () => _deleteSession(sid),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
            ),
          ] else ...[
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
                        final stageIcon = _progressStage == 'working'
                            ? Icons.settings_suggest_rounded
                            : _progressStage == 'writing'
                                ? Icons.edit_note_rounded
                                : Icons.psychology_rounded;
                        return Align(
                          alignment: Alignment.centerLeft,
                          child: Container(
                            constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.85),
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: AppTheme.cardBg,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: AppTheme.accentYellow.withValues(alpha: 0.45)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const SizedBox(
                                  width: 15,
                                  height: 15,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.accentYellow),
                                ),
                                const SizedBox(width: 10),
                                Flexible(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(stageIcon, size: 14, color: AppTheme.accentYellow),
                                          const SizedBox(width: 5),
                                          Flexible(
                                            child: Text(
                                              _progressLabel,
                                              style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.bold,
                                                color: AppTheme.accentYellow,
                                              ),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ],
                                      ),
                                      if (_progressDetail.isNotEmpty) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          _progressDetail,
                                          style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                                        ),
                                      ],
                                    ],
                                  ),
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
                              if (isUser)
                                SelectableText(
                                  msg['content']?.toString() ?? '',
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    height: 1.4,
                                    color: AppTheme.primaryNavy,
                                    fontWeight: FontWeight.w600,
                                  ),
                                )
                              else
                                _buildFormattedAiContent(msg['content']?.toString() ?? ''),
                              const SizedBox(height: 6),
                              Container(
                                padding: const EdgeInsets.only(top: 5),
                                decoration: BoxDecoration(
                                  border: Border(
                                    top: BorderSide(
                                      color: isUser
                                          ? AppTheme.primaryNavy.withValues(alpha: 0.18)
                                          : AppTheme.borderNavy.withValues(alpha: 0.7),
                                    ),
                                  ),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        InkWell(
                                          onTap: () => _copyMessage(msg['content']?.toString() ?? ''),
                                          borderRadius: BorderRadius.circular(6),
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  Icons.copy_rounded,
                                                  size: 13,
                                                  color: isUser ? AppTheme.primaryNavy : AppTheme.textSecondary,
                                                ),
                                                const SizedBox(width: 4),
                                                Text(
                                                  'Salin',
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w600,
                                                    color: isUser ? AppTheme.primaryNavy : AppTheme.textSecondary,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                        if (isUser) ...[
                                          const SizedBox(width: 8),
                                          InkWell(
                                            onTap: () => _startEditMessage(idx, msg['content']?.toString() ?? ''),
                                            borderRadius: BorderRadius.circular(6),
                                            child: const Padding(
                                              padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Icon(Icons.edit_outlined, size: 13, color: AppTheme.primaryNavy),
                                                  SizedBox(width: 4),
                                                  Text(
                                                    'Edit',
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      fontWeight: FontWeight.w600,
                                                      color: AppTheme.primaryNavy,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                    if (isUser && _formatMessageTimeOnly(msg['created_at']).isNotEmpty)
                                      Text(
                                        _formatMessageTimeOnly(msg['created_at']),
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w600,
                                          color: AppTheme.primaryNavy.withValues(alpha: 0.72),
                                        ),
                                      ),
                                  ],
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
                                    'Proses Data (${trace.length})',
                                    style: const TextStyle(fontSize: 11, color: AppTheme.accentYellow),
                                  ),
                                  children: trace.map((t) {
                                    final map = t as Map<String, dynamic>;
                                    final friendlyName = _friendlyToolLabels[map['tool']?.toString()] ?? 'Pemeriksaan Data';
                                    return Container(
                                      width: double.infinity,
                                      margin: const EdgeInsets.only(bottom: 4),
                                      padding: const EdgeInsets.all(6),
                                      decoration: BoxDecoration(
                                        color: AppTheme.background,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        '$friendlyName (${map['durationMs']}ms) → ${map['summary']}',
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

          if (_editingIndex != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              color: AppTheme.accentYellow.withValues(alpha: 0.14),
              child: Row(
                children: [
                  const Icon(Icons.edit_note_rounded, size: 16, color: AppTheme.accentYellow),
                  const SizedBox(width: 6),
                  const Expanded(
                    child: Text(
                      'Mengedit pesan sebelumnya — ubah lalu kirim ulang',
                      style: TextStyle(fontSize: 11, color: AppTheme.accentYellow, fontWeight: FontWeight.w600),
                    ),
                  ),
                  InkWell(
                    onTap: () {
                      setState(() {
                        _editingIndex = null;
                        _inputController.clear();
                      });
                    },
                    child: const Text(
                      'Batal',
                      style: TextStyle(fontSize: 11, color: Colors.redAccent, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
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
                      focusNode: _inputFocusNode,
                      minLines: 1,
                      maxLines: 3,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _sendMessage(),
                      decoration: InputDecoration(
                        hintText: _editingIndex != null ? 'Edit lalu kirim ulang...' : 'Tanya $aiTitle...',
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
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
        ],
      ),
    );
  }

  Widget _buildFormattedAiContent(String rawText) {
    final lines = rawText.split('\n');
    final children = <Widget>[];

    for (final rawLine in lines) {
      final line = rawLine.trimRight();
      final trimmed = line.trim();
      if (trimmed.isEmpty) {
        children.add(const SizedBox(height: 6));
        continue;
      }
      if (RegExp(r'^(?:[-*_]){3,}$').hasMatch(trimmed)) {
        children.add(const Divider(height: 12, color: AppTheme.borderNavy));
        continue;
      }
      final headingMatch = RegExp(r'^(#{1,4})\s+(.*)$').firstMatch(trimmed);
      if (headingMatch != null) {
        final level = headingMatch.group(1)!.length;
        children.add(
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 2),
            child: SelectableText.rich(
              TextSpan(
                children: _parseInlineMarkdown(
                  headingMatch.group(2)!,
                  baseStyle: TextStyle(
                    fontSize: level <= 2 ? 15 : 14,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.accentYellow,
                    height: 1.4,
                  ),
                ),
              ),
            ),
          ),
        );
        continue;
      }
      if (trimmed.startsWith('> ')) {
        children.add(
          Container(
            margin: const EdgeInsets.symmetric(vertical: 2),
            padding: const EdgeInsets.only(left: 10),
            decoration: const BoxDecoration(
              border: Border(left: BorderSide(color: AppTheme.accentYellow, width: 2)),
            ),
            child: SelectableText.rich(
              TextSpan(
                children: _parseInlineMarkdown(
                  trimmed.substring(2),
                  baseStyle: const TextStyle(
                    fontSize: 13.5,
                    height: 1.4,
                    fontStyle: FontStyle.italic,
                    color: AppTheme.textSecondary,
                  ),
                ),
              ),
            ),
          ),
        );
        continue;
      }
      final bulletMatch = RegExp(r'^[-*•]\s+(.*)$').firstMatch(trimmed);
      if (bulletMatch != null) {
        children.add(
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '• ',
                  style: TextStyle(fontSize: 14, height: 1.4, color: AppTheme.accentYellow, fontWeight: FontWeight.bold),
                ),
                Expanded(
                  child: SelectableText.rich(
                    TextSpan(children: _parseInlineMarkdown(bulletMatch.group(1)!)),
                  ),
                ),
              ],
            ),
          ),
        );
        continue;
      }
      final numMatch = RegExp(r'^(\d+[.)])\s+(.*)$').firstMatch(trimmed);
      if (numMatch != null) {
        children.add(
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${numMatch.group(1)} ',
                  style: const TextStyle(
                    fontSize: 12.5,
                    height: 1.45,
                    color: AppTheme.accentYellow,
                    fontWeight: FontWeight.bold,
                    fontFamily: 'monospace',
                  ),
                ),
                Expanded(
                  child: SelectableText.rich(
                    TextSpan(children: _parseInlineMarkdown(numMatch.group(2)!)),
                  ),
                ),
              ],
            ),
          ),
        );
        continue;
      }
      children.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: SelectableText.rich(
            TextSpan(children: _parseInlineMarkdown(line)),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }

  List<InlineSpan> _parseInlineMarkdown(String text, {TextStyle? baseStyle, bool nested = false}) {
    final defaultStyle = baseStyle ??
        const TextStyle(
          fontSize: 13.5,
          height: 1.42,
          color: AppTheme.textPrimary,
        );
    final pattern = nested
        ? RegExp(
            r'(\[[^\]]+\]\((?:https?:\/\/|\/uploads\/)[^\s)]+\)|https?:\/\/[^\s<>()]+|\/uploads\/[^\s<>()]+\.xlsx|`[^`\n]+`|\*(?!\s)[^*\n]+?(?<!\s)\*|\bCI\d{2,4}\b)',
            caseSensitive: false,
          )
        : RegExp(
            r'(\[[^\]]+\]\((?:https?:\/\/|\/uploads\/)[^\s)]+\)|https?:\/\/[^\s<>()]+|\/uploads\/[^\s<>()]+\.xlsx|\*{3}(?!\s)[^\n]+?(?<!\s)\*{3}|\*\*(?:[^*\n]|\*(?!\*))+?\*\*|__(?:[^_\n]|_(?!_))+?__|`[^`\n]+`|\*(?!\s)[^*\n]+?(?<!\s)\*|\bCI\d{2,4}\b)',
            caseSensitive: false,
          );

    final spans = <InlineSpan>[];
    var cursor = 0;

    for (final m in pattern.allMatches(text)) {
      if (m.start > cursor) {
        final plain = text.substring(cursor, m.start).replaceAll(RegExp(r'\*{2,}|__'), '');
        if (plain.isNotEmpty) {
          spans.add(TextSpan(text: plain, style: defaultStyle));
        }
      }
      final part = m.group(0)!;
      final mdLink = RegExp(r'^\[([^\]]+)\]\(((?:https?:\/\/|\/uploads\/)[^\s)]+)\)$', caseSensitive: false)
          .firstMatch(part);
      if (mdLink != null) {
        final href = mdLink.group(2)!;
        final label = mdLink.group(1)!;
        final isXlsx = href.toLowerCase().endsWith('.xlsx');
        final linkText = isXlsx
            ? (Uri.tryParse(href)?.pathSegments.lastOrNull ?? label)
            : label;
        spans.add(
          TextSpan(
            text: linkText,
            style: defaultStyle.copyWith(
              color: isXlsx ? Colors.greenAccent : AppTheme.accentYellow,
              fontWeight: FontWeight.w600,
              decoration: TextDecoration.underline,
            ),
          ),
        );
      } else if (RegExp(r'^(?:https?:\/\/|\/uploads\/)', caseSensitive: false).hasMatch(part)) {
        final isXlsx = part.toLowerCase().contains('.xlsx');
        final display = isXlsx
            ? (Uri.tryParse(part)?.pathSegments.lastOrNull ?? part)
            : part;
        spans.add(
          TextSpan(
            text: display,
            style: defaultStyle.copyWith(
              color: isXlsx ? Colors.greenAccent : AppTheme.accentYellow,
              decoration: TextDecoration.underline,
            ),
          ),
        );
      } else if (!nested && part.startsWith('***') && part.endsWith('***') && part.length > 6) {
        spans.addAll(
          _parseInlineMarkdown(
            part.substring(3, part.length - 3),
            baseStyle: defaultStyle.copyWith(fontWeight: FontWeight.bold, fontStyle: FontStyle.italic, color: Colors.white),
            nested: true,
          ),
        );
      } else if (!nested &&
          ((part.startsWith('**') && part.endsWith('**')) || (part.startsWith('__') && part.endsWith('__'))) &&
          part.length > 4) {
        spans.addAll(
          _parseInlineMarkdown(
            part.substring(2, part.length - 2),
            baseStyle: defaultStyle.copyWith(fontWeight: FontWeight.bold, color: Colors.white),
            nested: true,
          ),
        );
      } else if (part.startsWith('`') && part.endsWith('`') && part.length > 2) {
        final inner = part.substring(1, part.length - 1);
        final isCode = RegExp(r'^CI\d{2,4}$', caseSensitive: false).hasMatch(inner);
        spans.add(
          TextSpan(
            text: isCode ? inner.toUpperCase() : inner,
            style: defaultStyle.copyWith(
              fontFamily: 'monospace',
              fontWeight: FontWeight.w700,
              color: isCode ? AppTheme.accentYellow : Colors.cyanAccent,
            ),
          ),
        );
      } else if (part.startsWith('*') && part.endsWith('*') && part.length > 2 && !part.startsWith('**')) {
        spans.addAll(
          _parseInlineMarkdown(
            part.substring(1, part.length - 1),
            baseStyle: defaultStyle.copyWith(fontStyle: FontStyle.italic),
            nested: true,
          ),
        );
      } else if (RegExp(r'^CI\d{2,4}$', caseSensitive: false).hasMatch(part)) {
        spans.add(
          TextSpan(
            text: part.toUpperCase(),
            style: defaultStyle.copyWith(
              fontFamily: 'monospace',
              fontWeight: FontWeight.bold,
              color: AppTheme.accentYellow,
            ),
          ),
        );
      } else {
        spans.add(TextSpan(text: part, style: defaultStyle));
      }
      cursor = m.end;
    }

    if (cursor < text.length) {
      final tail = text.substring(cursor).replaceAll(RegExp(r'\*{2,}|__'), '');
      if (tail.isNotEmpty) {
        spans.add(TextSpan(text: tail, style: defaultStyle));
      }
    }
    return spans.isEmpty ? [TextSpan(text: '', style: defaultStyle)] : spans;
  }
}

class _MarqueeText extends StatefulWidget {
  final String text;
  final TextStyle style;
  const _MarqueeText({required this.text, required this.style});

  @override
  State<_MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<_MarqueeText> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  double _textWidth = 0;
  static const double _gap = 42.0;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: const Duration(seconds: 8));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _syncAnimation(double textWidth, double maxWidth) {
    final overflows = textWidth > maxWidth + 2;
    if (!overflows) {
      if (_controller.isAnimating) _controller.stop();
      return;
    }
    final distance = textWidth + _gap;
    final ms = ((distance / 36.0) * 1000).round().clamp(3500, 25000);
    if (_controller.duration?.inMilliseconds != ms) {
      _controller.duration = Duration(milliseconds: ms);
    }
    if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final tp = TextPainter(
          text: TextSpan(text: widget.text, style: widget.style),
          maxLines: 1,
          textDirection: ui.TextDirection.ltr,
        )..layout();
        _textWidth = tp.size.width;
        final overflows = _textWidth > constraints.maxWidth + 2;

        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _syncAnimation(_textWidth, constraints.maxWidth);
        });

        if (!overflows) {
          return Text(
            widget.text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: widget.style,
          );
        }

        final loopDist = _textWidth + _gap;
        return ClipRect(
          child: SizedBox(
            height: tp.size.height + 2,
            width: constraints.maxWidth,
            child: AnimatedBuilder(
              animation: _controller,
              builder: (_, _) {
                final dx = -(_controller.value * loopDist);
                return OverflowBox(
                  alignment: Alignment.centerLeft,
                  minWidth: 0,
                  maxWidth: double.infinity,
                  child: Transform.translate(
                    offset: Offset(dx, 0),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(widget.text, maxLines: 1, softWrap: false, style: widget.style),
                        const SizedBox(width: _gap),
                        Text(widget.text, maxLines: 1, softWrap: false, style: widget.style),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}
