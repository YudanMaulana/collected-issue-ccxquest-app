import 'dart:convert';
import 'package:intl/intl.dart';

class Issue {
  static const String noNeedEvidenValue = 'NO_NEED_EVIDEN';
  static const String syncFieldDivisi = 'divisi';
  static const String syncFieldArea = 'area';
  static const String syncFieldKategori = 'kategori';
  static const String syncFieldDeviceOrPart = 'device_or_part';
  static const String syncFieldIssue = 'issue';
  static const String syncFieldTagIssue = 'tag_issue';
  static const String syncFieldTagDetail = 'tag_detail';
  static const String syncFieldPenanganan = 'penanganan';
  static const String syncFieldPenyebab = 'penyebab';
  static const String syncFieldEviden = 'evide';
  static const String syncFieldPriority = 'priority';

  final int? id;
  final DateTime tgl;
  final String divisi;
  final String area;
  final String kategori;
  final String issue;
  final String penanganan;
  final String status; // 'pending', 'monitoring', or 'solved'
  final int perulanganMasalah;
  final String penyebab;
  final String? evide; // URL or local path
  final String tagIssue; // Manual tag selection, or auto-calculated fallback
  final String kodeIssue; // Unique tracking code
  final String tagDetail; // Detail Tag Issue
  final String priority;
  final String? dokumentasi;
  final String deviceOrPart;
  final String deviceType; // 'Device' or 'Part'
  final String penyebabMode; // 'new' or 'sync'

  Issue({
    this.id,
    required this.tgl,
    String? divisi,
    required this.area,
    required this.kategori,
    required this.issue,
    required this.penanganan,
    required this.status,
    required this.perulanganMasalah,
    required this.penyebab,
    this.evide,
    String? tagIssue,
    String? kodeIssue,
    String? tagDetail,
    String? priority,
    this.dokumentasi,
    String? deviceOrPart,
    String? deviceType,
    String? penyebabMode,
  }) : this.divisi = (divisi == null || divisi.trim().isEmpty) ? 'Chocolatos X-Quest' : divisi.trim(),
       this.tagIssue = tagIssue ?? calculateTag(issue),
       this.kodeIssue = kodeIssue ?? '',
       this.tagDetail = tagDetail ?? '',
       this.priority = priority ?? '',
       this.deviceOrPart = deviceOrPart ?? '',
       this.deviceType = deviceType ?? '',
       this.penyebabMode = (penyebabMode == null || penyebabMode.trim().isEmpty) ? 'new' : penyebabMode.trim();

  static bool isNoNeedToken(String? val) {
    final normalized = val?.trim().toUpperCase().replaceAll(' ', '_');
    return normalized == noNeedEvidenValue ||
        normalized == 'NO_NEED_EVIDENCE' ||
        normalized == 'NONE';
  }

  static List<String> parseEvidenceList(String? raw) {
    final s = raw?.trim() ?? '';
    if (s.isEmpty || s.toLowerCase() == 'null') return [];
    if (s.startsWith('[')) {
      try {
        final decoded = json.decode(s);
        if (decoded is List) {
          return decoded
              .map((e) => e?.toString().trim() ?? '')
              .where((e) => e.isNotEmpty && e.toLowerCase() != 'null')
              .toList();
        }
      } catch (_) {}
    }
    return [s];
  }

  static String? serializeEvidenceList(List<String> items) {
    final deduped = <String>[];
    final seen = <String>{};
    for (final raw in items) {
      final clean = raw.trim();
      if (clean.isEmpty || clean.toLowerCase() == 'null' || !seen.add(clean)) continue;
      deduped.add(clean);
    }
    final media = deduped.where((e) => !isNoNeedToken(e)).toList();
    if (media.isNotEmpty) {
      return media.length == 1 ? media.first : json.encode(media);
    }
    if (deduped.any(isNoNeedToken)) {
      return noNeedEvidenValue;
    }
    return null;
  }

  List<String> get evidenceList => parseEvidenceList(evide);

