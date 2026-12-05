package com.carvigym.api.friends.repository;

import com.carvigym.api.friends.entity.Reminder;
import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;

public interface ReminderRepository extends JpaRepository<Reminder, Long> {
    @EntityGraph(attributePaths = "sender")
    List<Reminder> findByReceiverIdOrderByCreatedAtDesc(Long receiverId);
}
