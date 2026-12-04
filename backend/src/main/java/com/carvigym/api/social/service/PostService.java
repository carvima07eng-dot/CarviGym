package com.carvigym.api.social.service;

import com.carvigym.api.common.exception.BadRequestException;
import com.carvigym.api.common.exception.ForbiddenException;
import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.friends.repository.FriendshipRepository;
import com.carvigym.api.social.dto.PostCreateRequest;
import com.carvigym.api.social.dto.PostDTO;
import com.carvigym.api.social.entity.Post;
import com.carvigym.api.social.entity.PostType;
import com.carvigym.api.social.entity.PostVisibility;
import com.carvigym.api.social.repository.CommentRepository;
import com.carvigym.api.social.repository.PostLikeRepository;
import com.carvigym.api.social.repository.PostRepository;
import com.carvigym.api.upload.service.FileStorageService;
import com.carvigym.api.user.entity.User;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionSynchronization;
import org.springframework.transaction.support.TransactionSynchronizationManager;
import org.springframework.web.multipart.MultipartFile;

@Service
@RequiredArgsConstructor
public class PostService {

    private final PostRepository postRepository;
    private final PostLikeRepository postLikeRepository;
    private final CommentRepository commentRepository;
    private final FriendshipRepository friendshipRepository;
    private final FileStorageService fileStorageService;

    public void assertCanView(Post post, Long viewerId) {
        if (post.getVisibility() != PostVisibility.FRIENDS_ONLY) {
            return;
        }
        Long authorId = post.getAuthor().getId();
        if (viewerId != null && (authorId.equals(viewerId) || friendshipRepository.areFriends(viewerId, authorId))) {
            return;
        }
        throw new ForbiddenException("Esta publicación solo es visible para amigos");
    }

    @Transactional
    public PostDTO createPost(PostCreateRequest request, MultipartFile image, User user) {
        Post post = Post.builder()
                .author(user)
                .content(request.getContent().trim())
                .postType(request.getPostType() != null ? request.getPostType() : PostType.GENERAL)
                .referenceId(request.getReferenceId())
                .visibility(request.getVisibility() != null ? request.getVisibility() : PostVisibility.PUBLIC)
                .build();

        if (image != null && !image.isEmpty()) {
            String imageUrl = fileStorageService.storeFile(image, "posts");
            post.setImageUrl(imageUrl);
            deleteOnRollback(imageUrl);
        }

        post = postRepository.save(post);
        return toDTO(post, false);
    }

    private void deleteOnRollback(String fileUrl) {
        if (TransactionSynchronizationManager.isSynchronizationActive()) {
            TransactionSynchronizationManager.registerSynchronization(new TransactionSynchronization() {
                @Override
                public void afterCompletion(int status) {
                    if (status != STATUS_COMMITTED) {
                        fileStorageService.deleteFile(fileUrl);
                    }
                }
            });
        }
    }

    @Transactional(readOnly = true)
    public PostDTO getPost(Long postId, Long userId) {
        Post post = postRepository.findById(postId)
                .orElseThrow(() -> new ResourceNotFoundException("Publicación no encontrada"));
        assertCanView(post, userId);
        return toDTO(post, userId);
    }

    @Transactional
    public void deletePost(Long postId, User user) {
        Post post = postRepository.findById(postId)
                .orElseThrow(() -> new ResourceNotFoundException("Publicación no encontrada"));

        if (!post.getAuthor().getId().equals(user.getId())) {
            throw new ForbiddenException("No puedes eliminar una publicación de otro usuario");
        }

        String imageUrl = post.getImageUrl();
        commentRepository.deleteByPostId(postId);
        postLikeRepository.deleteByPostId(postId);
        postRepository.delete(post);
        postRepository.flush();

        if (imageUrl != null) {
            if (TransactionSynchronizationManager.isSynchronizationActive()) {
                TransactionSynchronizationManager.registerSynchronization(new TransactionSynchronization() {
                    @Override
                    public void afterCommit() {
                        fileStorageService.deleteFile(imageUrl);
                    }
                });
            } else {
                fileStorageService.deleteFile(imageUrl);
            }
        }
    }

    @Transactional
    public void likePost(Long postId, User user) {
        Post post = postRepository.findById(postId)
                .orElseThrow(() -> new ResourceNotFoundException("Publicación no encontrada"));
        assertCanView(post, user.getId());

        if (postLikeRepository.existsByPostIdAndUserId(postId, user.getId())) {
            throw new BadRequestException("Ya has dado like a esta publicación");
        }

        var like = com.carvigym.api.social.entity.PostLike.builder()
                .post(post)
                .user(user)
                .build();
        postLikeRepository.save(like);

        postRepository.incrementLikesCount(postId);
    }

    @Transactional
    public void unlikePost(Long postId, User user) {
        Post post = postRepository.findById(postId)
                .orElseThrow(() -> new ResourceNotFoundException("Publicación no encontrada"));
        assertCanView(post, user.getId());

        var like = postLikeRepository.findByPostIdAndUserId(postId, user.getId())
                .orElseThrow(() -> new BadRequestException("No has dado like a esta publicación"));

        postLikeRepository.delete(like);
        postRepository.decrementLikesCount(postId);
    }

    public PostDTO toDTO(Post post, Long currentUserId) {
        boolean liked = postLikeRepository.existsByPostIdAndUserId(post.getId(), currentUserId);
        return toDTO(post, liked);
    }

    public PostDTO toDTO(Post post, boolean liked) {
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
