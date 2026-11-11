// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:front_porch_ai/services/remote_reachability.dart';

/// Whether each OpenAI-compatible server is vLLM, keyed by the base URL the
/// app talks to (`…/v1`). vLLM continues a reply the request has started
/// (`continue_final_message`); other servers treat a trailing assistant
/// message their own way, so a reply is only started for a server whose model
/// list said `owned_by: "vllm"`.
final Map<String, bool> _vllmServers = {};

String _key(String apiUrl) {
  final u = apiUrl.trim();
  return u.endsWith('/') ? u.substring(0, u.length - 1) : u;
}

/// Notes what a model list's [entries] say about [apiUrl].
void rememberServerKind(String apiUrl, Iterable<dynamic> entries) {
  final owner = entries
      .whereType<Map>()
      .map((m) => m['owned_by'])
      .whereType<String>()
      .firstOrNull;
  _vllmServers[_key(apiUrl)] = owner == 'vllm';
}

/// True when [apiUrl] is a vLLM server. Its model list is asked once per
/// session; a server that does not answer counts as not vLLM this time and
/// is asked again next time.
Future<bool> isVllmServer(
  String apiUrl,
  String apiKey, {
  http.Client Function()? clientFactory,
}) async {
  final known = _vllmServers[_key(apiUrl)];
  if (known != null) return known;
  if (_key(apiUrl).isEmpty) return false;
  final client = clientFactory?.call() ?? http.Client();
  try {
    final response = await client
        .get(
          Uri.parse('${_key(apiUrl)}/models'),
          headers: remoteAuthHeaders(apiKey),
        )
        .timeout(const Duration(seconds: 5));
    if (response.statusCode != 200) return false;
    final body = jsonDecode(response.body);
    final data = body is Map ? body['data'] : null;
    rememberServerKind(apiUrl, data is List ? data : const []);
    return _vllmServers[_key(apiUrl)]!;
  } catch (e) {
    debugPrint('[vLLM check] $apiUrl did not answer its model list: $e');
    return false;
  } finally {
    if (clientFactory == null) client.close();
  }
}
