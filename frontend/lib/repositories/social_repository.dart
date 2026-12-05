import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import '../models/social.dart';
import 'api_client.dart';

final socialRepositoryProvider = Provider((ref) => SocialRepository(ref.read(dioProvider)));

class SocialRepository {
  final Dio _dio;
  SocialRepository(this._dio);

  void _guardVoidResponse(Response<dynamic> response) {
    final data = response.data;
    if (data is String && data.trim().isNotEmpty) {
      expectJsonMap(data, requestOptions: response.requestOptions);
    }
  }

  Future<PagedResponse<Post>> getFeed({int page = 0, int size = 20}) async {
    final response = await _dio.get(
      '/social/feed',
      queryParameters: {'page': page, 'size': size},
    );
    return PagedResponse.fromJson(
      expectJsonMap(response.data, requestOptions: response.requestOptions),
      Post.fromJson,
    );
  }

  Future<PagedResponse<Post>> getFriendsFeed({int page = 0, int size = 20}) async {
    final response = await _dio.get(
      '/social/feed/friends',
      queryParameters: {'page': page, 'size': size},
    );
    return PagedResponse.fromJson(
      expectJsonMap(response.data, requestOptions: response.requestOptions),
      Post.fromJson,
    );
  }

  Future<Post> createPost({
    required String content,
    XFile? image,
    int? referenceId,
    String postType = 'GENERAL',
    String visibility = 'PUBLIC',
  }) async {
    final data = {
      'postType': postType,
      'content': content,
      if (referenceId != null) 'referenceId': referenceId,
      'visibility': visibility,
    };

    if (image == null) {
      final response = await _dio.post('/social/posts/text', data: data);
      return Post.fromJson(
        expectJsonMap(response.data, requestOptions: response.requestOptions),
      );
    }

    final formData = FormData.fromMap({
      'data': MultipartFile.fromString(
        jsonEncode(data),
        contentType: DioMediaType('application', 'json'),
      ),
      'image': await multipartImageFromXFile(image),
    });
    final response = await _dio.post('/social/posts', data: formData);
    return Post.fromJson(
      expectJsonMap(response.data, requestOptions: response.requestOptions),
    );
  }

  Future<void> likePost(int postId) async {
    final response = await _dio.post('/social/posts/$postId/like');
    _guardVoidResponse(response);
  }

  Future<void> unlikePost(int postId) async {
    final response = await _dio.delete('/social/posts/$postId/like');
    _guardVoidResponse(response);
  }

  /// Toggles or switches an emoji reaction (`FIRE`, `MUSCLE`, `CLAP`, `BOLT`, `HEART`).
  Future<Post> reactToPost(int postId, String type) async {
    final response = await _dio.post(
      '/social/posts/$postId/react',
      queryParameters: {'type': type.trim().toUpperCase()},
    );
    return Post.fromJson(
      expectJsonMap(response.data, requestOptions: response.requestOptions),
    );
  }

  Future<List<Comment>> getComments(int postId) async {
    final response = await _dio.get('/social/posts/$postId/comments');
    final map = expectJsonMap(response.data, requestOptions: response.requestOptions);
    final list = expectJsonList(
      map['content'] ?? const <dynamic>[],
      requestOptions: response.requestOptions,
    );
    return list
        .whereType<Map>()
        .map((e) => Comment.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<PagedResponse<Comment>> getCommentsPaged(
    int postId, {
    int page = 0,
    int size = 20,
  }) async {
    final response = await _dio.get(
      '/social/posts/$postId/comments',
      queryParameters: {'page': page, 'size': size},
    );
    return PagedResponse.fromJson(
      expectJsonMap(response.data, requestOptions: response.requestOptions),
      Comment.fromJson,
    );
  }

  Future<Comment> addComment(int postId, String content) async {
    final response = await _dio.post(
      '/social/posts/$postId/comments',
      data: {'content': content},
    );
    return Comment.fromJson(
      expectJsonMap(response.data, requestOptions: response.requestOptions),
    );
  }

  Future<void> deleteComment(int commentId) async {
    final response = await _dio.delete('/social/comments/$commentId');
    _guardVoidResponse(response);
  }

  Future<void> follow(int userId) async {
    final response = await _dio.post('/social/follow/$userId');
    _guardVoidResponse(response);
  }

  Future<void> unfollow(int userId) async {
    final response = await _dio.delete('/social/follow/$userId');
    _guardVoidResponse(response);
  }

  Future<void> deletePost(int postId) async {
    final response = await _dio.delete('/social/posts/$postId');
    _guardVoidResponse(response);
  }

  // ------------------------------------------------------------------ Safety: Block & Report

  Future<BlockedUser> blockUser(int userId) async {
    final response = await _dio.post('/safety/blocks/$userId');
    return BlockedUser.fromJson(
      expectJsonMap(response.data, requestOptions: response.requestOptions),
    );
  }

  Future<void> unblockUser(int userId) async {
    final response = await _dio.delete('/safety/blocks/$userId');
    _guardVoidResponse(response);
  }

  Future<List<BlockedUser>> listBlockedUsers() async {
    final response = await _dio.get('/safety/blocks');
    final list = expectJsonList(response.data, requestOptions: response.requestOptions);
    return list
        .whereType<Map>()
        .map((e) => BlockedUser.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<ContentReport> reportContent({
    required String targetType,
    required int targetId,
    required String reason,
    String? details,
  }) async {
    final trimmedDetails = details?.trim();
    final response = await _dio.post('/safety/reports', data: {
      'targetType': targetType.trim().toUpperCase(),
      'targetId': targetId,
      'reason': reason.trim().toUpperCase(),
      if (trimmedDetails != null && trimmedDetails.isNotEmpty) 'details': trimmedDetails,
    });
    return ContentReport.fromJson(
      expectJsonMap(response.data, requestOptions: response.requestOptions),
    );
  }
}
