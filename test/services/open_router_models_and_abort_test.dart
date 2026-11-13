// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// Two transport guards for OpenRouterService, both against a real loopback
// server (same pattern as open_router_tools_test.dart):
//
// 1. /models answering with a PLAIN STRING list — the shape the parser's
//    `m is String` branch exists for — must produce models, not an empty
//    picker. Reading `m['pricing']` on a String threw and aborted the loop.
// 2. abortGeneration() (Cancel / cancelRealismEval) must reach EVERY call in
//    flight. This service is one shared instance and the app overlaps calls on
//    it (staggered realism judges, post-gen needs + reply-facts), so a single
//    "active client" slot meant the first call to finish disarmed Cancel for
//    all the others, which then streamed on (and kept billing).

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:front_porch_ai/services/llm_service.dart';
import 'package:front_porch_ai/services/open_router_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // The test binding stubs HttpClient — clear it so loopback is reachable.
  setUpAll(() => HttpOverrides.global = null);

  test('a plain-string /models list still fills the picker', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      req.response.headers.contentType = ContentType.json;
      // The LM-Studio-ish shape: names only, no pricing, no maps at all.
      req.response.write(
        jsonEncode({
          'models': ['llama-3', 'qwen3'],
        }),
      );
      await req.response.close();
    });
    addTearDown(() => server.close(force: true));

    final service = OpenRouterService(
      apiUrl: 'http://127.0.0.1:${server.port}/v1',
      modelName: 'llama-3', // local URL → no API key required
    );

    final models = await service.fetchAvailableModels();
    expect(models.map((m) => m.id), ['llama-3', 'qwen3']);
    expect(models.first.name, 'llama-3');
    expect(models.first.promptCostPerMillion, isNull);
  });

  test('abortGeneration cancels a stream that another call outlived', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var seen = 0;
    server.listen((req) async {
      await req.drain<void>();
      req.response.headers.contentType = ContentType('text', 'event-stream');
      seen++;
      if (seen == 1) {
        // The long call: headers only, then silence until the client is torn
        // down (a reasoning model that has not emitted a first token yet).
        req.response.write(': open\n\n');
        await req.response.flush();
        return; // deliberately never closed
      }
      // The short call: one chunk and done, so its teardown runs first.
      req.response.write(
        'data: ${jsonEncode({
          'choices': [
            {
              'delta': {'content': 'hi'},
            },
          ],
        })}\n\n',
      );
      req.response.write('data: [DONE]\n\n');
      await req.response.close();
    });
    addTearDown(() => server.close(force: true));

    final service = OpenRouterService(
      apiUrl: 'http://127.0.0.1:${server.port}/v1',
      modelName: 'test-model',
    );
    const params = GenerationParams(
      prompt: 'judge this turn',
      maxLength: 64,
      temperature: 0.1,
      reasoningEnabled: false,
    );

    final longCallDone = Completer<void>();
    final sub = service
        .generateStream(params)
        .listen(
          (_) {},
          onError: (_) {
            if (!longCallDone.isCompleted) longCallDone.complete();
          },
          onDone: () {
            if (!longCallDone.isCompleted) longCallDone.complete();
          },
        );
    addTearDown(sub.cancel);

    // Let the long call reach the server and register itself.
    while (seen < 1) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    // A second, overlapping call that finishes normally.
    expect(await service.generateStream(params).join(), 'hi');

    service.abortGeneration();

    await longCallDone.future.timeout(
      const Duration(seconds: 5),
      onTimeout: () => fail(
        'Cancel did not reach the in-flight call — it was disarmed by the '
        'overlapping call that finished first',
      ),
    );
  });

  // vLLM with speculative decoding refuses Min P this way: status 200, the
  // refusal as the stream's only chunk, then [DONE]. The bytes are that
  // server's own. Read as a chunk with no words, it was an empty reply.
  test('a refusal sent inside the stream is an error, not an empty '
      'reply', () async {
    const refusal =
        'The min_p and logit_bias sampling parameters are not yet supported '
        'with speculative decoding.';
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      await req.drain<void>();
      req.response.headers.contentType = ContentType('text', 'event-stream');
      req.response.write(
        'data: {"error": {"message": "$refusal", '
        '"type": "BadRequestError", "param": null, "code": 400}}\n\n',
      );
      req.response.write('data: [DONE]\n\n');
      await req.response.close();
    });
    addTearDown(() => server.close(force: true));

    final service = OpenRouterService(
      apiUrl: 'http://127.0.0.1:${server.port}/v1',
      modelName: 'test-model',
    );
    await expectLater(
      service
          .generateStream(
            const GenerationParams(prompt: 'Mira: hello', minP: 0.1),
          )
          .toList(),
      throwsA(
        isA<Exception>().having((e) => '$e', 'message', contains(refusal)),
      ),
    );
  });

  test('a chunk with no choices or that cannot be read is still '
      'skipped', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      await req.drain<void>();
      req.response.headers.contentType = ContentType('text', 'event-stream');
      req.response.write('data: {"choices": [], "usage": {"total": 3}}\n\n');
      req.response.write('data: {not json\n\n');
      req.response.write(
        'data: ${jsonEncode({
          'choices': [
            {
              'delta': {'content': 'hi'},
            },
          ],
        })}\n\n',
      );
      req.response.write('data: [DONE]\n\n');
      await req.response.close();
    });
    addTearDown(() => server.close(force: true));

    final service = OpenRouterService(
      apiUrl: 'http://127.0.0.1:${server.port}/v1',
      modelName: 'test-model',
    );
    expect(
      await service
          .generateStream(const GenerationParams(prompt: 'Mira: hello'))
          .toList(),
      ['hi'],
    );
  });
}
