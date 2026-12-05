package com.carvigym.api.chat.repository;

import com.carvigym.api.chat.entity.ChatMessage;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;

public interface ChatMessageRepository extends JpaRepository<ChatMessage, Long> {

    @EntityGraph(attributePaths = {"sender", "receiver"})
    @Query("SELECT m FROM ChatMessage m WHERE " +
            "(m.sender.id = :u1 AND m.receiver.id = :u2) OR " +
            "(m.sender.id = :u2 AND m.receiver.id = :u1) " +
            "ORDER BY m.createdAt DESC, m.id DESC")
    Page<ChatMessage> findConversation(@Param("u1") Long u1, @Param("u2") Long u2, Pageable pageable);

    @EntityGraph(attributePaths = {"sender", "receiver"})
    @Query("SELECT m FROM ChatMessage m WHERE m.id IN " +
            "(SELECT MAX(m2.id) FROM ChatMessage m2 WHERE m2.sender.id = :userId OR m2.receiver.id = :userId " +
            "GROUP BY CASE WHEN m2.sender.id = :userId THEN m2.receiver.id ELSE m2.sender.id END) " +
            "ORDER BY m.createdAt DESC, m.id DESC")
    List<ChatMessage> findLatestMessagesPerConversation(@Param("userId") Long userId);

    @Query("SELECT COUNT(m) FROM ChatMessage m WHERE m.sender.id = :senderId AND m.receiver.id = :receiverId AND m.isRead = false")
    int countUnread(@Param("senderId") Long senderId, @Param("receiverId") Long receiverId);

    @Query("SELECT m.sender.id, COUNT(m) FROM ChatMessage m " +
            "WHERE m.receiver.id = :receiverId AND m.isRead = false GROUP BY m.sender.id")
    List<Object[]> countUnreadBySender(@Param("receiverId") Long receiverId);

    @Modifying(flushAutomatically = true)
    @Query("UPDATE ChatMessage m SET m.isRead = true WHERE m.sender.id = :senderId AND m.receiver.id = :receiverId AND m.isRead = false")
    int markAsRead(@Param("senderId") Long senderId, @Param("receiverId") Long receiverId);
}
