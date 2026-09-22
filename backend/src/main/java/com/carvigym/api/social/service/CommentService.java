package com.carvigym.api.social.service;

import com.carvigym.api.common.dto.PagedResponse;
import com.carvigym.api.common.exception.BadRequestException;
import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.social.dto.CommentCreateRequest;
import com.carvigym.api.social.dto.CommentDTO;
import com.carvigym.api.social.entity.Comment;
import com.carvigym.api.social.entity.Post;
import com.carvigym.api.social.repository.CommentRepository;
import com.carvigym.api.social.repository.PostRepository;
import com.carvigym.api.user.entity.User;
import lombok.RequiredArgsConstructor;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageRequest;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
public class CommentService {

    private final CommentRepository commentRepository;
    private final PostRepository postRepository;

    @Transactional
    public CommentDTO addComment(Long postId, CommentCreateRequest request, User user) {
        Post post = postRepository.findById(postId)
                .orElseThrow(() -> new ResourceNotFoundException("Publicación no encontrada"));

        Comment comment = Comment.builder()
                .post(post)
                .author(user)
                .content(request.getContent())
                .build();

        comment = commentRepository.save(comment);
        post.setCommentsCount(post.getCommentsCount() + 1);
        postRepository.save(post);

        return toDTO(comment);
    }

    public PagedResponse<CommentDTO> getComments(Long postId, int page, int size) {
        Page<Comment> comments = commentRepository.findByPostIdOrderByCreatedAtAsc(postId, PageRequest.of(page, size));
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

        if (!comment.getAuthor().getId().equals(user.getId())) {
            throw new BadRequestException("No puedes eliminar un comentario de otro usuario");
        }

        Post post = comment.getPost();
        post.setCommentsCount(Math.max(0, post.getCommentsCount() - 1));
        postRepository.save(post);

        commentRepository.delete(comment);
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
