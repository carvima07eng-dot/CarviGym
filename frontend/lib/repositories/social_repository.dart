import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/social.dart';
import 'api_client.dart';

final socialRepositoryProvider = Provider((ref) =>
    SocialRepository(ref.read(dioProvider)));

class SocialRepository {
  final Dio _dio;
  SocialRepository(this._dio);

  Future<PagedResponse<Post>> getFeed({int page = 0, int size = 20}) async {
    final response = await _dio.get('/feed', queryParameters: {'page': page, 'size': size});
    return PagedResponse.fromJson(response.data, Post.fromJson);
  }

  Future<Post> createPost({required String type, String? content, File? image,
    int? workoutId, String visibility = 'PUBLIC'}) async {
    final formData = FormData.fromMap({
      'type': type,
      if (content != null) 'content': content,
      if (workoutId != null) 'workoutId': workoutId,
      'visibility': visibility,
      if (image != null) 'image': await MultipartFile.fromFile(image.path),
    });
    final response = await _dio.post('/posts', data: formData,
        options: Options(contentType: 'multipart/form-data'));
    return Post.fromJson(response.data);
  }

  Future<void> likePost(int postId) async {
    await _dio.post('/posts/$postId/like');
  }

  Future<void> unlikePost(int postId) async {
    await _dio.delete('/posts/$postId/like');
  }

  Future<List<Comment>> getComments(int postId) async {
    final response = await _dio.get('/posts/$postId/comments');
    return (response.data as List).map((e) => Comment.fromJson(e)).toList();
  }

  Future<Comment> addComment(int postId, String content) async {
    final response = await _dio.post('/posts/$postId/comments',
        data: {'content': content});
    return Comment.fromJson(response.data);
  }

  Future<void> deletePost(int postId) async {
    await _dio.delete('/posts/$postId');
  }
}
