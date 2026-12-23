import 'package:file_picker/file_picker.dart';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import '../core/theme.dart';
import '../models/issue.dart';
import '../repositories/issue_repository.dart';
import '../repositories/http_issue_repository.dart';
import 'package:url_launcher/url_launcher.dart';
class IssueFormScreen extends StatefulWidget {
  final IssueRepository repository;
  final Issue? issue;
  final DateTime? initialDate;
  final Issue? duplicateFrom;
  
  const IssueFormScreen({
    Key? key,
    required this.repository,
    this.issue,
    this.initialDate,
    this.duplicateFrom,
  }) : super(key: key);

  @override
  State<IssueFormScreen> createState() => _IssueFormScreenState();
}

class _IssueFormScreenState extends State<IssueFormScreen> {
  final _formKey = GlobalKey<FormState>();
  
  late DateTime _selectedDate;
  late String _selectedArea;
  late String _selectedKategori;
  late String _selectedStatus;
  late String _selectedPriority;
  final List<String> _priorities = ['', 'P0', 'P1', 'P2', 'P3'];
  final Map<String, String> _priorityLabels = {
    '': '-- Pilih Priority --',
    'P0': 'P0 — Critical',
    'P1': 'P1 — High',
    'P2': 'P2 — Medium',
    'P3': 'P3 — Common',
  };
  
  final _issueController = TextEditingController();
  final _penyebabController = TextEditingController();
  final _penangananController = TextEditingController();
  final _tagDetailController = TextEditingController();
  final Map<String, Future<Uint8List?>> _networkImageFutureCache = {};
  
  String? _evidencePath;
  String? _dokumentasiPath;
  String? _selectedDokumentasiLocalPath;
  bool _isSaving = false;
  final Set<String> _syncFields = <String>{};

  // Unique Issue tracking & duplication states
  bool _isDuplicateMode = false;
  List<Map<String, String>> _uniqueIssues = [];
  String? _selectedLegacyCode;
  String _generatedCodePreview = '';
  bool _isLoadingUniqueIssues = false;
  String _currentKodeIssue = '';

  String _selectedDivisi = 'Chocolatos X-Quest';
  String _selectedDeviceOrPart = '';
  String _selectedDeviceType = '';
  String _penyebabMode = 'new';

  final List<String> _divisis = const [
    'Chocolatos X-Quest',
    'Merchandise Store',
    'Chocolatos Cafe',
  ];

  List<Map<String, String>> _devicesParts = [
    {'name': 'Mini PC #1 Totem', 'type': 'Device'},
    {'name': 'PC Main Server', 'type': 'Device'},
    {'name': 'Router Dual Band Cafe', 'type': 'Device'},
    {'name': 'PC Kasir / POS Merchandise', 'type': 'Device'},
    {'name': 'Scanner Barcode Pintu', 'type': 'Device'},
    {'name': 'LED Panel / Module Videotron', 'type': 'Part'},
    {'name': 'Lampu Spotlight Display', 'type': 'Part'},
    {'name': 'LED Strap Tangga', 'type': 'Part'},
    {'name': 'Kursi Pengunjung Cafe', 'type': 'Part'},
  ];

  final List<String> _areas = [
    'ALL WAHANA',
    'INNOVATION STATION',
    'INNOVATION TRAIN',
    'CLEVO STATION',
    'CLEVO X-DREAMFARM',
    'CLEVO X-DREAMSPACE',
    'TUNNEL',
    'CHAMBER AI',
    'CHOCOLATOS BRIEFING ROOM',
    'X-GONDOLA'
  ];

  final List<String> _kategoris = ['SISTEM', 'ASSET'];
  final List<String> _statuses = ['pending', 'monitoring', 'solved'];
  final List<String> _tagOptions = [
    'Auto',
    'Koneksi Jaringan',
    'Asset Display',
    'Bug Konten',
    'Lampu Penerangan',
    'Sensor Input',
    'Software Aplikasi',
    'Mekanik Efek',
    'Kerusakan Fasilitas',
    'Listrik AC',
    'Lain-lain',
  ];
  late String _selectedTagIssue;
  
  // Penanganan Vendor recommendations
  final List<String> _penangananRecommendations = [
    'IT SUPPORT',
    'MAINTENANCE',
    'TIM IMAJI',
    'BU E',
    'OFFICER',
  ];
  final List<MapEntry<String, String>> _syncableFields = const [
    MapEntry(Issue.syncFieldPriority, 'Sinkron Priority'),
    MapEntry(Issue.syncFieldDivisi, 'Sinkron Divisi'),
    MapEntry(Issue.syncFieldArea, 'Sinkron Area'),
    MapEntry(Issue.syncFieldDeviceOrPart, 'Sinkron Device / Part'),
    MapEntry(Issue.syncFieldIssue, 'Sinkron Issue'),
    MapEntry(Issue.syncFieldKategori, 'Sinkron Kategori'),
    MapEntry(Issue.syncFieldTagIssue, 'Sinkron Tag'),
    MapEntry(Issue.syncFieldTagDetail, 'Sinkron Tag Detail'),
    MapEntry(Issue.syncFieldPenyebab, 'Sinkron Penyebab'),
    MapEntry(Issue.syncFieldPenanganan, 'Sinkron Penanganan'),
    MapEntry(Issue.syncFieldEviden, 'Sinkron Eviden'),
  ];

  String _resolveEvidenceUrl(String rawUrl) {
    try {
      final parsedUrl = Uri.parse(rawUrl);
      if (!parsedUrl.hasScheme) return rawUrl;

      if (parsedUrl.path.startsWith('/uploads/') &&
          widget.repository is HttpIssueRepository) {
        final repository = widget.repository as HttpIssueRepository;
        final apiUri = Uri.parse(repository.baseUrl);
        final baseUri = apiUri.replace(path: '', query: null, fragment: null);
        return baseUri.resolveUri(Uri(path: parsedUrl.path)).toString();
      }
    } catch (_) {}
    return rawUrl;
  }

  static const String _ngrokBypassValue = '69420';

  Map<String, String>? _networkImageHeaders(String url) {
    if (url.contains('ngrok')) {
      return const <String, String>{'ngrok-skip-browser-warning': _ngrokBypassValue};
    }
    return null;
  }

  Future<Uint8List?> _fetchNetworkImageBytes(String url) async {
    try {
      final response = await http.get(
        Uri.parse(url),
        headers: _networkImageHeaders(url),
      );
      if (response.statusCode >= 200 &&
          response.statusCode < 300 &&
          response.bodyBytes.isNotEmpty) {
        return response.bodyBytes;
      }
    } catch (_) {}
    return null;
  }

  Future<Uint8List?> _getNetworkImageFuture(String url) {
    return _networkImageFutureCache.putIfAbsent(
      url,
      () => _fetchNetworkImageBytes(url),
    );
  }

