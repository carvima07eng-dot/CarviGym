package com.carvigym.api.social.service;

import com.carvigym.api.common.exception.BadRequestException;
import com.carvigym.api.common.exception.ForbiddenException;
import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.friends.repository.FriendshipRepository;
import com.carvigym.api.social.dto.PostCreateRequest;
import com.carvigym.api.social.dto.PostDTO;
import com.carvigym.api.social.entity.Post;
import com.carvigym.api.social.entity.PostLike;
import com.carvigym.api.social.entity.PostType;
import com.carvigym.api.social.entity.PostVisibility;
import com.carvigym.api.social.entity.ReactionType;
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

import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Optional;

@Service
@RequiredArgsConstructor
public class PostService {

    private final PostRepository postRepository;
    private final PostLikeRepository postLikeRepository;
    private final CommentRepository commentRepository;
    private final FriendshipRepository friendshipRepository;
    private final BlockService blockService;
    private final FileStorageService fileStorageService;

    public void assertCanView(Post post, Long viewerId) {
        Long authorId = post.getAuthor().getId();
        if (viewerId != null && !viewerId.equals(authorId) && blockService.isBlockedEitherWay(viewerId, authorId)) {
            throw new ForbiddenException("No tienes acceso a esta publicación");
        }
        if (post.getVisibility() != PostVisibility.FRIENDS_ONLY) {
            return;
        }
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
        return toDTO(post, null, Collections.emptyMap());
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
        postRepository.deleteById(postId);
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

        PostLike like = PostLike.builder()
                .post(post)
                .user(user)
                .reactionType(ReactionType.FIRE)
                .build();
        postLikeRepository.save(like);

        postRepository.incrementLikesCount(postId);
    }

    @Transactional
    public void unlikePost(Long postId, User user) {
        Post post = postRepository.findById(postId)
                .orElseThrow(() -> new ResourceNotFoundException("Publicación no encontrada"));
        assertCanView(post, user.getId());

        int deleted = postLikeRepository.deleteByPostIdAndUserId(postId, user.getId());
        if (deleted == 0) {
            throw new BadRequestException("No has dado like a esta publicación");
        }
        postRepository.decrementLikesCount(postId);
    }

    @Transactional
    public PostDTO reactToPost(Long postId, ReactionType type, User user) {
        ReactionType effectiveType = type != null ? type : ReactionType.FIRE;
        Post post = postRepository.findById(postId)
                .orElseThrow(() -> new ResourceNotFoundException("Publicación no encontrada"));
        assertCanView(post, user.getId());

        Optional<PostLike> existingOpt = postLikeRepository.findByPostIdAndUserId(postId, user.getId());
        int likesCount = post.getLikesCount() != null ? post.getLikesCount() : 0;
        String myReaction;

        if (existingOpt.isEmpty()) {
            postLikeRepository.saveAndFlush(PostLike.builder()
                    .post(post)
                    .user(user)
                    .reactionType(effectiveType)
                    .build());
            postRepository.incrementLikesCount(postId);
            likesCount += 1;
            myReaction = effectiveType.name();
        } else {
            PostLike existing = existingOpt.get();
            if (existing.getReactionType() == effectiveType) {
                int deleted = postLikeRepository.deleteByPostIdAndUserId(postId, user.getId());
                if (deleted > 0) {
                    postRepository.decrementLikesCount(postId);
                    likesCount = Math.max(0, likesCount - 1);
                }
                myReaction = null;
            } else {
                existing.setReactionType(effectiveType);
                postLikeRepository.saveAndFlush(existing);
                myReaction = effectiveType.name();
            }
        }

        Map<String, Long> counts = loadReactionCountsForPost(postId);
        PostDTO dto = toDTO(post, myReaction, counts);
        dto.setLikesCount(likesCount);
        return dto;
    }

    public PostDTO toDTO(Post post, Long currentUserId) {
        String myReaction = postLikeRepository.findByPostIdAndUserId(post.getId(), currentUserId)
                .map(pl -> pl.getReactionType() != null ? pl.getReactionType().name() : ReactionType.FIRE.name())
                .orElse(null);
        Map<String, Long> reactionCounts = loadReactionCountsForPost(post.getId());
        return toDTO(post, myReaction, reactionCounts);
    }

    public PostDTO toDTO(Post post, boolean liked) {
        return toDTO(post, liked ? ReactionType.FIRE.name() : null, Collections.emptyMap());
    }

    public PostDTO toDTO(Post post, String myReaction, Map<String, Long> reactionCounts) {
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
                .likedByMe(myReaction != null)
                .myReaction(myReaction)
                .reactionCounts(reactionCounts != null ? reactionCounts : Collections.emptyMap())
                .createdAt(post.getCreatedAt())
                .build();
    }

    private Map<String, Long> loadReactionCountsForPost(Long postId) {
        Map<String, Long> map = new LinkedHashMap<>();
        for (Object[] row : postLikeRepository.countReactionsByPostId(postId)) {
            ReactionType rt = (ReactionType) row[0];
            long count = ((Number) row[1]).longValue();
            if (rt != null && count > 0) {
                map.put(rt.name(), count);
            }
        }
        return map;
    }
}
