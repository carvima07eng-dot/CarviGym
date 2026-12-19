import 'package:carvigym/models/workout.dart';
import 'package:carvigym/models/workout_set.dart';
import 'package:carvigym/services/pending_set_queue.dart';
import 'package:carvigym/widgets/workout/set_sync_banner.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const storage = FlutterSecureStorage();
  final request = WorkoutSetRequest(
    exerciseId: 7,
    weight: 75.5,
    reps: 8,
    rpe: 8.5,
    notes: 'primera serie',
    supersetGroup: 'A',
    setType: SetType.dropset,
    formScore: 90,
    formFeedback: 'OK',
    avgVelocity: 0.6,
  );
  final attempts = <WorkoutSetRequest>[];
  final confirmed = <int>[];
  final rows = <String, WorkoutSet>{};
  var online = false;
  var rejected = false;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    attempts.clear();
    confirmed.clear();
    rows.clear();
    online = false;
    rejected = false;
  });

  PendingSetQueue open(
      {String server = 'demo',
      int user = 3,
      int workout = 5,
      String start = 'today'}) {
    return PendingSetQueue(
      workout: Workout(id: workout, userId: user, startedAt: start),
      server: server,
      storage: storage,
      isCurrent: () => true,
      send: (id, req) async {
        attempts.add(req);
        final options = RequestOptions(path: '/workouts/$id/sets');
        if (rejected) {
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.badResponse,
            response: Response(
                requestOptions: options,
                statusCode: 400,
                data: {'message': 'Serie inválida'}),
          );
        }
        final saved = rows.putIfAbsent(
            req.operationId!,
            () => WorkoutSet(
                  id: rows.length + 1,
                  exerciseId: 7,
                  exerciseName: 'Press',
                  setNumber: rows.length + 1,
                  weight: req.weight,
                  reps: req.reps,
                ));
        if (!online) {
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.receiveTimeout,
          );
        }
        return saved;
      },
      onSaved: (set) => confirmed.add(set.id),
    );
  }

  test(
      'lost response + restart keeps operation ids, preserves FIFO and distinct identical sets',
      () async {
    final first = open();
    expect(await first.submit(request), isNull);
    expect(await first.submit(request), isNull);
    expect(first.persistent, isTrue);
    expect(attempts, hasLength(1));
    expect(rows, hasLength(1));
    expect(confirmed, isEmpty);
    first.dispose();

    for (final other in [
      open(server: 'other'),
      open(user: 1),
      open(workout: 2),
      open(start: 'new')
    ]) {
      await other.restore();
      expect(other.hasPending, isFalse);
      other.dispose();
    }
    final resumed = open();
    await resumed.restore();
    expect(resumed.pending, hasLength(2));
    expect(
        resumed.pending.first.operationId, matches(RegExp(r'^[0-9a-f]{32}$')));
    expect(resumed.pending.first.toJson(),
        {...request.toJson(), 'operationId': attempts.first.operationId});
    online = true;
    await resumed.retry();
    expect(attempts, hasLength(3));
    expect(rows, hasLength(2));
    expect(confirmed, [1, 2]);
    expect(await storage.readAll(), isEmpty);
    resumed.dispose();
  });

  test('definitive validation failure stays on form and cannot silently repeat',
      () async {
    final queue = open();
    rejected = true;
    await expectLater(queue.submit(request), throwsA(isA<DioException>()));
    expect(queue.hasPending, isFalse);
    expect(await storage.readAll(), isEmpty);
    queue.dispose();
  });

  testWidgets(
      'sync status, manual retry and timed retry after a transient outage',
      (tester) async {
    final queue = open();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
      body: SetSyncBanner(queue: queue, exercises: const {7: 'Press'}),
    )));
    await queue.submit(request);
    await tester.pump();
    expect(find.text('Press · 75.5 kg × 8'), findsOneWidget);
    await tester.tap(find.text('Sincronizar ahora'));
    await tester.pump();
    expect(attempts, hasLength(2));
    online = true;
    await tester.pump(const Duration(seconds: 11));
    await tester.pump();
    expect(confirmed, [1]);
    expect(find.byKey(const Key('pending_set_banner')), findsNothing);
    queue.dispose();
  });

  test(
      'rejected replay remains visible until explicitly removed, then drains the rest',
      () async {
    final queue = open();
    await queue.submit(request);
    await queue.submit(request);
    rejected = true;
    await queue.retry();
    expect(queue.pending, hasLength(2));
    expect(queue.error, 'Serie inválida');
    rejected = false;
    online = true;
    await queue.removeFirst(queue.pending.first.operationId!);
    expect(queue.hasPending, isFalse);
    expect(confirmed, [2]);
    queue.dispose();
  });
}
