package com.carvigym.api.social.service;

import com.carvigym.api.common.exception.BadRequestException;
import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.social.dto.PostCreateRequest;
import com.carvigym.api.social.dto.PostDTO;
import com.carvigym.api.social.entity.Post;
import com.carvigym.api.social.entity.PostType;
import com.carvigym.api.social.entity.PostVisibility;
import com.carvigym.api.social.repository.PostLikeRepository;
import com.carvigym.api.social.repository.PostRepository;
import com.carvigym.api.upload.service.FileStorageService;
import com.carvigym.api.user.entity.User;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.multipart.MultipartFile;

@Service
@RequiredArgsConstructor
public class PostService {

    private final PostRepository postRepository;
    private final PostLikeRepository postLikeRepository;
    private final FileStorageService fileStorageService;

    @Transactional
    public PostDTO createPost(PostCreateRequest request, MultipartFile image, User user) {
        Post post = Post.builder()
                .author(user)
                .content(request.getContent())
                .postType(request.getPostType() != null ? request.getPostType() : PostType.GENERAL)
                .referenceId(request.getReferenceId())
                .visibility(request.getVisibility() != null ? request.getVisibility() : PostVisibility.PUBLIC)
                .build();

        if (image != null && !image.isEmpty()) {
            String imageUrl = fileStorageService.storeFile(image, "posts");
            post.setImageUrl(imageUrl);
        }

        post = postRepository.save(post);
        return toDTO(post, user.getId());
    }

    public PostDTO getPost(Long postId, Long userId) {
        Post post = postRepository.findById(postId)
                .orElseThrow(() -> new ResourceNotFoundException("Publicación no encontrada"));
        return toDTO(post, userId);
    }

    @Transactional
    public void deletePost(Long postId, User user) {
        Post post = postRepository.findById(postId)
                .orElseThrow(() -> new ResourceNotFoundException("Publicación no encontrada"));

        if (!post.getAuthor().getId().equals(user.getId())) {
            throw new BadRequestException("No puedes eliminar una publicación de otro usuario");
        }

        if (post.getImageUrl() != null) {
            fileStorageService.deleteFile(post.getImageUrl());
        }

        postRepository.delete(post);
    }

    @Transactional
    public void likePost(Long postId, User user) {
        Post post = postRepository.findById(postId)
                .orElseThrow(() -> new ResourceNotFoundException("Publicación no encontrada"));

        if (postLikeRepository.existsByPostIdAndUserId(postId, user.getId())) {
            throw new BadRequestException("Ya has dado like a esta publicación");
        }

        var like = com.carvigym.api.social.entity.PostLike.builder()
                .post(post)
                .user(user)
                .build();
        postLikeRepository.save(like);

        post.setLikesCount(post.getLikesCount() + 1);
        postRepository.save(post);
    }

    @Transactional
    public void unlikePost(Long postId, User user) {
        Post post = postRepository.findById(postId)
                .orElseThrow(() -> new ResourceNotFoundException("Publicación no encontrada"));

        var like = postLikeRepository.findByPostIdAndUserId(postId, user.getId())
                .orElseThrow(() -> new BadRequestException("No has dado like a esta publicación"));

        postLikeRepository.delete(like);
        post.setLikesCount(Math.max(0, post.getLikesCount() - 1));
        postRepository.save(post);
    }

    public PostDTO toDTO(Post post, Long currentUserId) {
        boolean liked = postLikeRepository.existsByPostIdAndUserId(post.getId(), currentUserId);
        User author = post.getAuthor();

        return PostDTO.builder()
                .id(post.getId())
                .authorId(author.getId())
                .authorUsername(author.getUsername())
                .authorDisplayName(author.getDisplayName())
                .authorProfileImageUrl(author.getProfileImageUrl())
                .content(post.getContent())
                .imageUrl(post.getImageUrl())
                .postType(post.getPostType().name())
                .referenceId(post.getReferenceId())
                .visibility(post.getVisibility().name())
                .likesCount(post.getLikesCount())
                .commentsCount(post.getCommentsCount())
                .likedByMe(liked)
                .createdAt(post.getCreatedAt())
                .build();
    }
}
