package com.carvigym.api.social.service;

import com.carvigym.api.common.dto.PagedResponse;
import com.carvigym.api.common.exception.ForbiddenException;
import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.common.util.PaginationUtils;
import com.carvigym.api.social.dto.CommentCreateRequest;
import com.carvigym.api.social.dto.CommentDTO;
import com.carvigym.api.social.entity.Comment;
import com.carvigym.api.social.entity.Post;
import com.carvigym.api.social.repository.CommentRepository;
import com.carvigym.api.social.repository.PostRepository;
import com.carvigym.api.user.entity.User;
import lombok.RequiredArgsConstructor;
import org.springframework.data.domain.Page;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
public class CommentService {

    private final CommentRepository commentRepository;
    private final PostRepository postRepository;
    private final PostService postService;
    private final BlockService blockService;

    @Transactional
    public CommentDTO addComment(Long postId, CommentCreateRequest request, User user) {
        Post post = postRepository.findById(postId)
                .orElseThrow(() -> new ResourceNotFoundException("Publicación no encontrada"));
        postService.assertCanView(post, user.getId());

        Comment comment = Comment.builder()
                .post(post)
                .author(user)
                .content(request.getContent().trim())
                .build();

        comment = commentRepository.save(comment);
        postRepository.incrementCommentsCount(postId);

        return toDTO(comment);
    }

    @Transactional(readOnly = true)
    public PagedResponse<CommentDTO> getComments(Long postId, Long viewerId, int page, int size) {
        Post post = postRepository.findById(postId)
                .orElseThrow(() -> new ResourceNotFoundException("Publicación no encontrada"));
        postService.assertCanView(post, viewerId);

        java.util.Set<Long> blockedIds = blockService.getAllBlockedPeerIds(viewerId);
        Page<Comment> comments = blockedIds.isEmpty()
                ? commentRepository.findByPostIdOrderByCreatedAtAscIdAsc(postId, PaginationUtils.of(page, size))
                : commentRepository.findByPostIdExcludingAuthors(postId, blockedIds, PaginationUtils.of(page, size));
        return new PagedResponse<>(
                comments.getContent().stream().map(this::toDTO).collect(Collectors.toList()),
                comments.getNumber(), comments.getSize(),
                comments.getTotalElements(), comments.getTotalPages(), comments.isLast()
        );
    }

    @Transactional
    public void deleteComment(Long commentId, User user) {
        Comment comment = commentRepository.findById(commentId)
                .orElseThrow(() -> new ResourceNotFoundException("Comentario no encontrado"));

        Post post = comment.getPost();
        boolean isCommentAuthor = comment.getAuthor().getId().equals(user.getId());
        boolean isPostAuthor = post.getAuthor().getId().equals(user.getId());
        if (!isCommentAuthor && !isPostAuthor) {
            throw new ForbiddenException("No puedes eliminar un comentario de otro usuario");
        }

        commentRepository.delete(comment);
        postRepository.decrementCommentsCount(post.getId());
    }

    private CommentDTO toDTO(Comment comment) {
        User author = comment.getAuthor();
        return CommentDTO.builder()
                .id(comment.getId())
                .authorId(author.getId())
                .authorUsername(author.getUsername())
                .authorDisplayName(author.getDisplayName())
                .authorProfileImageUrl(author.getProfileImageUrl())
                .content(comment.getContent())
                .createdAt(comment.getCreatedAt())
                .build();
    }
}
