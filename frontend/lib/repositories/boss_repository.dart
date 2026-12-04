import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/boss.dart';
import 'api_client.dart';

final bossRepositoryProvider = Provider((ref) => BossRepository(ref.read(dioProvider)));

class BossRepository {
  final Dio _dio;
  BossRepository(this._dio);

  Future<BossFight> getCurrentBoss() async {
    final res = await _dio.get('/boss/current');
    final map = res.data is Map
        ? Map<String, dynamic>.from(res.data as Map)
        : const <String, dynamic>{};
    return BossFight.fromJson(map);
  }

  Future<List<BossFight>> getHistory() async {
    final res = await _dio.get('/boss/history');
    if (res.data is! List) return const [];
    return (res.data as List)
        .whereType<Map>()
        .map((e) => BossFight.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }
}
