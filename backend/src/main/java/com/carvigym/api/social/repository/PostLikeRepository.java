package com.carvigym.api.social.repository;

import com.carvigym.api.social.entity.PostLike;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.Collection;
import java.util.List;
import java.util.Optional;
import java.util.Set;

public interface PostLikeRepository extends JpaRepository<PostLike, Long> {
    boolean existsByPostIdAndUserId(Long postId, Long userId);
    Optional<PostLike> findByPostIdAndUserId(Long postId, Long userId);

    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("DELETE FROM PostLike pl WHERE pl.post.id = :postId")
    void deleteByPostId(@Param("postId") Long postId);

    @Modifying(flushAutomatically = true)
    @Query("DELETE FROM PostLike pl WHERE pl.post.id = :postId AND pl.user.id = :userId")
    int deleteByPostIdAndUserId(@Param("postId") Long postId, @Param("userId") Long userId);

    @Query("SELECT pl.post.id FROM PostLike pl WHERE pl.user.id = :userId AND pl.post.id IN :postIds")
    Set<Long> findLikedPostIds(@Param("userId") Long userId, @Param("postIds") Collection<Long> postIds);

    @Query("SELECT pl.post.id, pl.reactionType FROM PostLike pl WHERE pl.user.id = :userId AND pl.post.id IN :postIds")
    List<Object[]> findUserReactionsByPostIds(@Param("userId") Long userId, @Param("postIds") Collection<Long> postIds);

    @Query("SELECT pl.post.id, pl.reactionType, COUNT(pl) FROM PostLike pl WHERE pl.post.id IN :postIds GROUP BY pl.post.id, pl.reactionType")
    List<Object[]> countReactionsByPostIds(@Param("postIds") Collection<Long> postIds);

    @Query("SELECT pl.reactionType, COUNT(pl) FROM PostLike pl WHERE pl.post.id = :postId GROUP BY pl.reactionType")
    List<Object[]> countReactionsByPostId(@Param("postId") Long postId);
}
