// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// This file is part of Front Porch AI.
//
// Front Porch AI is free software: you can redistribute it and/or modify
// it under the terms of the GNU Affero General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// Front Porch AI is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
// GNU Affero General Public License for more details.
//
// You should have received a copy of the GNU Affero General Public License
// along with Front Porch AI. If not, see <https://www.gnu.org/licenses/>.

import 'dart:convert';

/// The server's own words when a streamed chunk is it refusing the request;
/// null for every other chunk.
///
/// A server can refuse after it has answered 200. vLLM does: a sampler it
/// cannot use with speculative decoding comes back as
/// `data: {"error": {"message": "...", "code": 400}}` and then `[DONE]`.
/// Read as an ordinary chunk that is a reply with no words in it.
String? streamedApiError(Object? chunk) {
  if (chunk is! Map) return null;
  final error = chunk['error'];
  if (error is Map && error['message'] != null) {
    return error['message'].toString();
  }
  return error is String && error.isNotEmpty ? error : null;
}

/// The first choice in the streamed chunk [data], or null when the chunk is
/// malformed or carries none (a usage chunk's `choices` is empty). Throws
/// when the chunk is the server refusing the request ([streamedApiError]),
/// worded as a refusal by status code is.
Object? streamedFirstChoice(String data) {
  final Object? chunk;
  try {
    chunk = jsonDecode(data);
  } on FormatException {
    return null;
  }
  final refused = streamedApiError(chunk);
  if (refused != null) throw Exception('API error: $refused');
  if (chunk is! Map) return null;
  final choices = chunk['choices'];
  return choices is List && choices.isNotEmpty ? choices.first : null;
}
