import 'dart:convert';
import 'package:http/http.dart' as http;

class AiChatService {
  final String baseUrl;

  AiChatService({this.baseUrl = 'https://server.choclatosxquest.web.id/api'});

  Map<String, String> _headers({bool isJson = false}) => {
        if (isJson) 'Content-Type': 'application/json',
        'ngrok-skip-browser-warning': '69420',
      };

  Future<Map<String, dynamic>> getStatus() async {
    final res = await http
        .get(Uri.parse('$baseUrl/ai/status'), headers: _headers())
        .timeout(const Duration(seconds: 8));
    if (res.statusCode != 200) {
      throw Exception('Status error: ${res.statusCode}');
    }
    return json.decode(res.body) as Map<String, dynamic>;
  }

  Future<List<Map<String, dynamic>>> getSessions() async {
    final res = await http
        .get(Uri.parse('$baseUrl/ai/sessions'), headers: _headers())
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      throw Exception('Gagal memuat riwayat chat (${res.statusCode})');
    }
    final List<dynamic> list = json.decode(res.body) as List<dynamic>;
    return list.cast<Map<String, dynamic>>();
  }

  Future<Map<String, dynamic>> createSession({
    String title = 'Percakapan Baru',
    String model = 'hermes3:3b',
  }) async {
    final res = await http
        .post(
          Uri.parse('$baseUrl/ai/sessions'),
          headers: _headers(isJson: true),
          body: json.encode({'title': title, 'model': model}),
        )
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 201 && res.statusCode != 200) {
      throw Exception('Gagal membuat percakapan baru (${res.statusCode})');
    }
    return json.decode(res.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> getSessionDetail(int sessionId) async {
    final res = await http
        .get(Uri.parse('$baseUrl/ai/sessions/$sessionId'), headers: _headers())
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      throw Exception('Gagal membuka percakapan (${res.statusCode})');
    }
    return json.decode(res.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> renameSession(int sessionId, String newTitle) async {
    final res = await http
        .put(
          Uri.parse('$baseUrl/ai/sessions/$sessionId'),
          headers: _headers(isJson: true),
          body: json.encode({'title': newTitle}),
        )
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      throw Exception('Gagal mengubah judul percakapan (${res.statusCode})');
    }
    return json.decode(res.body) as Map<String, dynamic>;
  }

  Future<void> deleteSession(int sessionId) async {
    final res = await http
        .delete(Uri.parse('$baseUrl/ai/sessions/$sessionId'), headers: _headers())
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      throw Exception('Gagal menghapus percakapan (${res.statusCode})');
    }
  }

  Future<Map<String, dynamic>> sendMessage({
    int? sessionId,
    required String message,
    List<Map<String, String>>? history,
    String model = 'hermes3:3b',
  }) async {
    final res = await http
        .post(
          Uri.parse('$baseUrl/ai/chat'),
          headers: _headers(isJson: true),
          body: json.encode({
            'session_id': sessionId,
            'auto_create_session': true,
            'message': message,
            'history': ?history,
            'model': model,
          }),
        )
        .timeout(const Duration(seconds: 180));
    final body = json.decode(res.body) as Map<String, dynamic>;
    if (res.statusCode != 200) {
      throw Exception(body['error'] ?? 'Gagal memproses AI (${res.statusCode})');
    }
    return body;
  }

  Stream<Map<String, dynamic>> sendMessageStream({
    int? sessionId,
    required String message,
    List<Map<String, String>>? history,
    String model = 'hermes3:3b',
  }) async* {
    final client = http.Client();
    try {
      final req = http.Request('POST', Uri.parse('$baseUrl/ai/chat/stream'))
        ..headers.addAll({
          ..._headers(isJson: true),
          'Accept': 'text/event-stream',
        })
        ..body = json.encode({
          'session_id': sessionId,
          'auto_create_session': true,
          'message': message,
          'history': ?history,
          'model': model,
        });

      final streamed = await client.send(req).timeout(const Duration(seconds: 180));
      if (streamed.statusCode != 200) {
        final rawBody = await streamed.stream.bytesToString();
        String msg = 'Gagal memproses AI (${streamed.statusCode})';
        try {
          final errJson = json.decode(rawBody) as Map<String, dynamic>;
          msg = errJson['error']?.toString() ?? msg;
        } catch (_) {}
        throw Exception(msg);
      }

      final ctype = streamed.headers['content-type'] ?? '';
      if (!ctype.contains('text/event-stream')) {
        final rawBody = await streamed.stream.bytesToString();
        yield {'type': 'done', 'data': json.decode(rawBody) as Map<String, dynamic>};
        return;
      }

      await for (final line in streamed.stream.transform(utf8.decoder).transform(const LineSplitter())) {
        if (!line.startsWith('data:')) continue;
        final payload = line.substring(5).trim();
        if (payload.isEmpty) continue;
        try {
          final decoded = json.decode(payload) as Map<String, dynamic>;
          yield decoded;
        } catch (_) {}
      }
    } finally {
      client.close();
    }
  }

  Future<List<Map<String, dynamic>>> getMemories() async {
    final res = await http
        .get(Uri.parse('$baseUrl/ai/memories'), headers: _headers())
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) return [];
    final List<dynamic> list = json.decode(res.body) as List<dynamic>;
    return list.cast<Map<String, dynamic>>();
  }

  Future<void> saveMemory({
    String? memoryKey,
    String topic = 'umum',
    required String content,
  }) async {
    final res = await http
        .post(
          Uri.parse('$baseUrl/ai/memories'),
          headers: _headers(isJson: true),
          body: json.encode({
            if (memoryKey != null && memoryKey.isNotEmpty) 'memory_key': memoryKey,
            'topic': topic,
            'content': content,
          }),
        )
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 201 && res.statusCode != 200) {
      throw Exception('Gagal menyimpan memori');
    }
  }

  Future<void> deleteMemory(int id) async {
    await http
        .delete(Uri.parse('$baseUrl/ai/memories/$id'), headers: _headers())
        .timeout(const Duration(seconds: 10));
  }
}
