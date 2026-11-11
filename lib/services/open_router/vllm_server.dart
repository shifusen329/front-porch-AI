// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:front_porch_ai/services/capability/model_capabilities.dart'
    show originEndpointUri;
import 'package:front_porch_ai/services/llm_service.dart';
import 'package:front_porch_ai/services/open_router/open_router_clients.dart';
import 'package:front_porch_ai/services/openai_completions_fallback.dart';
import 'package:front_porch_ai/services/openrouter_native_tools.dart'
    show openRouterApiErrorMessage;
import 'package:front_porch_ai/services/remote_reachability.dart';

/// Whether each OpenAI-compatible server is vLLM, keyed by the base URL the
/// app talks to (`…/v1`). vLLM continues a reply the request has started
/// (`continue_final_message`); other servers treat a trailing assistant
/// message their own way, so a reply is only started for a server whose model
/// list said `owned_by: "vllm"` ([streamVllmReplyStart]).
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

/// A reply that starts with [GenerationParams.replyStart] on a vLLM server. `/tokenize` renders
/// the request's messages exactly as for a normal reply (the server's own
/// template, the reply's opening included), the start is added after it, and
/// `/v1/completions` carries on from there.
///
/// Not `continue_final_message`: for a supplied reply, Gemma 4's template
/// leaves out the empty thought block a normal reply opens with, and the
/// model then looped to the length limit (10 of 10 runs, 2026-11-10).
Stream<String> streamVllmReplyStart({
  required String apiUrl,
  required Map<String, String> headers,
  required String model,
  required GenerationParams params,
  required OpenRouterClients clients,
  http.Client Function()? clientFactory,
}) async* {
  final client = clientFactory?.call() ?? http.Client();
  clients.add(client, params);
  try {
    yield* _replyStart(apiUrl, headers, model, params, client);
  } finally {
    clients.remove(client);
    if (clientFactory == null) client.close();
  }
}

Stream<String> _replyStart(
  String apiUrl,
  Map<String, String> headers,
  String model,
  GenerationParams params,
  http.Client client,
) async* {
  final thinkOn = params.reasoningEnabled && params.reasoningMaxTokens != 0;
  final prompt = [
    ...await _tokenIds(client, apiUrl, headers, {
      'model': model,
      'messages': params.openAiMessages,
      'add_generation_prompt': true,
      'chat_template_kwargs': {'enable_thinking': thinkOn},
    }),
    ...await _tokenIds(client, apiUrl, headers, {
      'model': model,
      'prompt': params.replyStart!,
      'add_special_tokens': false,
    }),
  ];
  final stops = params.stopSequences;
  final response = await postOpenAiCompletions(
    apiUrl: apiUrl,
    headers: headers,
    client: client,
    payload: {
      'model': model,
      'stream': true,
      'prompt': prompt,
      'max_tokens': params.maxLength,
      // The model may end its turn right after the started label, which
      // left the box empty; a few words must come first.
      'min_tokens': 4,
      'temperature': params.temperature,
      'top_p': params.topP,
      // Left out at 0: vLLM with speculative decoding refuses min_p.
      if (params.minP > 0) 'min_p': params.minP,
      'repetition_penalty': params.repeatPenalty,
      if (params.topK > 0) 'top_k': params.topK,
      if (stops != null && stops.isNotEmpty) 'stop': stops.take(4).toList(),
    },
  );
  if (response.statusCode != 200) {
    final body = await response.stream.bytesToString();
    throw Exception(
      'API error: ${openRouterApiErrorMessage(body, response.statusCode)}',
    );
  }
  yield* parseCompletionsSse(response.stream);
}

Future<List<int>> _tokenIds(
  http.Client client,
  String apiUrl,
  Map<String, String> headers,
  Map<String, Object> body,
) async {
  final uri = originEndpointUri(apiUrl, 'tokenize');
  if (uri == null) throw Exception('API error: no server address');
  final response = await client
      .post(
        uri,
        headers: {...headers, 'Content-Type': 'application/json'},
        body: jsonEncode(body),
      )
      .timeout(const Duration(seconds: 30));
  if (response.statusCode != 200) {
    throw Exception(
      'API error: ${openRouterApiErrorMessage(response.body, response.statusCode)}',
    );
  }
  final tokens = (jsonDecode(response.body) as Map)['tokens'] as List;
  return [for (final t in tokens) t as int];
}
