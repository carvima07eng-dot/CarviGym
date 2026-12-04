import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import '../models/social.dart';
import 'api_client.dart';

final socialRepositoryProvider = Provider((ref) =>
    SocialRepository(ref.read(dioProvider)));

class SocialRepository {
  final Dio _dio;
  SocialRepository(this._dio);

  Map<String, dynamic> _asMap(dynamic data) =>
      data is Map ? Map<String, dynamic>.from(data) : const <String, dynamic>{};

  Future<PagedResponse<Post>> getFeed({int page = 0, int size = 20}) async {
    final response = await _dio.get('/social/feed', queryParameters: {'page': page, 'size': size});
    return PagedResponse.fromJson(_asMap(response.data), Post.fromJson);
  }

  Future<PagedResponse<Post>> getFriendsFeed({int page = 0, int size = 20}) async {
    final response = await _dio.get(
      '/social/feed/friends',
      queryParameters: {'page': page, 'size': size},
    );
    return PagedResponse.fromJson(_asMap(response.data), Post.fromJson);
  }

  Future<Post> createPost({required String content, XFile? image, int? referenceId,
    String postType = 'GENERAL', String visibility = 'PUBLIC'}) async {
    final data = {
      'postType': postType,
      'content': content,
      if (referenceId != null) 'referenceId': referenceId,
      'visibility': visibility,
    };

    if (image == null) {
      final response = await _dio.post('/social/posts/text', data: data);
      return Post.fromJson(response.data);
    }

    final formData = FormData.fromMap({
      'data': MultipartFile.fromString(jsonEncode(data),
          contentType: DioMediaType('application', 'json')),
      'image': await multipartImageFromXFile(image),
    });
    final response = await _dio.post('/social/posts', data: formData);
    return Post.fromJson(response.data);
  }

  Future<void> likePost(int postId) async {
    await _dio.post('/social/posts/$postId/like');
  }

  Future<void> unlikePost(int postId) async {
    await _dio.delete('/social/posts/$postId/like');
  }

  Future<List<Comment>> getComments(int postId) async {
    final response = await _dio.get('/social/posts/$postId/comments');
    final map = _asMap(response.data);
    return ((map['content'] as List?) ?? const [])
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
    return PagedResponse.fromJson(_asMap(response.data), Comment.fromJson);
  }

  Future<Comment> addComment(int postId, String content) async {
    final response = await _dio.post('/social/posts/$postId/comments',
        data: {'content': content});
    return Comment.fromJson(_asMap(response.data));
  }

  Future<void> deleteComment(int commentId) async {
    await _dio.delete('/social/comments/$commentId');
  }

  Future<void> follow(int userId) async {
    await _dio.post('/social/follow/$userId');
  }

  Future<void> unfollow(int userId) async {
    await _dio.delete('/social/follow/$userId');
  }

  Future<void> deletePost(int postId) async {
    await _dio.delete('/social/posts/$postId');
  }
}