  List<String> get remoteEvidenceUrls => evidenceList
      .where((e) => e.startsWith('http://') || e.startsWith('https://'))
      .toList();

  List<String> get uploadableLocalEvidencePaths => evidenceList
      .where((e) => !isNoNeedToken(e) && !e.startsWith('http://') && !e.startsWith('https://'))
      .toList();

  bool get isNoNeedEviden {
    final list = evidenceList;
    return list.isNotEmpty && list.every(isNoNeedToken);
  }

  bool get hasEvidence => evidenceList.isNotEmpty;

  bool get needsEvidence => !isNoNeedEviden;

  bool get hasUploadableLocalEvidence => uploadableLocalEvidencePaths.isNotEmpty;

  // Dynamic regex tagging algorithm translated from the user's Excel formula
  static String calculateTag(String issueDesc) {
    if (issueDesc.isEmpty) return 'Lain-lain';
    final desc = issueDesc.toLowerCase();

    // 1. Koneksi Jaringan
    if (RegExp(r'wifi|internet|\bip\b|connect|koneksi|\blan\b|\bwol\b|delay|web|\bcctv\b|lokal|unregist|guide\s+app|sinkron').hasMatch(desc)) {
      return "Koneksi Jaringan";
    }
    // 2. Asset Display
    if (RegExp(r'videotron|led|monitor|\btv\b|sinkron|tampil|layar|blank|mirror|hologram').hasMatch(desc)) {
      return "Asset Display";
    }
    // 3. Bug Konten
    if (RegExp(r'konten|audio|sound|\bdata\b|score|skor|dengung|gambar|\bvideo\b|admin\s+app|guide\s+app|\bbug\b').hasMatch(desc)) {
      return "Bug Konten";
    }
    // 4. Lampu Penerangan
    if (RegExp(r'lampu|strap|laser|astronot').hasMatch(desc)) {
      return "Lampu Penerangan";
    }
    // 5. Sensor Input
    if (RegExp(r'scan|sensory|checkin|scanner|tap|band|tombol|sensor').hasMatch(desc)) {
      return "Sensor Input";
    }
    // 6. Software Aplikasi
    if (RegExp(r'auto\s+on|auto\s+run|hang|startup|bios|firmware|freeze|windows').hasMatch(desc)) {
      return "Software Aplikasi";
    }
    // 7. Mekanik Efek
    if (RegExp(r'maju|air|asap|gondola|train|lift|getaran|stuck|mundur|pengerjaan|pengunci|kipas|tirai').hasMatch(desc)) {
      return "Mekanik Efek";
    }
    // 8. Kerusakan Fasilitas
    if (RegExp(r'bingkai|copot|pintu|seatbelt|lepas|dinding|bocor|defect|deffect|longgar|bawah|atas|retak|akrilik|tangga|handle|toilet').hasMatch(desc)) {
      return "Kerusakan Fasilitas";
    }
    // 9. Listrik AC
    if (RegExp(r'ac|power|kabel|listrik|ups|panel|daya|psu').hasMatch(desc)) {
      return "Listrik AC";
    }

    return "Lain-lain";
  }

  // Check if dates are consecutive days
  static bool isConsecutiveDay(DateTime day1, DateTime day2) {
    final d1 = DateTime(day1.year, day1.month, day1.day);
    final d2 = DateTime(day2.year, day2.month, day2.day);
    return d2.difference(d1).inDays == 1;
  }

  // Parse TGL string to DateTime
  static DateTime parseTgl(String tglStr) {
    try {
      final cleaned = tglStr.replaceAll(RegExp(r'\s+'), ' ').trim();
      return DateFormat('EEEE, dd MMMM yyyy').parse(cleaned);
    } catch (e) {
      try {
        final cleaned = tglStr.replaceAll(RegExp(r'\s+'), ' ').trim();
        return DateFormat('EEEE, d MMMM yyyy').parse(cleaned);
      } catch (_) {
        try {
          return DateTime.parse(tglStr);
        } catch (_) {
          return DateTime.now();
        }
      }
    }
  }

