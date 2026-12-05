package com.carvigym.api.social.repository;

import com.carvigym.api.social.entity.Post;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;

public interface PostRepository extends JpaRepository<Post, Long> {

    @EntityGraph(attributePaths = "author")
    Page<Post> findByAuthorIdOrderByCreatedAtDesc(Long authorId, Pageable pageable);

    @EntityGraph(attributePaths = "author")
    @Query("SELECT p FROM Post p WHERE p.author.id IN :userIds ORDER BY p.createdAt DESC, p.id DESC")
    Page<Post> findByAuthorIds(@Param("userIds") List<Long> userIds, Pageable pageable);

    @EntityGraph(attributePaths = "author")
    @Query("SELECT p FROM Post p WHERE p.visibility = 'PUBLIC' ORDER BY p.createdAt DESC, p.id DESC")
    Page<Post> findPublicPosts(Pageable pageable);

    @EntityGraph(attributePaths = "author")
    @Query("SELECT p FROM Post p WHERE (p.visibility = 'PUBLIC' OR p.author.id IN :friendAndSelfIds) ORDER BY p.createdAt DESC, p.id DESC")
    Page<Post> findFeedPosts(@Param("friendAndSelfIds") List<Long> friendAndSelfIds, Pageable pageable);

    @EntityGraph(attributePaths = "author")
    @Query("SELECT p FROM Post p WHERE (p.visibility = 'PUBLIC' OR p.author.id IN :friendAndSelfIds) " +
            "AND p.author.id NOT IN :excludedAuthorIds ORDER BY p.createdAt DESC, p.id DESC")
    Page<Post> findFeedPostsExcluding(@Param("friendAndSelfIds") List<Long> friendAndSelfIds,
                                      @Param("excludedAuthorIds") java.util.Collection<Long> excludedAuthorIds,
                                      Pageable pageable);

    @Modifying(flushAutomatically = true)
    @Query("UPDATE Post p SET p.likesCount = p.likesCount + 1 WHERE p.id = :id")
    void incrementLikesCount(@Param("id") Long id);

    @Modifying(flushAutomatically = true)
    @Query("UPDATE Post p SET p.likesCount = CASE WHEN p.likesCount > 0 THEN p.likesCount - 1 ELSE 0 END WHERE p.id = :id")
    void decrementLikesCount(@Param("id") Long id);

    @Modifying(flushAutomatically = true)
    @Query("UPDATE Post p SET p.commentsCount = p.commentsCount + 1 WHERE p.id = :id")
    void incrementCommentsCount(@Param("id") Long id);

    @Modifying(flushAutomatically = true)
    @Query("UPDATE Post p SET p.commentsCount = CASE WHEN p.commentsCount > 0 THEN p.commentsCount - 1 ELSE 0 END WHERE p.id = :id")
    void decrementCommentsCount(@Param("id") Long id);
}
