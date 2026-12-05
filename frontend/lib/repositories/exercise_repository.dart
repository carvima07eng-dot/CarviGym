import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/exercise.dart';
import '../providers/auth_provider.dart';
import '../services/safe_storage.dart';
import 'api_client.dart';

final exerciseRepositoryProvider = Provider((ref) {
  final userId = ref.watch(currentUserIdProvider);
  return ExerciseRepository(
    ref.read(dioProvider),
    storage: ref.read(secureStorageProvider),
    userId: userId,
  );
});

class _CachedExerciseQuery {
  final String? etag;
  final List<Exercise> exercises;

  const _CachedExerciseQuery({this.etag, required this.exercises});
}

class ExerciseRepository {
  final Dio _dio;
  final SafeStorage? _storage;
  final int? _userId;
  final Map<String, _CachedExerciseQuery> _memoryCache = {};
  bool _ifNoneMatchBlocked = false;

  ExerciseRepository(this._dio, {SafeStorage? storage, int? userId})
      : _storage = storage,
        _userId = userId;

  String get _diskEtagKey =>
      _userId != null ? 'exercise_catalog_etag_u$_userId' : 'exercise_catalog_etag_anon';

  String get _diskDataKey =>
      _userId != null ? 'exercise_catalog_cache_u$_userId' : 'exercise_catalog_cache_anon';

  void clearCache() {
    _memoryCache.clear();
  }

  static String _queryKey({
    String? search,
    String? muscleGroup,
    String? equipment,
    String? difficulty,
    bool favoritesOnly = false,
    bool onlyCustom = false,
  }) =>
      's=${search ?? ''}|m=${muscleGroup ?? ''}|e=${equipment ?? ''}|d=${difficulty ?? ''}|f=$favoritesOnly|c=$onlyCustom';

  static bool _isDefaultCatalogQuery({
    String? search,
    String? muscleGroup,
    String? equipment,
    String? difficulty,
    bool favoritesOnly = false,
    bool onlyCustom = false,
  }) =>
      (search == null || search.isEmpty) &&
      (muscleGroup == null || muscleGroup.isEmpty) &&
      (equipment == null || equipment.isEmpty) &&
      (difficulty == null || difficulty.isEmpty) &&
      !favoritesOnly &&
      !onlyCustom;