  // Format DateTime to TGL string
  String get tglFormatted {
    return DateFormat('EEEE, dd MMMM yyyy').format(tgl.toLocal());
  }

  Issue copyWith({
    int? id,
    DateTime? tgl,
    String? divisi,
    String? area,
    String? kategori,
    String? issue,
    String? penanganan,
    String? status,
    int? perulanganMasalah,
    String? penyebab,
    String? evide,
    String? tagIssue,
    String? kodeIssue,
    String? tagDetail,
    String? priority,
    String? dokumentasi,
    String? deviceOrPart,
    String? deviceType,
    String? penyebabMode,
  }) {
    return Issue(
      id: id ?? this.id,
      tgl: tgl ?? this.tgl,
      divisi: divisi ?? this.divisi,
      area: area ?? this.area,
      kategori: kategori ?? this.kategori,
      issue: issue ?? this.issue,
      penanganan: penanganan ?? this.penanganan,
      status: status ?? this.status,
      perulanganMasalah: perulanganMasalah ?? this.perulanganMasalah,
      penyebab: penyebab ?? this.penyebab,
      evide: evide ?? this.evide,
      tagIssue: tagIssue ?? this.tagIssue,
      kodeIssue: kodeIssue ?? this.kodeIssue,
      tagDetail: tagDetail ?? this.tagDetail,
      priority: priority ?? this.priority,
      dokumentasi: dokumentasi ?? this.dokumentasi,
      deviceOrPart: deviceOrPart ?? this.deviceOrPart,
      deviceType: deviceType ?? this.deviceType,
      penyebabMode: penyebabMode ?? this.penyebabMode,
    );
  }

  List<String> get missingFields {
    final missing = <String>[];
    if (tagDetail.trim().isEmpty) missing.add('Tag Detail');
    if (needsEvidence && !hasEvidence) {
      missing.add('Eviden');
    }
    if (penyebab.trim().isEmpty) missing.add('Penyebab');
    if (penanganan.trim().isEmpty) missing.add('Penanganan');
    // Periode 2 (Mulai 10 Nov 2026): Wajib Priority
    final dateStr = '${tgl.year.toString().padLeft(4, '0')}-${tgl.month.toString().padLeft(2, '0')}-${tgl.day.toString().padLeft(2, '0')}';
    if (dateStr.compareTo('2026-11-10') >= 0 && priority.trim().isEmpty) {
      missing.add('Priority');
    }
    return missing;
  }

  Issue copySyncFieldsFrom(Issue source, Set<String> syncFields) {
    return copyWith(
      divisi: syncFields.contains(syncFieldDivisi) ? source.divisi : divisi,
      area: syncFields.contains(syncFieldArea) ? source.area : area,
      kategori: syncFields.contains(syncFieldKategori) ? source.kategori : kategori,
      deviceOrPart: syncFields.contains(syncFieldDeviceOrPart) ? source.deviceOrPart : deviceOrPart,
      deviceType: syncFields.contains(syncFieldDeviceOrPart) ? source.deviceType : deviceType,
      issue: syncFields.contains(syncFieldIssue) ? source.issue : issue,
      tagIssue: syncFields.contains(syncFieldTagIssue) ? source.tagIssue : tagIssue,
      tagDetail: syncFields.contains(syncFieldTagDetail) ? source.tagDetail : tagDetail,
      penanganan: syncFields.contains(syncFieldPenanganan) ? source.penanganan : penanganan,
      penyebab: syncFields.contains(syncFieldPenyebab) ? source.penyebab : penyebab,
      evide: syncFields.contains(syncFieldEviden) ? source.evide : evide,
      priority: syncFields.contains(syncFieldPriority) ? source.priority : priority,
    );
  }