  @override
  void initState() {
    super.initState();
    _issueController.addListener(() {
      if (mounted) setState(() {});
    });
    _selectedDate = widget.issue?.tgl ?? widget.initialDate ?? DateTime.now();
    
    final sourceIssue = widget.issue ?? widget.duplicateFrom;

    // Dynamic matching of area to prevent Dropdown crash (case-insensitive alignment)
    final String issueArea = sourceIssue?.area ?? '';
    if (issueArea.isNotEmpty) {
      final match = _areas.firstWhere(
        (a) => a.trim().toLowerCase() == issueArea.trim().toLowerCase(),
        orElse: () {
          _areas.add(issueArea);
          return issueArea;
        },
      );
      _selectedArea = match;
    } else {
      _selectedArea = _areas.first;
    }

    final String issueKategori = sourceIssue?.kategori ?? '';
    if (issueKategori.isNotEmpty) {
      final match = _kategoris.firstWhere(
        (k) => k.trim().toLowerCase() == issueKategori.trim().toLowerCase(),
        orElse: () {
          _kategoris.add(issueKategori);
          return issueKategori;
        },
      );
      _selectedKategori = match;
    } else {
      _selectedKategori = _kategoris.first;
    }

    final String issueStatus = widget.issue?.status ?? ''; // Exclude duplicateFrom.status, start new as pending!
    if (issueStatus.isNotEmpty) {
      final match = _statuses.firstWhere(
        (s) => s.trim().toLowerCase() == issueStatus.trim().toLowerCase(),
        orElse: () {
          _statuses.add(issueStatus);
          return issueStatus;
        },
      );
      _selectedStatus = match;
    } else {
      _selectedStatus = _statuses.first;
    }

    _issueController.text = sourceIssue?.issue ?? '';
    _penyebabController.text = sourceIssue?.penyebab ?? '';
    _selectedPriority = sourceIssue?.priority ?? '';
    _penangananController.text = widget.issue?.penanganan ?? ''; // Exclude duplicateFrom.penanganan, start new empty!
    _tagDetailController.text = sourceIssue?.tagDetail ?? '';
    _evidencePath = widget.issue?.evide;
    _dokumentasiPath = widget.issue?.dokumentasi; // Only keep evidence for edits, not duplicates
    _currentKodeIssue = sourceIssue?.kodeIssue ?? ''; // Copied for duplicates too!
    _selectedDivisi = _divisis.contains(sourceIssue?.divisi) ? sourceIssue!.divisi : 'Chocolatos X-Quest';
    _selectedDeviceOrPart = sourceIssue?.deviceOrPart ?? '';
    _selectedDeviceType = sourceIssue?.deviceType ?? '';
    if (_selectedDeviceOrPart.isNotEmpty &&
        !_devicesParts.any((d) => d['name'] == _selectedDeviceOrPart)) {
      _devicesParts.add({
        'name': _selectedDeviceOrPart,
        'type': _selectedDeviceType.isNotEmpty ? _selectedDeviceType : 'Device',
      });
    }
    _penyebabMode = sourceIssue?.penyebabMode ?? 'new';

    final String issueTag = sourceIssue?.tagIssue ?? '';
    final String autoTagPreview = Issue.calculateTag(_issueController.text.trim());
    if (issueTag.isNotEmpty && !_tagOptions.contains(issueTag)) {
      _tagOptions.add(issueTag);
    }
    _selectedTagIssue = issueTag.isEmpty || issueTag == autoTagPreview ? 'Auto' : issueTag;

    _loadUniqueIssues();
    _loadDevicesParts();
  }

  Future<void> _loadDevicesParts() async {
    if (widget.repository is HttpIssueRepository) {
      final list = await (widget.repository as HttpIssueRepository).getDevicesParts();
      if (list.isNotEmpty && mounted) {
        setState(() {
          for (final item in list) {
            if (!_devicesParts.any((d) => d['name']!.toLowerCase() == item['name']!.toLowerCase())) {
              _devicesParts.add(item);
            }
          }
        });
      }
    }
  }

  Future<void> _showAddDevicePartDialog() async {
    final nameCtrl = TextEditingController();
    String selectedType = 'Device';
    final created = await showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          backgroundColor: AppTheme.cardBg,
          title: const Text('Tambah Device / Part Baru'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(hintText: 'Contoh: LED Strap Tangga'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: selectedType,
                items: const [
                  DropdownMenuItem(value: 'Device', child: Text('Device (Komputer / Mesin)')),
                  DropdownMenuItem(value: 'Part', child: Text('Part (Lampu / LED / Kursi)')),
                ],
                onChanged: (v) {
                  if (v != null) setLocal(() => selectedType = v);
                },
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
            ElevatedButton(
              onPressed: () async {
                final clean = nameCtrl.text.trim();
                if (clean.isEmpty) return;
                Map<String, String>? saved;
                if (widget.repository is HttpIssueRepository) {
                  saved = await (widget.repository as HttpIssueRepository).createDevicePart(clean, selectedType);
                }
                Navigator.pop(ctx, saved ?? {'name': clean, 'type': selectedType});
              },
              child: const Text('Simpan'),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    if (created != null && mounted) {
      setState(() {
        if (!_devicesParts.any((d) => d['name']!.toLowerCase() == created['name']!.toLowerCase())) {
          _devicesParts.add(created);
        }
        _selectedDeviceOrPart = created['name']!;
        _selectedDeviceType = created['type']!;
      });
    }
  }

  List<String> get _previousTagDetailsInSelectedArea {
    final Set<String> tags = {};
    for (var item in _uniqueIssues) {
      final area = item['area'] ?? '';
      if (area.trim().toLowerCase() == _selectedArea.trim().toLowerCase()) {
        final tag = item['tag_detail'] ?? '';
        if (tag.trim().isNotEmpty) {
          tags.add(tag.trim());
        }
      }
    }
    return tags.toList()..sort();
  }


  Future<void> _loadUniqueIssues() async {
    setState(() {
      _isLoadingUniqueIssues = true;
    });
    try {
      final list = await widget.repository.getUniqueIssues();
      final preview = await widget.repository.generateNextIssueCode();
      setState(() {
        _uniqueIssues = list;
        _generatedCodePreview = preview;
        if (widget.issue == null && widget.duplicateFrom == null) {
          _currentKodeIssue = preview; // Default to new code
        }
        _isLoadingUniqueIssues = false;
      });
    } catch (_) {
      setState(() {
        _isLoadingUniqueIssues = false;
      });
    }
  }

  @override
  void dispose() {
    _issueController.dispose();
    _penyebabController.dispose();
    _penangananController.dispose();
    _tagDetailController.dispose();
    super.dispose();
  }

  Future<void> _selectDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2030),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.dark(
              primary: AppTheme.accentYellow,
              onPrimary: AppTheme.primaryNavy,
              surface: AppTheme.cardBg,
              onSurface: AppTheme.textPrimary,
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked != null) {
      setState(() {
        _selectedDate = picked;
      });
    }
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      final picker = ImagePicker();
      final pickedFile = await picker.pickImage(source: source, imageQuality: 85);
      
      if (pickedFile != null) {
        final appDocDir = await getApplicationDocumentsDirectory();
        
        final kode = _currentKodeIssue.isNotEmpty ? _currentKodeIssue : 'CI000';
        final formattedDate = DateFormat('yyyyMMdd').format(_selectedDate);
        final uniqueId = DateTime.now().millisecondsSinceEpoch.toString().substring(10); // Short unique code to prevent file system conflicts
        final fileName = '${kode}_${formattedDate}_$uniqueId${p.extension(pickedFile.path)}';
        
        final savedFile = await File(pickedFile.path).copy('${appDocDir.path}/$fileName');
        
        setState(() {
          _evidencePath = savedFile.path;
        });
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error picking image: $e'), backgroundColor: Colors.redAccent),
      );
    }
  }

  Future<void> _pickVideo(ImageSource source) async {
    try {
      final picker = ImagePicker();
      final pickedFile = await picker.pickVideo(source: source);
      
      if (pickedFile != null) {
        final appDocDir = await getApplicationDocumentsDirectory();
        
        final kode = _currentKodeIssue.isNotEmpty ? _currentKodeIssue : 'CI000';
        final formattedDate = DateFormat('yyyyMMdd').format(_selectedDate);
        final uniqueId = DateTime.now().millisecondsSinceEpoch.toString().substring(10);
        final fileName = '${kode}_${formattedDate}_$uniqueId${p.extension(pickedFile.path)}';
        
        final savedFile = await File(pickedFile.path).copy('${appDocDir.path}/$fileName');
        
        setState(() {
          _evidencePath = savedFile.path;
        });
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error picking video: $e'), backgroundColor: Colors.redAccent),
      );
    }
  }