  Future<_CachedExerciseQuery?> _readDiskDefaultCache() async {
    final storage = _storage;
    if (storage == null) return null;
    try {
      final etag = await storage.read(key: _diskEtagKey);
      final raw = await storage.read(key: _diskDataKey);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return null;
      final parsed = decoded
          .whereType<Map>()
          .map((e) => Exercise.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      if (parsed.isEmpty) return null;
      return _CachedExerciseQuery(etag: etag, exercises: parsed);
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeDiskDefaultCache(
    String? etag,
    List<Exercise> exercises,
  ) async {
    final storage = _storage;
    if (storage == null) return;
    try {
      if (etag != null && etag.isNotEmpty) {
        await storage.write(key: _diskEtagKey, value: etag);
      } else {
        await storage.delete(key: _diskEtagKey);
      }
      final encoded = jsonEncode([for (final e in exercises) e.toJson()]);
      await storage.write(key: _diskDataKey, value: encoded);
    } catch (_) {
      // Best-effort offline/ETag cache; ignore storage quota or host errors.
    }
  }

  Future<void> _invalidateCache() async {
    _memoryCache.clear();
    final storage = _storage;
    if (storage != null) {
      await storage.delete(key: _diskEtagKey);
      await storage.delete(key: _diskDataKey);
    }
  }

  Future<List<Exercise>> getAll({
    String? search,
    String? muscleGroup,
    String? equipment,
    String? difficulty,
    bool favoritesOnly = false,
    bool onlyCustom = false,
    bool bypassCache = false,
  }) =>
      getExercises(
        search: search,
        muscleGroup: muscleGroup,
        equipment: equipment,
        difficulty: difficulty,
        favoritesOnly: favoritesOnly,
        onlyCustom: onlyCustom,
        bypassCache: bypassCache,
      );

  Future<List<Exercise>> getExercises({
    String? search,
    String? muscleGroup,
    String? equipment,
    String? difficulty,
    bool favoritesOnly = false,
    bool onlyCustom = false,
    bool bypassCache = false,
  }) async {
    final key = _queryKey(
      search: search,
      muscleGroup: muscleGroup,
      equipment: equipment,
      difficulty: difficulty,
      favoritesOnly: favoritesOnly,
      onlyCustom: onlyCustom,
    );
    final isDefault = _isDefaultCatalogQuery(
      search: search,
      muscleGroup: muscleGroup,
      equipment: equipment,
      difficulty: difficulty,
      favoritesOnly: favoritesOnly,
      onlyCustom: onlyCustom,
    );

    _CachedExerciseQuery? cached = bypassCache ? null : _memoryCache[key];
    if (cached == null && isDefault && !bypassCache) {
      cached = await _readDiskDefaultCache();
      if (cached != null) {
        _memoryCache[key] = cached;
      }
    }

    final queryParams = <String, dynamic>{
      if (search != null && search.isNotEmpty) 'search': search,
      if (muscleGroup != null && muscleGroup.isNotEmpty)
        'muscleGroup': muscleGroup,
      if (equipment != null && equipment.isNotEmpty) 'equipment': equipment,
      if (difficulty != null && difficulty.isNotEmpty)
        'difficulty': difficulty,
      if (favoritesOnly) 'favoritesOnly': true,
      if (onlyCustom) 'onlyCustom': true,
    };

    final sendIfNoneMatch = !_ifNoneMatchBlocked &&
        cached?.etag != null &&
        cached!.etag!.isNotEmpty;

    Response<dynamic> response;
    try {
      response = await _dio.get<dynamic>(
        '/exercises',
        queryParameters: queryParams,
        options: Options(
          headers: {
            if (sendIfNoneMatch) 'If-None-Match': cached.etag!,
          },
          validateStatus: (status) =>
              status != null &&
              ((status >= 200 && status < 300) || status == 304),
        ),
      );
    } on DioException catch (e) {
      // On cross-origin Flutter Web, CORS preflight rejects `If-None-Match` if
      // the server's `Access-Control-Allow-Headers` omits it (resulting in
      // `connectionError` or HTTP 403). Fall back cleanly to a plain GET once.
      final isCorsOrHeaderRejection = sendIfNoneMatch &&
          (e.type == DioExceptionType.connectionError ||
              e.response?.statusCode == 403);
      if (!isCorsOrHeaderRejection) rethrow;
      _ifNoneMatchBlocked = true;
      _memoryCache.remove(key);
      if (isDefault) {
        await _storage?.delete(key: _diskEtagKey);
      }
      response = await _dio.get<dynamic>(
        '/exercises',
        queryParameters: queryParams,
        options: Options(
          validateStatus: (status) =>
              status != null && status >= 200 && status < 300,
        ),
      );
    }

    if (response.statusCode == 304 && cached != null) {
      return cached.exercises;
    }

    final rawList =
        expectJsonList(response.data, requestOptions: response.requestOptions);
    final parsed = rawList
        .whereType<Map>()
        .map((e) => Exercise.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final newEtag = _ifNoneMatchBlocked ? null : response.headers.value('etag');
    _memoryCache[key] = _CachedExerciseQuery(etag: newEtag, exercises: parsed);
    if (isDefault) {
      await _writeDiskDefaultCache(newEtag, parsed);
    }
    return parsed;
  }

  Future<Exercise> getExercise(int id) async {
    final response = await _dio.get('/exercises/$id');
    return Exercise.fromJson(
      expectJsonMap(response.data, requestOptions: response.requestOptions),
    );
  }

  Future<Exercise> createExercise(Map<String, dynamic> data) async {
    final response = await _dio.post('/exercises', data: data);
    await _invalidateCache();
    return Exercise.fromJson(
      expectJsonMap(response.data, requestOptions: response.requestOptions),
    );
  }

  Future<Exercise> updateExercise(int id, Map<String, dynamic> data) async {
    final response = await _dio.put('/exercises/$id', data: data);
    await _invalidateCache();
    return Exercise.fromJson(
      expectJsonMap(response.data, requestOptions: response.requestOptions),
    );
  }

  Future<void> deleteExercise(int id) async {
    await _dio.delete('/exercises/$id');
    await _invalidateCache();
  }

  Future<Exercise> addFavorite(int id) async {
    final response = await _dio.post('/exercises/$id/favorite');
    await _invalidateCache();
    return Exercise.fromJson(
      expectJsonMap(response.data, requestOptions: response.requestOptions),
    );
  }

  Future<void> removeFavorite(int id) async {
    await _dio.delete('/exercises/$id/favorite');
    await _invalidateCache();
  }
}
