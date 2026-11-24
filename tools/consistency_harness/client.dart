// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// A small client for an OpenAI-compatible server, for the --steer and
// --extract modes of tools/consistency_harness.dart.

import 'dart:convert';
import 'dart:io';

import 'filler.dart';

class HarnessClient {
  HarnessClient(this.url);

  final String url;
  final _http = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  late final String model;
  double charsPerToken = 4;

  Future<void> connect() async {
    final response = await (await _http.getUrl(
      Uri.parse('$url/models'),
    )).close();
    final listing =
        jsonDecode(await utf8.decodeStream(response)) as Map<String, dynamic>;
    model = ((listing['data'] as List).first as Map)['id'] as String;
    // Size the chats by this server's own tokenizer where it offers one.
    try {
      final sample = buildTalkTurns(seed: 1, chars: 20000).join('\n');
      final counted = await _post(
        '${url.replaceFirst(RegExp(r'/v1/?$'), '')}/tokenize',
        {'model': model, 'prompt': sample},
      );
      final count = (counted['count'] as num?)?.toInt();
      if (count != null && count > 0) charsPerToken = sample.length / count;
    } catch (_) {
      // No tokenizer route: the 4-characters estimate stands.
    }
  }

  /// One chat request; [body] is everything but the model and `stream`.
  Future<Map<String, dynamic>> chat(Map<String, dynamic> body) => _post(
    '$url/chat/completions',
    {'model': model, 'stream': false, ...body},
  );

  Future<Map<String, dynamic>> _post(String address, Object body) async {
    final request = await _http.postUrl(Uri.parse(address));
    request.headers.contentType = ContentType.json;
    request.add(utf8.encode(jsonEncode(body)));
    final response = await request.close().timeout(const Duration(minutes: 5));
    final text = await utf8.decodeStream(response);
    if (response.statusCode != 200) {
      final flat = text.replaceAll(RegExp(r'\s+'), ' ');
      throw HttpException(
        'HTTP ${response.statusCode}: '
        '${flat.length <= 200 ? flat : flat.substring(0, 200)}',
      );
    }
    return jsonDecode(text) as Map<String, dynamic>;
  }

  void close() => _http.close(force: true);
}

Map _message(Map<String, dynamic> out) =>
    ((out['choices'] as List).first as Map)['message'] as Map;

/// The text of an answer.
String answerText(Map<String, dynamic> out) =>
    _message(out)['content'] as String? ?? '';

/// The arguments of an answer's first tool call, as the JSON text the model
/// wrote; null when it called no tool.
String? answerToolArguments(Map<String, dynamic> out) {
  final calls = _message(out)['tool_calls'];
  if (calls is! List || calls.isEmpty) return null;
  final arguments = ((calls.first as Map)['function'] as Map?)?['arguments'];
  return arguments is String ? arguments : jsonEncode(arguments);
}

/// The first complete `{...}` in [text]: models wrap answers in code fences
/// and sometimes keep writing after them.
Map<String, dynamic>? firstJsonObject(String text) {
  final open = text.indexOf('{');
  if (open < 0) return null;
  var depth = 0;
  var inString = false;
  for (var i = open; i < text.length; i++) {
    final c = text[i];
    if (inString) {
      if (c == r'\') {
        i++;
      } else if (c == '"') {
        inString = false;
      }
    } else if (c == '"') {
      inString = true;
    } else if (c == '{') {
      depth++;
    } else if (c == '}' && --depth == 0) {
      try {
        final decoded = jsonDecode(text.substring(open, i + 1));
        return decoded is Map<String, dynamic> ? decoded : null;
      } catch (_) {
        return null;
      }
    }
  }
  return null;
}

/// Runs [jobs], [width] at a time.
Future<void> runPool(List<Future<void> Function()> jobs, int width) async {
  var next = 0;
  Future<void> worker() async {
    while (next < jobs.length) {
      await jobs[next++]();
    }
  }

  await Future.wait([for (var i = 0; i < width; i++) worker()]);
}

/// Writes [rows] as one JSON object per line and returns the file.
Future<File> saveRows(
  String outDir,
  String name,
  String model,
  List<Map<String, Object?>> rows,
) async {
  final stamp = DateTime.now().toIso8601String().replaceAll(
    RegExp(r'[:.]'),
    '-',
  );
  final file = File(
    '$outDir${Platform.pathSeparator}'
    '$name-${model.replaceAll(RegExp(r'[^\w.-]+'), '_')}-$stamp.jsonl',
  );
  await file.writeAsString('${rows.map(jsonEncode).join('\n')}\n');
  return file;
}