  Map<String, dynamic> buildSyncUpdateMap(Set<String> syncFields) {
    final data = <String, dynamic>{};
    if (syncFields.contains(syncFieldDivisi)) data['divisi'] = divisi;
    if (syncFields.contains(syncFieldArea)) data['area'] = area;
    if (syncFields.contains(syncFieldKategori)) data['kategori'] = kategori;
    if (syncFields.contains(syncFieldDeviceOrPart)) {
      data['device_or_part'] = deviceOrPart;
      data['device_type'] = deviceType;
    }
    if (syncFields.contains(syncFieldIssue)) data['issue'] = issue;
    if (syncFields.contains(syncFieldTagIssue)) data['tag_issue'] = tagIssue;
    if (syncFields.contains(syncFieldTagDetail)) data['tag_detail'] = tagDetail;
    if (syncFields.contains(syncFieldPenanganan)) data['penanganan'] = penanganan;
    if (syncFields.contains(syncFieldPenyebab)) data['penyebab'] = penyebab;
    if (syncFields.contains(syncFieldEviden)) data['evide'] = evide;
    if (syncFields.contains(syncFieldPriority)) data['priority'] = priority;
    return data;
  }

  bool get isIncomplete => missingFields.isNotEmpty;

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'tgl': tgl.toIso8601String(),
      'divisi': divisi,
      'area': area,
      'kategori': kategori,
      'issue': issue,
      'penanganan': penanganan,
      'status': status,
      'perulangan_masalah': perulanganMasalah,
      'penyebab': penyebab,
      'evide': evide,
      'tag_issue': tagIssue,
      'kode_issue': kodeIssue,
      'tag_detail': tagDetail,
      'priority': priority,
      'device_or_part': deviceOrPart,
      'device_type': deviceType,
      'penyebab_mode': penyebabMode,
      if (dokumentasi != null) 'dokumentasi': dokumentasi,
    };
  }

  factory Issue.fromMap(Map<String, dynamic> map) {
    final issueText = (map['issue'] ?? map['ISSUE/KENDALA'] ?? map['ISSUE\/KENDALA'] ?? '') as String;

    // Parse perulangan_masalah with legacy fallback to lama_perbaikan and LAMA PERBAIKAN
    final rawPerulangan = map['perulangan_masalah'] ?? map['lama_perbaikan'] ?? map['LAMA PERBAIKAN'] ?? 1;
    final int parsedPerulangan = rawPerulangan is int
        ? rawPerulangan
        : int.tryParse(rawPerulangan.toString().replaceAll(RegExp(r'\D'), '')) ?? 1;

    return Issue(
      id: map['id'] as int?,
      tgl: map['tgl'] != null ? DateTime.parse(map['tgl'] as String) : DateTime.now(),
      divisi: (map['divisi'] ?? 'Chocolatos X-Quest') as String?,
      area: (map['area'] ?? map['AREA'] ?? '') as String,
      kategori: (map['kategori'] ?? map['KATEGORI'] ?? '') as String,
      issue: issueText,
      penanganan: (map['penanganan'] ?? map['PENANGANAN VENDOR'] ?? '') as String,
      status: (map['status'] ?? map['STATUS PERBAIKAN'] ?? 'pending') as String,
      perulanganMasalah: parsedPerulangan,
      penyebab: (map['penyebab'] ?? map['PENYEBAB'] ?? '') as String,
      evide: (map['evide'] ?? map['EVIDE'] ?? map['eviden']) as String?,
      tagIssue: (map['tag_issue'] ?? map['TAG ISSUE'] ?? map['TAG\u0020ISSUE']) as String?,
      kodeIssue: (map['kode_issue'] ?? map['KODE ISSUE'] ?? map['kode_kendala'] ?? '') as String,
      tagDetail: (map['tag_detail'] ?? map['TAG DETAIL'] ?? map['tag_detail_issue'] ?? map['detail_tag_issue'] ?? '') as String,
      priority: (map['priority'] ?? map['PRIORITY'] ?? '') as String,
      dokumentasi: (map['dokumentasi'] ?? map['DOKUMENTASI']) as String?,
      deviceOrPart: (map['device_or_part'] ?? '') as String?,
      deviceType: (map['device_type'] ?? '') as String?,
      penyebabMode: (map['penyebab_mode'] ?? 'new') as String?,
    );
  }
}
