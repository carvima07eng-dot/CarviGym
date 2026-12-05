package com.carvigym.api.social.repository;

import com.carvigym.api.social.entity.Comment;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.Collection;

public interface CommentRepository extends JpaRepository<Comment, Long> {
    @EntityGraph(attributePaths = "author")
    Page<Comment> findByPostIdOrderByCreatedAtAscIdAsc(Long postId, Pageable pageable);

    @EntityGraph(attributePaths = "author")
    @Query("SELECT c FROM Comment c WHERE c.post.id = :postId AND c.author.id NOT IN :excludedAuthorIds " +
            "ORDER BY c.createdAt ASC, c.id ASC")
    Page<Comment> findByPostIdExcludingAuthors(@Param("postId") Long postId,
                                               @Param("excludedAuthorIds") Collection<Long> excludedAuthorIds,
                                               Pageable pageable);

    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("DELETE FROM Comment c WHERE c.post.id = :postId")
    void deleteByPostId(@Param("postId") Long postId);
}
