import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/coach.dart';
import '../models/program.dart';
import '../models/routine.dart';
import 'api_client.dart';

final coachRepositoryProvider = Provider((ref) => CoachRepository(ref.read(dioProvider)));

class CoachRepository {
  final Dio _dio;
  CoachRepository(this._dio);

  // The AI can take a while to think; allow it more than the default timeout.
  static final _slow = Options(receiveTimeout: const Duration(seconds: 100));

  void _guardVoidResponse(Response<dynamic> response) {
    final data = response.data;
    if (data is String && data.trim().isNotEmpty) {
      expectJsonMap(data, requestOptions: response.requestOptions);
    }
  }

  Future<CoachStatus> getStatus() async {
    final response = await _dio.get('/coach/status');
    final map = expectJsonMap(response.data, requestOptions: response.requestOptions);
    return CoachStatus.fromJson(map);
  }

  /// Only accepted by the server when sent from its own PC in direct local mode.
  Future<CoachStatus> saveKey(String key) async {
    final response = await _dio.put('/coach/key', data: {'key': key}, options: _slow);
    final map = expectJsonMap(response.data, requestOptions: response.requestOptions);
    return CoachStatus.fromJson(map);
  }

  /// Saved chats, most recently used first.
  Future<List<CoachConversation>> getConversations() async {
    final response = await _dio.get('/coach/conversations');
    final list = expectJsonList(response.data, requestOptions: response.requestOptions);
    return list
        .whereType<Map>()
        .map((e) => CoachConversation.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  /// Searches saved chats with optional query & pagination (`GET /api/coach/conversations?q=...`).
  /// Delegates to [getConversations] for the default unfiltered first page so test subclasses
  /// overriding [getConversations] keep working seamlessly.
  Future<List<CoachConversation>> searchConversations({
    String? query,
    int page = 0,
    int size = 30,
  }) async {
    final trimmedQuery = query?.trim();
    final hasParams = (trimmedQuery != null && trimmedQuery.isNotEmpty) || page != 0 || size != 30;
    if (!hasParams) {
      return getConversations();
    }
    final response = await _dio.get(
      '/coach/conversations',
      queryParameters: {
        if (trimmedQuery != null && trimmedQuery.isNotEmpty) 'q': trimmedQuery,
        'page': page,
        'size': size,
      },
    );
    final list = expectJsonList(response.data, requestOptions: response.requestOptions);
    return list
        .whereType<Map>()
        .map((e) => CoachConversation.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  /// Renames one saved conversation (`PATCH /api/coach/conversations/{id}`).
  Future<CoachConversation> renameConversation(int id, String title) async {
    final response = await _dio.patch(
      '/coach/conversations/$id',
      data: {'title': title.trim()},
    );
    final map = expectJsonMap(response.data, requestOptions: response.requestOptions);
    return CoachConversation.fromJson(map);
  }

  /// Messages of one chat; without an id, of the most recent one.
  Future<List<CoachMessage>> getMessages({int? conversationId}) async {
    final response = await _dio.get(
      '/coach/messages',
      queryParameters: conversationId == null ? null : {'conversationId': conversationId},
    );
    final list = expectJsonList(response.data, requestOptions: response.requestOptions);
    return list
        .whereType<Map>()
        .map((e) => CoachMessage.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  /// Without a conversationId the server starts a new chat; the answer says which one.
  Future<CoachMessage> ask(String content, {int? conversationId}) async {
    final response = await _dio.post(
      '/coach/messages',
      data: {
        'content': content,
        if (conversationId != null) 'conversationId': conversationId,
      },
      options: _slow,
    );
    final map = expectJsonMap(response.data, requestOptions: response.requestOptions);
    return CoachMessage.fromJson(map);
  }

  /// Real-time SSE streaming via `POST /api/coach/messages/stream` emitting
  /// `meta`, `delta`, `done`, and `error` frames.
  ///
  /// Gracefully falls back to non-streaming `POST /api/coach/messages` on Web or
  /// if stream negotiation fails before any token arrives (excluding user cancel,
  /// captive-portal HTML, or explicit 4xx/429 responses).
  Stream<CoachStreamEvent> streamAsk(
    String content, {
    int? conversationId,
    CancelToken? cancelToken,
  }) async* {
    if (kIsWeb) {
      final msg = await ask(content, conversationId: conversationId);
      if (cancelToken?.isCancelled ?? false) return;
      yield CoachStreamEvent(type: CoachStreamEventType.done, message: msg);
      return;
    }

    var emittedPayload = false;
    try {
      final response = await _dio.post<ResponseBody>(
        '/coach/messages/stream',
        cancelToken: cancelToken,
        data: {
          'content': content,
          if (conversationId != null) 'conversationId': conversationId,
        },
        options: Options(
          responseType: ResponseType.stream,
          receiveTimeout: const Duration(seconds: 120),
          headers: const {
            'Accept': 'text/event-stream',
            'Cache-Control': 'no-cache',
          },
        ),
      );

      final contentType =
          (response.headers.value(Headers.contentTypeHeader) ?? '').toLowerCase();
      if (contentType.contains('text/html')) {
        expectJsonMap('<html></html>', requestOptions: response.requestOptions);
      }

      final body = response.data;
      if (body == null) {
        final msg = await ask(content, conversationId: conversationId);
        if (cancelToken?.isCancelled ?? false) return;
        yield CoachStreamEvent(type: CoachStreamEventType.done, message: msg);
        return;
      }

      if (contentType.contains('application/json')) {
        final rawJson = await utf8.decoder.bind(body.stream).join();
        if (cancelToken?.isCancelled ?? false) return;
        final map = expectJsonMap(rawJson, requestOptions: response.requestOptions);
        yield CoachStreamEvent(
          type: CoachStreamEventType.done,
          message: CoachMessage.fromJson(map),
        );
        return;
      }

      var lineBuffer = '';
      var currentEvent = '';
      final dataLines = <String>[];
      var checkedFirstChunk = false;

      CoachStreamEvent? flushFrame() {
        if (dataLines.isEmpty) {
          currentEvent = '';
          return null;
        }
        final rawData = dataLines.join('\n');
        final evName = currentEvent;
        currentEvent = '';
        dataLines.clear();
        return CoachStreamEvent.parseSseFrame(evName, rawData);
      }

      await for (final chunk in utf8.decoder.bind(body.stream)) {
        if (cancelToken?.isCancelled ?? false) {
          break;
        }
        if (!checkedFirstChunk && chunk.trim().isNotEmpty) {
          checkedFirstChunk = true;
          final leading = chunk.trimLeft().toLowerCase();
          if (leading.startsWith('<!doctype html') || leading.startsWith('<html')) {
            expectJsonMap(chunk, requestOptions: response.requestOptions);
          }
        }
        lineBuffer += chunk;
        while (true) {
          final nl = lineBuffer.indexOf('\n');
          if (nl < 0) break;
          var line = lineBuffer.substring(0, nl);
          lineBuffer = lineBuffer.substring(nl + 1);
          if (line.endsWith('\r')) {
            line = line.substring(0, line.length - 1);
          }

          if (line.isEmpty) {
            final ev = flushFrame();
            if (ev != null) {
              emittedPayload = true;
              yield ev;
            }
          } else if (line.startsWith(':')) {
            continue;
          } else if (line.startsWith('event:')) {
            currentEvent = line.substring(6).trim();
          } else if (line.startsWith('data:')) {
            var payload = line.substring(5);
            if (payload.startsWith(' ')) payload = payload.substring(1);
            dataLines.add(payload);
          }
        }
      }

      if (lineBuffer.isNotEmpty) {
        final tail = lineBuffer.endsWith('\r')
            ? lineBuffer.substring(0, lineBuffer.length - 1)
            : lineBuffer;
        if (tail.startsWith('data:')) {
          var payload = tail.substring(5);
          if (payload.startsWith(' ')) payload = payload.substring(1);
          dataLines.add(payload);
        }
      }
      final trailing = flushFrame();
      if (trailing != null) {
        emittedPayload = true;
        yield trailing;
      }
    } on DioException catch (e) {
      final status = e.response?.statusCode ?? 0;
      final isCaptive = e.message == captivePortalErrorMessage;
      final isClientOrRateLimit = status >= 400 && status < 500;
      if (emittedPayload ||
          e.type == DioExceptionType.cancel ||
          (cancelToken?.isCancelled ?? false) ||
          isCaptive ||
          isClientOrRateLimit) {
        rethrow;
      }
      final msg = await ask(content, conversationId: conversationId);
      if (cancelToken?.isCancelled ?? false) return;
      yield CoachStreamEvent(type: CoachStreamEventType.done, message: msg);
    } catch (_) {
      if (emittedPayload || (cancelToken?.isCancelled ?? false)) {
        rethrow;
      }
      final msg = await ask(content, conversationId: conversationId);
      if (cancelToken?.isCancelled ?? false) return;
      yield CoachStreamEvent(type: CoachStreamEventType.done, message: msg);
    }
  }

  Future<void> deleteConversation(int id) async {
    final response = await _dio.delete('/coach/conversations/$id');
    _guardVoidResponse(response);
  }

  /// Clears every saved conversation for the authenticated user (`DELETE /api/coach/messages`).
  Future<void> clearConversations() async {
    final response = await _dio.delete('/coach/messages');
    _guardVoidResponse(response);
  }

  Future<Routine> generateRoutine(String goal) async {
    final response = await _dio.post('/coach/routine', data: {'goal': goal}, options: _slow);
    final map = expectJsonMap(response.data, requestOptions: response.requestOptions);
    return Routine.fromJson(map);
  }

  /// Generates a periodized mesocycle via `POST /api/coach/mesocycle`.
  Future<TrainingProgram> generateMesocycle({
    String? goal,
    int? durationWeeks,
    int? daysPerWeek,
    bool includeDeloadWeek = true,
    String? name,
    String? notes,
  }) async {
    final payload = <String, dynamic>{
      if (goal != null && goal.trim().isNotEmpty) 'goal': goal.trim().toUpperCase(),
      if (durationWeeks != null) 'durationWeeks': durationWeeks.clamp(4, 12),
      if (daysPerWeek != null) 'daysPerWeek': daysPerWeek.clamp(3, 6),
      'includeDeloadWeek': includeDeloadWeek,
      if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
      if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
    };
    final response = await _dio.post('/coach/mesocycle', data: payload, options: _slow);
    final map = expectJsonMap(response.data, requestOptions: response.requestOptions);
    return TrainingProgram.fromJson(map);
  }

  Future<({String reply, String source, String? suggestedAction})> spotterChat({
    required String question,
    required String exerciseName,
    required String profile,
    int? reps,
    int? formScore,
    double? primaryAngle,
    double? secondaryAngle,
    double? minAngleReached,
    double? currentVelocity,
    double? avgVelocity,
    double? velocityLossPct,
    int? estimatedRir,
    List<String> recentIssues = const [],
    List<String> recentExchanges = const [],
    CancelToken? cancelToken,
    Duration receiveTimeout = const Duration(milliseconds: 4500),
  }) =>
      spotterChatWithContext(
        question: question,
        exerciseName: exerciseName,
        profile: profile,
        reps: reps,
        formScore: formScore,
        primaryAngle: primaryAngle,
        secondaryAngle: secondaryAngle,
        minAngleReached: minAngleReached,
        currentVelocity: currentVelocity,
        avgVelocity: avgVelocity,
        velocityLossPct: velocityLossPct,
        estimatedRir: estimatedRir,
        recentIssues: recentIssues,
        recentExchanges: recentExchanges,
        cancelToken: cancelToken,
        receiveTimeout: receiveTimeout,
      );

  /// Extended Spotter chat with full Wave 9B context (`weight` & `exerciseCues`)
  /// while keeping [spotterChat]'s exact override signature backwards-compatible.
  Future<({String reply, String source, String? suggestedAction})> spotterChatWithContext({
    required String question,
    required String exerciseName,
    required String profile,
    int? reps,
    int? formScore,
    double? primaryAngle,
    double? secondaryAngle,
    double? minAngleReached,
    double? currentVelocity,
    double? avgVelocity,
    double? velocityLossPct,
    int? estimatedRir,
    double? weight,
    List<String> exerciseCues = const [],
    List<String> recentIssues = const [],
    List<String> recentExchanges = const [],
    CancelToken? cancelToken,
    Duration receiveTimeout = const Duration(milliseconds: 4500),
  }) async {
    final response = await _dio.post(
      '/coach/spotter-chat',
      cancelToken: cancelToken,
      data: {
        'question': question,
        'exerciseName': exerciseName,
        'profile': profile,
        if (reps != null) 'reps': reps,
        if (formScore != null) 'formScore': formScore,
        if (primaryAngle != null) 'primaryAngle': primaryAngle,
        if (secondaryAngle != null) 'secondaryAngle': secondaryAngle,
        if (minAngleReached != null) 'minAngleReached': minAngleReached,
        if (currentVelocity != null) 'currentVelocity': currentVelocity,
        if (avgVelocity != null) 'avgVelocity': avgVelocity,
        if (velocityLossPct != null) 'velocityLossPct': velocityLossPct,
        if (estimatedRir != null) 'estimatedRir': estimatedRir,
        if (weight != null) 'weight': weight,
        if (exerciseCues.isNotEmpty) 'exerciseCues': exerciseCues.take(6).toList(),
        if (recentIssues.isNotEmpty) 'recentIssues': recentIssues,
        if (recentExchanges.isNotEmpty) 'recentExchanges': recentExchanges,
      },
      options: Options(
        sendTimeout: const Duration(milliseconds: 4000),
        receiveTimeout: receiveTimeout,
      ),
    );
    final data = expectJsonMap(response.data, requestOptions: response.requestOptions);
    return (
      reply: (data['reply']?.toString() ?? '').trim(),
      source: data['source']?.toString() ?? 'BIOMECHANICS_ENGINE',
      suggestedAction: data['suggestedAction']?.toString(),
    );
  }
}
