package com.carvigym.api.coach.repository;

import com.carvigym.api.coach.entity.CoachMessage;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;

public interface CoachMessageRepository extends JpaRepository<CoachMessage, Long> {

    /** Newest first; callers reverse for chronological order. */
    List<CoachMessage> findByConversationIdOrderByCreatedAtDescIdDesc(Long conversationId, Pageable pageable);

    @Modifying
    @Query("DELETE FROM CoachMessage m WHERE m.conversation.id = :conversationId")
    void deleteByConversationId(@Param("conversationId") Long conversationId);

    @Modifying
    @Query("DELETE FROM CoachMessage m WHERE m.user.id = :userId")
    void deleteByUserId(@Param("userId") Long userId);
}
