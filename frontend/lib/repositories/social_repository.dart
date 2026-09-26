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

  Future<PagedResponse<Post>> getFeed({int page = 0, int size = 20}) async {
    final response = await _dio.get('/social/feed', queryParameters: {'page': page, 'size': size});
    return PagedResponse.fromJson(response.data, Post.fromJson);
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
      'image': MultipartFile.fromBytes(await image.readAsBytes(), filename: image.name),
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
    return (response.data['content'] as List).map((e) => Comment.fromJson(e)).toList();
  }

  Future<Comment> addComment(int postId, String content) async {
    final response = await _dio.post('/social/posts/$postId/comments',
        data: {'content': content});
    return Comment.fromJson(response.data);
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
