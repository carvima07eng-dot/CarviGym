package com.carvigym.api.coach.repository;

import com.carvigym.api.coach.entity.CoachConversation;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;
import java.util.Optional;

public interface CoachConversationRepository extends JpaRepository<CoachConversation, Long> {

    /** Most recently used first. */
    List<CoachConversation> findByUserIdOrderByUpdatedAtDescIdDesc(Long userId);

    Optional<CoachConversation> findFirstByUserIdOrderByUpdatedAtDescIdDesc(Long userId);

    Optional<CoachConversation> findByIdAndUserId(Long id, Long userId);

    @Modifying
    @Query("DELETE FROM CoachConversation c WHERE c.user.id = :userId")
    void deleteByUserId(@Param("userId") Long userId);
}