  void _showImageOptions() {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.cardBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.camera_alt, color: AppTheme.accentYellow),
                title: const Text('Ambil Foto (Camera)'),
                onTap: () {
                  Navigator.pop(context);
                  _pickImage(ImageSource.camera);
                },
              ),
              ListTile(
                leading: const Icon(Icons.photo_library, color: AppTheme.accentYellow),
                title: const Text('Pilih dari Galeri/Browser'),
                onTap: () {
                  Navigator.pop(context);
                  _pickImage(ImageSource.gallery);
                },
              ),
              ListTile(
                leading: const Icon(Icons.videocam, color: AppTheme.accentYellow),
                title: const Text('Ambil Video (Camera)'),
                onTap: () {
                  Navigator.pop(context);
                  _pickVideo(ImageSource.camera);
                },
              ),
              ListTile(
                leading: const Icon(Icons.video_library, color: AppTheme.accentYellow),
                title: const Text('Pilih Video dari Galeri'),
                onTap: () {
                  Navigator.pop(context);
                  _pickVideo(ImageSource.gallery);
                },
              ),
              if (_evidencePath != null)
                ListTile(
                  leading: const Icon(Icons.delete, color: Colors.redAccent),
                  title: const Text('Hapus Eviden'),
                  onTap: () {
                    Navigator.pop(context);
                    setState(() {
                      _evidencePath = null;
                    });
                  },
                ),
              ListTile(
                leading: const Icon(Icons.do_not_disturb_on_outlined, color: AppTheme.statusPending),
                title: const Text('No Need Eviden'),
                subtitle: const Text('Tandai bahwa issue ini tidak membutuhkan file eviden'),
                onTap: () {
                  Navigator.pop(context);
                  setState(() {
                    _evidencePath = Issue.noNeedEvidenValue;
                  });
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _saveForm() async {
    if (!_formKey.currentState!.validate()) return;
    
    setState(() {
      _isSaving = true;
    });

    final issue = Issue(
      id: widget.issue?.id,
      tgl: _selectedDate,
      divisi: _selectedDivisi,
      area: _selectedDivisi == 'Chocolatos X-Quest' ? _selectedArea : '',
      kategori: _selectedKategori,
      issue: _issueController.text.trim(),
      penanganan: _penangananController.text.trim(),
      status: _selectedStatus,
      perulanganMasalah: widget.issue?.perulanganMasalah ?? widget.duplicateFrom?.perulanganMasalah ?? 1,
      penyebab: _penyebabController.text.trim(),
      evide: _evidencePath,
      tagIssue: _selectedTagIssue == 'Auto'
          ? Issue.calculateTag(_issueController.text.trim())
          : _selectedTagIssue,
      kodeIssue: _currentKodeIssue,
      tagDetail: _tagDetailController.text.trim(),
      priority: _selectedPriority,
      dokumentasi: _dokumentasiPath,
      deviceOrPart: _selectedDeviceOrPart,
      deviceType: _selectedDeviceType,
      penyebabMode: _penyebabMode,
    );

    try {
      int savedId;
      if (widget.issue == null) {
        savedId = await widget.repository.insertIssue(issue);
      } else {
        await widget.repository.updateIssue(issue, syncFields: _syncFields);
        savedId = widget.issue!.id!;
      }

      // Upload local document file if selected
      if (_selectedDokumentasiLocalPath != null) {
        try {
          await widget.repository.uploadIssueDokumentasi(savedId, _selectedDokumentasiLocalPath!);
        } catch (uploadErr) {
          print('[IssueFormScreen] Gagal upload dokumen: $uploadErr');
        }
      } else if (widget.issue?.dokumentasi != null && _dokumentasiPath == null) {
        try {
          await widget.repository.deleteIssueDokumentasi(savedId);
        } catch (delErr) {
          print('[IssueFormScreen] Gagal hapus dokumen: $delErr');
        }
      }
      
      Navigator.pop(context, true);
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error saving issue: $e'), backgroundColor: Colors.redAccent),
      );
      setState(() {
        _isSaving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.issue != null;
    return Stack(
      children: [
        Scaffold(
          backgroundColor: AppTheme.background,
          appBar: AppBar(
            title: Text(isEdit ? 'EDIT ISSUE' : 'ADD NEW ISSUE'),
            actions: [
              if (!_isSaving)
                IconButton(
                  icon: const Icon(Icons.save, color: AppTheme.accentYellow),
                  onPressed: _saveForm,
                )
              else
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16.0),
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.accentYellow),
                  ),
                )
            ],
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Date picker
                  const Text('HARI & TANGGAL', style: TextStyle(color: AppTheme.textSecondary, fontSize: 12, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  InkWell(
                    onTap: _selectDate,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                      decoration: BoxDecoration(
                        color: AppTheme.secondaryNavy.withOpacity(0.5),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppTheme.borderNavy),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            DateFormat('EEEE, dd MMMM yyyy').format(_selectedDate),
                            style: const TextStyle(color: AppTheme.textPrimary, fontSize: 15),
                          ),
                          const Icon(Icons.calendar_today, color: AppTheme.accentYellow, size: 20),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),

                  const Text('DIVISI (2027)', style: TextStyle(color: AppTheme.textSecondary, fontSize: 12, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  _buildSyncOutline(
                    Issue.syncFieldDivisi,
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      decoration: BoxDecoration(
                        color: AppTheme.secondaryNavy.withOpacity(0.5),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppTheme.borderNavy),
                      ),
                      child: DropdownButtonFormField<String>(
                        decoration: const InputDecoration(border: InputBorder.none, filled: false),
                        value: _selectedDivisi,
                        items: _divisis.map((d) => DropdownMenuItem(value: d, child: Text(d))).toList(),
                        onChanged: (val) {
                          if (val != null) setState(() => _selectedDivisi = val);
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),

                  if (_selectedDivisi == 'Chocolatos X-Quest') ...[
                    const Text('AREA', style: TextStyle(color: AppTheme.textSecondary, fontSize: 12, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    _buildSyncOutline(
                      Issue.syncFieldArea,
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        decoration: BoxDecoration(
                          color: AppTheme.secondaryNavy.withOpacity(0.5),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppTheme.borderNavy),
                        ),
                        child: DropdownButtonFormField<String>(
                          decoration: const InputDecoration(border: InputBorder.none, filled: false),
                          value: _selectedArea,
                          items: _areas.map((a) {
                            return DropdownMenuItem(value: a, child: Text(a));
                          }).toList(),
                          onChanged: (val) {
                            if (val != null) {
                              setState(() {
                                _selectedArea = val;
                                _selectedLegacyCode = null;
                                if (_isDuplicateMode) {
                                  _currentKodeIssue = '';
                                  _issueController.clear();
                                  _penyebabController.clear();
                                }
                              });
                            }
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                  ],

                  // Category & Status row
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('KATEGORI', style: TextStyle(color: AppTheme.textSecondary, fontSize: 12, fontWeight: FontWeight.bold)),
                            const SizedBox(height: 8),
                            _buildSyncOutline(
                              Issue.syncFieldKategori,
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 16),
                                decoration: BoxDecoration(
                                  color: AppTheme.secondaryNavy.withOpacity(0.5),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: AppTheme.borderNavy),
                                ),
                                child: DropdownButtonFormField<String>(
                                  decoration: const InputDecoration(border: InputBorder.none, filled: false),
                                  value: _selectedKategori,
                                  items: _kategoris.map((k) {
                                    return DropdownMenuItem(value: k, child: Text(k));
                                  }).toList(),
                                  onChanged: (val) {
                                    if (val != null) {
                                      setState(() => _selectedKategori = val);
                                    }
                                  },
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('STATUS PERBAIKAN', style: TextStyle(color: AppTheme.textSecondary, fontSize: 12, fontWeight: FontWeight.bold)),
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 16),
                              decoration: BoxDecoration(
                                color: AppTheme.secondaryNavy.withOpacity(0.5),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: AppTheme.borderNavy),
                              ),
                              child: DropdownButtonFormField<String>(
                                decoration: const InputDecoration(border: InputBorder.none, filled: false),
                                value: _selectedStatus,
                                items: _statuses.map((s) {
                                  return DropdownMenuItem(value: s, child: Text(s.toUpperCase()));
                                }).toList(),
                                onChanged: (val) {
                                  if (val != null) {
                                    setState(() => _selectedStatus = val);
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),

                  // Device / Part (2027)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'DEVICE / PART${_selectedDeviceType.isNotEmpty ? ' ($_selectedDeviceType)' : ''}',
                        style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12, fontWeight: FontWeight.bold),
                      ),
                      TextButton.icon(
                        onPressed: _showAddDevicePartDialog,
                        icon: const Icon(Icons.add, size: 16, color: AppTheme.accentYellow),
                        label: const Text('Tambah Baru', style: TextStyle(color: AppTheme.accentYellow, fontSize: 12)),
                      ),
                    ],
                  ),
                  _buildSyncOutline(
                    Issue.syncFieldDeviceOrPart,
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      decoration: BoxDecoration(
                        color: AppTheme.secondaryNavy.withOpacity(0.5),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppTheme.borderNavy),
                      ),
                      child: DropdownButtonFormField<String>(
                        decoration: const InputDecoration(border: InputBorder.none, filled: false),
                        value: _selectedDeviceOrPart.isEmpty ? '' : _selectedDeviceOrPart,
                        isExpanded: true,
                        items: [
                          const DropdownMenuItem(value: '', child: Text('-- Pilih Device / Part (Opsional) --')),
                          ..._devicesParts.map((dp) => DropdownMenuItem(
                                value: dp['name']!,
                                child: Text('${dp['name']} [${dp['type']}]', overflow: TextOverflow.ellipsis),
                              )),
                        ],
                        onChanged: (val) {
                          setState(() {
                            _selectedDeviceOrPart = val ?? '';
                            final found = _devicesParts.firstWhere(
                              (d) => d['name'] == _selectedDeviceOrPart,
                              orElse: () => {'type': ''},
                            );
                            _selectedDeviceType = found['type'] ?? '';
                          });
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Priority Level
                  const Text('PRIORITY LEVEL', style: TextStyle(color: AppTheme.textSecondary, fontSize: 12, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  _buildSyncOutline(
                    Issue.syncFieldPriority,
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      decoration: BoxDecoration(
                        color: AppTheme.secondaryNavy.withOpacity(0.5),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppTheme.borderNavy),
                      ),
                      child: DropdownButtonFormField<String>(
                        decoration: const InputDecoration(border: InputBorder.none, filled: false),
                        value: _priorities.contains(_selectedPriority) ? _selectedPriority : '',
                        items: _priorities.map((p) {
                          Color dotColor;
                          if (p == 'P0') {
                            dotColor = Colors.redAccent;
                          } else if (p == 'P1') {
                            dotColor = Colors.orangeAccent;
                          } else if (p == 'P2') {
                            dotColor = Colors.amber;
                          } else {
                            dotColor = Colors.blueAccent;
                          }
                          return DropdownMenuItem(
                            value: p,
                            child: Row(
                              children: [
                                if (p.isNotEmpty) ...[
                                  Container(
                                    width: 10,
                                    height: 10,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: dotColor,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                ],
                                Text(
                                  _priorityLabels[p] ?? p,
                                  style: TextStyle(
                                    color: p == 'P0' ? Colors.redAccent :
                                           p == 'P1' ? Colors.orangeAccent :
                                           p == 'P2' ? Colors.amber :
                                           p == 'P3' ? Colors.lightBlueAccent : AppTheme.textSecondary,
                                    fontWeight: p.isNotEmpty ? FontWeight.bold : FontWeight.normal,
                                    fontSize: 14,
                                  ),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                        onChanged: (val) {
                          if (val != null) {
                            setState(() => _selectedPriority = val);
                          }
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),

                  if (widget.issue == null) ...[
                    // Premium Card for Duplication Selection
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: AppTheme.secondaryNavy.withOpacity(0.3),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppTheme.borderNavy),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'APAKAH KENDALA INI PERNAH TERJADI SEBELUMNYA?',
                            style: TextStyle(color: AppTheme.accentYellow, fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 0.5),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: InkWell(
                                  onTap: () {
                                    setState(() {
                                      _isDuplicateMode = false;
                                      _currentKodeIssue = _generatedCodePreview;
                                      _issueController.clear();
                                      _penyebabController.clear();
                                      _selectedLegacyCode = null;
                                    });
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(vertical: 12),
                                    decoration: BoxDecoration(
                                      color: !_isDuplicateMode ? AppTheme.accentYellow : Colors.transparent,
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: !_isDuplicateMode ? AppTheme.accentYellow : AppTheme.borderNavy,
                                      ),
                                    ),
                                    child: Center(
                                      child: Text(
                                        'Belum Pernah (Baru)',
                                        style: TextStyle(
                                          color: !_isDuplicateMode ? AppTheme.primaryNavy : AppTheme.textPrimary,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: InkWell(
                                  onTap: () {
                                    setState(() {
                                      _isDuplicateMode = true;
                                      _currentKodeIssue = '';
                                      _issueController.clear();
                                      _penyebabController.clear();
                                    });
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(vertical: 12),
                                    decoration: BoxDecoration(
                                      color: _isDuplicateMode ? AppTheme.accentYellow : Colors.transparent,
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: _isDuplicateMode ? AppTheme.accentYellow : AppTheme.borderNavy,
                                      ),
                                    ),
                                    child: Center(
                                      child: Text(
                                        'Pernah (Duplikat)',
                                        style: TextStyle(
                                          color: _isDuplicateMode ? AppTheme.primaryNavy : AppTheme.textPrimary,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (_isDuplicateMode) ...[
                            const SizedBox(height: 16),
                            const Text(
                              'PILIH KENDALA TERDAHULU',
                              style: TextStyle(color: AppTheme.textSecondary, fontSize: 10, fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 8),
                            _isLoadingUniqueIssues
                                ? const Center(child: CircularProgressIndicator(color: AppTheme.accentYellow))
                                : () {
                                    final filteredUniqueIssues = _uniqueIssues.where((item) {
                                      final itemArea = item['area'] ?? '';
                                      return itemArea.trim().toLowerCase() == _selectedArea.trim().toLowerCase();
                                    }).toList();

                                    if (filteredUniqueIssues.isEmpty) {
                                      return Padding(
                                        padding: const EdgeInsets.symmetric(vertical: 8.0),
                                        child: Text(
                                          'Belum ada riwayat kendala di area "$_selectedArea".',
                                          style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12),
                                        ),
                                      );
                                    }

                                    return Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 12),
                                      decoration: BoxDecoration(
                                        color: AppTheme.secondaryNavy.withOpacity(0.5),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(color: AppTheme.borderNavy),
                                      ),
                                      child: DropdownButtonHideUnderline(
                                        child: DropdownButton<String>(
                                          isExpanded: true,
                                          value: _selectedLegacyCode,
                                          hint: const Text('Cari/pilih kendala yang sama...', style: TextStyle(color: AppTheme.textSecondary, fontSize: 13)),
                                          dropdownColor: AppTheme.cardBg,
                                          items: filteredUniqueIssues.map((issueItem) {
                                            return DropdownMenuItem<String>(
                                              value: issueItem['kode_issue'],
                                              child: Text(
                                                '[${issueItem['kode_issue']}] ${issueItem['issue']}',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(fontSize: 13, color: AppTheme.textPrimary),
                                              ),
                                            );
                                          }).toList(),
                                          onChanged: (val) {
                                            if (val != null) {
                                              final selected = _uniqueIssues.firstWhere((item) => item['kode_issue'] == val);
                                              setState(() {
                                                _selectedLegacyCode = val;
                                                _currentKodeIssue = val;
                                                _issueController.text = selected['issue'] ?? '';
                                                _penyebabController.text = selected['penyebab'] ?? '';
                                                _tagDetailController.text = selected['tag_detail'] ?? '';
                                                _penangananController.clear();
                                                _selectedStatus = _statuses.first; // default to 'pending'
                                                
                                                final String legacyEvide = selected['evide'] ?? '';
                                                if (legacyEvide.isNotEmpty && legacyEvide.toLowerCase() != 'null') {
                                                  _evidencePath = legacyEvide;
                                                } else {
                                                  _evidencePath = null;
                                                }

                                                final String legacyKategori = selected['kategori'] ?? '';
                                                if (legacyKategori.isNotEmpty) {
                                                  final match = _kategoris.firstWhere(
                                                    (k) => k.trim().toLowerCase() == legacyKategori.trim().toLowerCase(),
                                                    orElse: () => _selectedKategori,
                                                  );
                                                  _selectedKategori = match;
                                                }

                                                final String legacyArea = selected['area'] ?? '';
                                                if (legacyArea.isNotEmpty) {
                                                  final match = _areas.firstWhere(
                                                    (a) => a.trim().toLowerCase() == legacyArea.trim().toLowerCase(),
                                                    orElse: () {
                                                      _areas.add(legacyArea);
                                                      return legacyArea;
                                                    },
                                                  );
                                                  _selectedArea = match;
                                                }
                                              });
                                              ScaffoldMessenger.of(context).showSnackBar(
                                                SnackBar(
                                                  content: Text('Kendala diduplikat dari $val. Data terisi otomatis!'),
                                                  backgroundColor: AppTheme.statusSolved,
                                                  duration: const Duration(seconds: 2),
                                                ),
                                              );
                                            }
                                          },
                                        ),
                                      ),
                                    );
                                  }(),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                  ] else ...[
                    // If editing, display the prominent golden badge showing the Issue's code
                    Row(
                      children: [
                        const Text('KODE TRACKING: ', style: TextStyle(color: AppTheme.textSecondary, fontSize: 12, fontWeight: FontWeight.bold)),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: AppTheme.accentYellow.withOpacity(0.15),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: AppTheme.accentYellow),
                          ),
                          child: Text(
                            _currentKodeIssue,
                            style: const TextStyle(color: AppTheme.accentYellow, fontSize: 12, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                  ],

                  // Issue text
                  const Text('ISSUE / KENDALA', style: TextStyle(color: AppTheme.textSecondary, fontSize: 12, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  _buildSyncOutline(
                    Issue.syncFieldIssue,
                    TextFormField(
                      controller: _issueController,
                      maxLines: 3,
                      readOnly: _isDuplicateMode,
                      decoration: InputDecoration(
                        hintText: _isDuplicateMode ? 'Pilih kendala terdahulu di atas' : 'Masukkan penjelasan issue secara lengkap',
                        fillColor: _isDuplicateMode ? AppTheme.secondaryNavy.withOpacity(0.2) : null,
                      ),
                      validator: (val) => val == null || val.trim().isEmpty ? 'Mohon isi kolom issue' : null,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text('KLASIFIKASI TAG', style: TextStyle(color: AppTheme.textSecondary, fontSize: 12, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  _buildSyncOutline(
                    Issue.syncFieldTagIssue,
                    DropdownButtonFormField<String>(
                      value: _selectedTagIssue,
                      decoration: InputDecoration(
                        hintText: 'Pilih tag manual atau Auto',
                        helperText: 'Auto mengikuti isi issue, manual akan disimpan apa adanya',
                      ),
                      dropdownColor: AppTheme.cardBg,
                      items: _tagOptions.map((tag) {
                        return DropdownMenuItem<String>(
                          value: tag,
                          child: Text(tag),
                        );
                      }).toList(),
                      onChanged: (val) {
                        if (val == null) return;
                        setState(() {
                          _selectedTagIssue = val;
                        });
                      },
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Text('TAG DETAIL', style: TextStyle(color: AppTheme.textSecondary, fontSize: 12, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  if (_previousTagDetailsInSelectedArea.isNotEmpty) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppTheme.secondaryNavy.withOpacity(0.35),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppTheme.borderNavy),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'REKOMENDASI TAG DETAIL AREA $_selectedArea',
                            style: const TextStyle(
                              color: AppTheme.accentYellow,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Pilih salah satu saran di bawah sebelum mengetik manual.',
                            style: TextStyle(
                              color: AppTheme.textSecondary,
                              fontSize: 11,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: _previousTagDetailsInSelectedArea.map((tag) {
                              return ActionChip(
                                backgroundColor: AppTheme.accentYellow.withOpacity(0.15),
                                side: const BorderSide(color: AppTheme.accentYellow),
                                label: Text(
                                  tag,
                                  style: const TextStyle(
                                    color: AppTheme.accentYellow,
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                onPressed: () {
                                  setState(() {
                                    _tagDetailController.text = tag;
                                  });
                                },
                              );
                            }).toList(),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  _buildSyncOutline(
                    Issue.syncFieldTagDetail,
                    TextFormField(
                      controller: _tagDetailController,
                      decoration: const InputDecoration(
                        hintText: 'Masukkan detail tag issue',
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          const Text('Preview Otomatis: ', style: TextStyle(color: AppTheme.textSecondary, fontSize: 11)),
                          const SizedBox(width: 4),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: AppTheme.accentYellow.withOpacity(0.15),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              Issue.calculateTag(_issueController.text.trim()),
                              style: const TextStyle(color: AppTheme.accentYellow, fontSize: 11, fontWeight: FontWeight.bold),
                            ),
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          const Text('Kode Issue: ', style: TextStyle(color: AppTheme.textSecondary, fontSize: 11)),
                          const SizedBox(width: 4),
                          Text(
                            _currentKodeIssue.isNotEmpty ? _currentKodeIssue : 'Generating...',
                            style: const TextStyle(color: AppTheme.accentYellow, fontSize: 11, fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),

                  // Penanganan Vendor (Editable + Recommendations)
                  const Text('PENANGANAN VENDOR', style: TextStyle(color: AppTheme.textSecondary, fontSize: 12, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  _buildSyncOutline(
                    Issue.syncFieldPenanganan,
                    TextFormField(
                      controller: _penangananController,
                      decoration: InputDecoration(
                        hintText: 'Nama vendor / penanganan',
                        suffixIcon: PopupMenuButton<String>(
                          icon: const Icon(Icons.arrow_drop_down, color: AppTheme.accentYellow),
                          onSelected: (val) {
                            _penangananController.text = val;
                          },
                          itemBuilder: (context) {
                            return _penangananRecommendations.map((r) {
                              return PopupMenuItem(value: r, child: Text(r));
                            }).toList();
                          },
                        ),
                      ),
                      validator: (val) => val == null || val.trim().isEmpty ? 'Mohon isi penanganan vendor' : null,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: _penangananRecommendations.map((vendor) {
                      final isSelected = _penangananController.text.trim().toUpperCase() == vendor;
                      return InkWell(
                        onTap: () {
                          setState(() {
                            _penangananController.text = vendor;
                          });
                        },
                        borderRadius: BorderRadius.circular(20),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: isSelected ? AppTheme.accentYellow.withOpacity(0.2) : AppTheme.secondaryNavy,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: isSelected ? AppTheme.accentYellow : AppTheme.borderNavy,
                            ),
                          ),
                          child: Text(
                            vendor,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                              color: isSelected ? AppTheme.accentYellow : AppTheme.textSecondary,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 20),

                  // Causes
                  const Text('PENYEBAB', style: TextStyle(color: AppTheme.textSecondary, fontSize: 12, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  _buildSyncOutline(
                    Issue.syncFieldPenyebab,
                    TextFormField(
                      controller: _penyebabController,
                      maxLines: 2,
                      decoration: const InputDecoration(hintText: 'Penyebab terjadinya kendala'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text('Penyebab Baru (Opsi 2)', style: TextStyle(fontSize: 11)),
                        selected: _penyebabMode != 'sync',
                        onSelected: (_) => setState(() => _penyebabMode = 'new'),
                      ),
                      ChoiceChip(
                        label: const Text('Sinkron Semua Log (Opsi 1)', style: TextStyle(fontSize: 11)),
                        selected: _penyebabMode == 'sync',
                        onSelected: (_) => setState(() => _penyebabMode = 'sync'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),

                  // Photo/Video Evidence Capture picker
                  const Text('EVIDEN FOTO / VIDEO', style: TextStyle(color: AppTheme.textSecondary, fontSize: 12, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  _buildSyncOutline(Issue.syncFieldEviden, _buildEvidenceDisplay()),
                  _buildDokumentasiSection(),
                  const SizedBox(height: 40),

                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: _isSaving ? null : _saveForm,
                      child: Text(isEdit ? 'UPDATE ISSUE' : 'CREATE ISSUE'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          floatingActionButton: isEdit ? _buildSyncFab() : null,
        ),
        if (_isSaving)
          Container(
            color: Colors.black.withOpacity(0.6),
            child: Center(
              child: Card(
                color: AppTheme.cardBg,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                elevation: 12,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32.0, vertical: 24.0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(
                        valueColor: AlwaysStoppedAnimation<Color>(AppTheme.accentYellow),
                      ),
                      const SizedBox(height: 20),
                      const Text(
                        'UPLOADING EVIDENCE...',
                        style: TextStyle(
                          color: AppTheme.textPrimary,
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                          letterSpacing: 1.0,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _evidencePath != null &&
                                (_evidencePath!.toLowerCase().endsWith('.mp4') ||
                                    _evidencePath!.toLowerCase().endsWith('.mov') ||
                                    _evidencePath!.toLowerCase().endsWith('.avi') ||
                                    _evidencePath!.toLowerCase().endsWith('.mkv') ||
                                    _evidencePath!.toLowerCase().endsWith('.webm') ||
                                    _evidencePath!.toLowerCase().endsWith('.3gp'))
                            ? 'Uploading video file. This might take a few moments...'
                            : 'Saving issue details...',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: AppTheme.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }


  Future<void> _pickDocument() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'docx', 'doc'],
      );
      if (result != null && result.files.single.path != null) {
        setState(() {
          _selectedDokumentasiLocalPath = result.files.single.path;
          _dokumentasiPath = result.files.single.path;
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal memilih file dokumen: $e'), backgroundColor: Colors.redAccent),
        );
      }
    }
  }

  Future<void> _openDocument(String docPath) async {
    try {
      final isUrl = docPath.startsWith('http://') || docPath.startsWith('https://');
      final targetUrl = isUrl ? _resolveEvidenceUrl(docPath) : docPath;
      final uri = isUrl ? Uri.parse(targetUrl) : Uri.file(targetUrl);
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Tidak dapat membuka file dokumen'), backgroundColor: Colors.redAccent),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error membuka dokumen: $e'), backgroundColor: Colors.redAccent),
        );
      }
    }
  }

  Widget _buildDokumentasiSection() {
    final bool isP0P1 = _selectedPriority == 'P0' || _selectedPriority == 'P1';
    final bool hasDoc = _dokumentasiPath != null && _dokumentasiPath!.trim().isNotEmpty;

    // Tampilkan bila priority P0/P1 atau sudah ada dokumen sebelumnya
    if (!isP0P1 && !hasDoc) {
      return const SizedBox.shrink();
    }

    final String fileName = hasDoc ? p.basename(_dokumentasiPath!) : '';
    final bool isPdf = fileName.toLowerCase().endsWith('.pdf');

    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.indigo.withOpacity(0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.indigoAccent.withOpacity(0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: const [
                  Icon(Icons.menu_book_rounded, color: AppTheme.accentYellow, size: 18),
                  SizedBox(width: 8),
                  Text(
                    'DOKUMENTASI SOP / INVESTIGASI',
                    style: TextStyle(
                      color: AppTheme.accentYellow,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.5,
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.indigo.withOpacity(0.2),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  'Khusus P0 & P1',
                  style: TextStyle(color: Colors.indigoAccent, fontSize: 10, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Lampirkan dokumen investigasi atau SOP penanganan kendala format PDF atau Word (.DOCX).',
            style: TextStyle(color: AppTheme.textSecondary, fontSize: 11),
          ),
          const SizedBox(height: 12),

          if (hasDoc) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.cardBg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.indigoAccent.withOpacity(0.4)),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: isPdf ? Colors.redAccent.withOpacity(0.15) : Colors.blueAccent.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      isPdf ? Icons.picture_as_pdf : Icons.description,
                      color: isPdf ? Colors.redAccent : Colors.lightBlueAccent,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          fileName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppTheme.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _selectedDokumentasiLocalPath != null
                              ? 'File baru siap diunggah saat disimpan'
                              : 'Tersimpan di server',
                          style: TextStyle(
                            color: _selectedDokumentasiLocalPath != null ? AppTheme.accentYellow : Colors.tealAccent,
                            fontSize: 10,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => _openDocument(_dokumentasiPath!),
                    icon: const Icon(Icons.open_in_new, size: 14),
                    label: const Text('Buka Dokumen', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.indigoAccent,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: _pickDocument,
                  icon: const Icon(Icons.refresh, size: 14),
                  label: const Text('Ganti', style: TextStyle(fontSize: 11)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.textPrimary,
                    side: const BorderSide(color: AppTheme.borderNavy),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  onPressed: () {
                    setState(() {
                      _dokumentasiPath = null;
                      _selectedDokumentasiLocalPath = null;
                    });
                  },
                  icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 20),
                  tooltip: 'Hapus Dokumen',
                ),
              ],
            ),
          ] else ...[
            InkWell(
              onTap: _pickDocument,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 16),
                decoration: BoxDecoration(
                  color: AppTheme.cardBg.withOpacity(0.6),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Colors.indigoAccent.withOpacity(0.3),
                    style: BorderStyle.solid,
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: const [
                    Icon(Icons.upload_file_rounded, color: AppTheme.accentYellow, size: 22),
                    SizedBox(width: 10),
                    Text(
                      'PILIH FILE DOKUMEN (PDF / DOCX)',
                      style: TextStyle(
                        color: AppTheme.accentYellow,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 8),
          const Text(
            '💡 Dokumen bersifat opsional dan tidak akan memengaruhi penghitungan data tidak lengkap.',
            style: TextStyle(color: AppTheme.textSecondary, fontSize: 10, fontStyle: FontStyle.italic),
          ),
        ],
      ),
    );
  }

  Widget _buildEvidenceDisplay() {
    final String? cleanPath = _evidencePath?.trim().toUpperCase().replaceAll(' ', '_');
    final isNoNeedEviden = cleanPath == Issue.noNeedEvidenValue || cleanPath == 'NO_NEED_EVIDENCE';

    if (isNoNeedEviden) {
      return InkWell(
        onTap: _showImageOptions,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          decoration: BoxDecoration(
            color: AppTheme.secondaryNavy,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppTheme.borderNavy),
          ),
          child: Column(
            children: [
              Container(
                height: 150,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: AppTheme.statusPending.withOpacity(0.12),
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
                ),
                child: const Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.do_not_disturb_on_outlined,
                      color: AppTheme.statusPending,
                      size: 52,
                    ),
                    SizedBox(height: 10),
                    Text(
                      'NO NEED EVIDEN',
                      style: TextStyle(
                        color: AppTheme.textPrimary,
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        letterSpacing: 0.5,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Issue ini ditandai tidak memerlukan file bukti.',
                      style: TextStyle(
                        color: AppTheme.textSecondary,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              ListTile(
                title: const Text(
                  'No Need Eviden',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                ),
                subtitle: const Text(
                  'Tap edit untuk mengganti ke foto, video, atau hapus penanda ini.',
                  style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                ),
                trailing: IconButton(
                  icon: const Icon(Icons.edit, color: AppTheme.accentYellow),
                  onPressed: _showImageOptions,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (_evidencePath != null && 
        _evidencePath!.trim().isNotEmpty && 
        _evidencePath!.trim().toLowerCase() != 'null') {
      
      final isUrl = _evidencePath!.startsWith('http://') || _evidencePath!.startsWith('https://');
      final resolvedUrl = isUrl ? _resolveEvidenceUrl(_evidencePath!) : _evidencePath!;
      final lowerPath = _evidencePath!.toLowerCase();
      
      bool isLocalFileExists = false;
      if (!isUrl) {
        try {
          final file = File(_evidencePath!);
          isLocalFileExists = file.existsSync();
        } catch (_) {
          isLocalFileExists = false;
        }
      }

      final isGoogleDrive = lowerPath.contains('drive.google.com') || lowerPath.contains('docs.google.com');
      
      final isVideo = lowerPath.endsWith('.mp4') || 
                      lowerPath.endsWith('.mov') || 
                      lowerPath.endsWith('.avi') || 
                      lowerPath.endsWith('.mkv') || 
                      lowerPath.endsWith('.webm') || 
                      lowerPath.endsWith('.3gp');

      // Check if it's a direct image file
      final isImage = (lowerPath.endsWith('.jpg') || 
                       lowerPath.endsWith('.jpeg') || 
                       lowerPath.endsWith('.png') || 
                       lowerPath.endsWith('.gif') || 
                       lowerPath.endsWith('.webp') || 
                       lowerPath.contains('supabase.co/storage/v1/object/public') ||
                       lowerPath.contains('firebasestorage.googleapis.com')) && !isVideo;

      return Container(
        decoration: BoxDecoration(
          color: AppTheme.secondaryNavy,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppTheme.borderNavy),
        ),
        child: Column(
          children: [
            ClipRRect(
              borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
              child: isUrl
                  ? (isVideo
                      ? Container(
                          height: 200,
                          width: double.infinity,
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              colors: [AppTheme.primaryNavy, AppTheme.secondaryNavy],
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                            ),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              IconButton(
                                iconSize: 70,
                                icon: const Icon(
                                  Icons.play_circle_fill,
                                  color: AppTheme.accentYellow,
                                ),
                                onPressed: () async {
                                  try {
                                    final url = Uri.parse(resolvedUrl);
                                    final isNgrok = url.host.contains('ngrok');
                                    if (await canLaunchUrl(url)) {
                                      if (isNgrok) {
                                        await launchUrl(
                                          url, 
                                          mode: LaunchMode.inAppWebView,
                                          webViewConfiguration: const WebViewConfiguration(
                                            headers: <String, String>{'ngrok-skip-browser-warning': _ngrokBypassValue},
                                          ),
                                        );
                                      } else {
                                        await launchUrl(url, mode: LaunchMode.externalApplication);
                                      }
                                    }
                                  } catch (_) {}
                                },
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'PREVIEW EVIDEN VIDEO',
                                style: TextStyle(color: AppTheme.textPrimary, fontWeight: FontWeight.bold, fontSize: 13, letterSpacing: 0.5),
                              ),
                              const Text(
                                'Tap play to view in system player',
                                style: TextStyle(color: AppTheme.textSecondary, fontSize: 11),
                              ),
                            ],
                          ),
                        )
                      : (!isImage
                          ? Container(
                              height: 150,
                              width: double.infinity,
                              color: AppTheme.primaryNavy,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    isGoogleDrive ? Icons.insert_drive_file : Icons.link,
                                    color: AppTheme.accentYellow,
                                    size: 50,
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    isGoogleDrive ? 'Google Drive Document' : 'Attachment Web Link',
                                    style: const TextStyle(color: AppTheme.textPrimary, fontWeight: FontWeight.bold, fontSize: 13),
                                  ),
                                  const SizedBox(height: 8),
                                  ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                      backgroundColor: AppTheme.accentYellow.withOpacity(0.2),
                                      foregroundColor: AppTheme.accentYellow,
                                      side: const BorderSide(color: AppTheme.accentYellow, width: 1),
                                    ),
                                    onPressed: () async {
                                      try {
                                        final url = Uri.parse(resolvedUrl);
                                        if (await canLaunchUrl(url)) {
                                          await launchUrl(url, mode: LaunchMode.externalApplication);
                                        }
                                      } catch (_) {}
                                    },
                                    icon: const Icon(Icons.open_in_new, size: 16),
                                    label: Text(
                                      isGoogleDrive ? 'Open Drive Link' : 'Open Link',
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ),
                                ],
                              ),
                            )
                          : _buildRemoteImagePreview(resolvedUrl)))
                  : (isVideo && isLocalFileExists
                      ? Container(
                          height: 200,
                          width: double.infinity,
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              colors: [AppTheme.primaryNavy, AppTheme.secondaryNavy],
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                            ),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              IconButton(
                                iconSize: 70,
                                icon: const Icon(
                                  Icons.play_circle_fill,
                                  color: AppTheme.accentYellow,
                                ),
                                onPressed: () async {
                                  try {
                                    final url = Uri.file(_evidencePath!);
                                    if (await canLaunchUrl(url)) {
                                      await launchUrl(url, mode: LaunchMode.externalApplication);
                                    }
                                  } catch (e) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text('Cannot open video: $e'), backgroundColor: Colors.redAccent),
                                    );
                                  }
                                },
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'LOKAL EVIDEN VIDEO',
                                style: TextStyle(color: AppTheme.textPrimary, fontWeight: FontWeight.bold, fontSize: 13, letterSpacing: 0.5),
                              ),
                              Text(
                                p.basename(_evidencePath!),
                                style: const TextStyle(color: AppTheme.textSecondary, fontSize: 11),
                              ),
                            ],
                          ),
                        )
                      : (isLocalFileExists
                          ? Image.file(
                              File(_evidencePath!),
                              height: 200,
                              width: double.infinity,
                              fit: BoxFit.cover,
                              errorBuilder: (context, error, stackTrace) => Container(
                                height: 200,
                                color: AppTheme.primaryNavy,
                                child: const Center(
                                  child: Icon(Icons.broken_image, color: Colors.redAccent, size: 50),
                                ),
                              ),
                            )
                          : Container(
                              height: 150,
                              width: double.infinity,
                              color: AppTheme.primaryNavy,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(
                                    Icons.warning_amber_rounded,
                                    color: AppTheme.statusPending,
                                    size: 50,
                                  ),
                                  const SizedBox(height: 12),
                                  const Text(
                                    'File Eviden Tidak Ditemukan',
                                    style: TextStyle(color: AppTheme.textPrimary, fontWeight: FontWeight.bold, fontSize: 13),
                                  ),
                                  const SizedBox(height: 4),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 24),
                                    child: Text(
                                      'File lokal tidak ada di perangkat ini (data impor/lama). Silakan upload ulang.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(color: AppTheme.textSecondary.withOpacity(0.8), fontSize: 10),
                                    ),
                                  ),
                                ],
                              ),
                            ))),
            ),
            ListTile(
              title: Text(
                isUrl
                    ? (isVideo
                        ? 'Video Eviden Online'
                        : (!isImage
                            ? (isGoogleDrive ? 'Google Drive Link' : 'Web Document Link')
                            : 'Remote Image Link'))
                    : (isLocalFileExists
                        ? (isVideo ? 'Video Eviden Lokal' : 'Photo Attachment')
                        : 'File Tidak Ditemukan / Legacy Path'),
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
              ),
              subtitle: Text(
                !isUrl ? p.basename(_evidencePath!) : _evidencePath!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
              ),
              trailing: IconButton(
                icon: const Icon(Icons.edit, color: AppTheme.accentYellow),
                onPressed: _showImageOptions,
              ),
            )
          ],
        ),
      );
    }

    return InkWell(
      onTap: _showImageOptions,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        height: 120,
        decoration: BoxDecoration(
          color: AppTheme.secondaryNavy.withOpacity(0.3),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppTheme.borderNavy, style: BorderStyle.solid),
        ),
        child: const Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.add_a_photo, color: AppTheme.accentYellow, size: 30),
              SizedBox(height: 8),
              Text(
                'Upload Evidence Photo',
                style: TextStyle(color: AppTheme.textSecondary, fontSize: 13, fontWeight: FontWeight.bold),
              ),
              Text(
                'Capture with Camera or select from Gallery',
                style: TextStyle(color: AppTheme.textSecondary, fontSize: 10),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSyncFab() {
    final hasSync = _syncFields.isNotEmpty;
    return FloatingActionButton(
      heroTag: 'syncFab',
      backgroundColor: Colors.transparent,
      elevation: 0,
      onPressed: _showSyncOptionsPopup,
      child: Container(
        width: 64,
        height: 64,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            colors: hasSync
                ? [AppTheme.accentYellow, const Color(0xFFFFD86B)]
                : [AppTheme.secondaryNavy, AppTheme.primaryNavy],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          border: Border.all(
            color: hasSync ? AppTheme.accentYellow : AppTheme.borderNavy,
            width: 1.6,
          ),
          boxShadow: [
            BoxShadow(
              color: (hasSync ? AppTheme.accentYellow : AppTheme.primaryNavy)
                  .withOpacity(0.35),
              blurRadius: 18,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            Icon(
              hasSync ? Icons.sync : Icons.tune,
              color: hasSync ? AppTheme.primaryNavy : AppTheme.accentYellow,
              size: 28,
            ),
            Positioned(
              top: -2,
              right: -2,
              child: Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: hasSync ? AppTheme.primaryNavy : AppTheme.cardBg,
                  border: Border.all(color: AppTheme.accentYellow, width: 1.4),
                ),
                child: Center(
                  child: Text(
                    hasSync ? _syncFields.length.toString() : '0',
                    style: TextStyle(
                      color: hasSync ? AppTheme.accentYellow : AppTheme.textSecondary,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRemoteImagePreview(String imageUrl) {
    return FutureBuilder<Uint8List?>(
      future: _getNetworkImageFuture(imageUrl),
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return Container(
            height: 200,
            color: AppTheme.primaryNavy,
            child: const Center(
              child: CircularProgressIndicator(
                color: AppTheme.accentYellow,
              ),
            ),
          );
        }

        final bytes = snapshot.data;
        if (bytes != null && bytes.isNotEmpty) {
          return Image.memory(
            bytes,
            height: 200,
            width: double.infinity,
            fit: BoxFit.cover,
            errorBuilder: (context, error, stackTrace) {
              return _buildRemoteImageError(imageUrl);
            },
          );
        }

        return _buildRemoteImageError(imageUrl);
      },
    );
  }

  Widget _buildRemoteImageError(String imageUrl) {
    return Container(
      height: 200,
      color: AppTheme.primaryNavy,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.broken_image, color: Colors.redAccent, size: 50),
          const SizedBox(height: 8),
          const Text(
            'Preview gambar gagal dimuat',
            style: TextStyle(
              color: AppTheme.textPrimary,
              fontSize: 12,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 6),
          TextButton(
            onPressed: () async {
              try {
                final url = Uri.parse(imageUrl);
                if (await canLaunchUrl(url)) {
                  await launchUrl(url, mode: LaunchMode.externalApplication);
                }
              } catch (_) {}
            },
            child: const Text('Buka file'),
          ),
        ],
      ),
    );
  }

  Future<void> _showSyncOptionsPopup() async {
    if (widget.issue == null || _currentKodeIssue.trim().isEmpty) return;

    final tempSelection = Set<String>.from(_syncFields);

    final result = await showDialog<Set<String>>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return AlertDialog(
              backgroundColor: AppTheme.cardBg,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
              contentPadding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              title: Row(
                children: [
                  const Icon(Icons.sync, color: AppTheme.accentYellow, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Sinkronisasi $_currentKodeIssue',
                      style: const TextStyle(
                        color: AppTheme.textPrimary,
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 420,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Pilih field yang ingin disamakan ke semua data dengan kode issue yang sama. Tanggal tidak ikut sinkron.',
                        style: TextStyle(
                          color: AppTheme.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 14),
                      ..._syncableFields.map((entry) {
                        final checked = tempSelection.contains(entry.key);
                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          decoration: BoxDecoration(
                            color: checked ? AppTheme.accentYellow.withOpacity(0.10) : Colors.transparent,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: checked ? AppTheme.accentYellow : AppTheme.borderNavy.withOpacity(0.7),
                            ),
                          ),
                          child: CheckboxListTile(
                            value: checked,
                            activeColor: AppTheme.accentYellow,
                            checkColor: AppTheme.primaryNavy,
                            controlAffinity: ListTileControlAffinity.leading,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                            title: Text(
                              entry.value,
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                            ),
                            subtitle: const Text(
                              'Field ini akan ikut diperbarui ke riwayat dengan kode issue sama.',
                              style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                            ),
                            onChanged: (value) {
                              setModalState(() {
                                if (value == true) {
                                  tempSelection.add(entry.key);
                                } else {
                                  tempSelection.remove(entry.key);
                                }
                              });
                            },
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text(
                    'Batal',
                    style: TextStyle(color: AppTheme.textSecondary),
                  ),
                ),
                ElevatedButton(
                  onPressed: () => Navigator.pop(dialogContext, tempSelection),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.accentYellow,
                    foregroundColor: AppTheme.primaryNavy,
                  ),
                  child: const Text('Apply'),
                ),
              ],
            );
          },
        );
      },
    );

    if (!mounted || result == null) return;
    setState(() {
      _syncFields
        ..clear()
        ..addAll(result);
    });
  }

  Widget _buildSyncOutline(String fieldKey, Widget child) {
    final isSynced = widget.issue != null && _syncFields.contains(fieldKey);
    if (!isSynced) return child;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.accentYellow, width: 1.6),
        color: AppTheme.accentYellow.withOpacity(0.06),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: AppTheme.accentYellow.withOpacity(0.18),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: AppTheme.accentYellow),
            ),
            child: const Text(
              'FIELD INI AKAN DISINKRONKAN',
              style: TextStyle(
                color: AppTheme.accentYellow,
                fontSize: 10,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.4,
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}
