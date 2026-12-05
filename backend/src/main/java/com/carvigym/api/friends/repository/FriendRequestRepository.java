package com.carvigym.api.friends.repository;

import com.carvigym.api.friends.entity.FriendRequest;
import com.carvigym.api.friends.entity.FriendRequestStatus;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;
import java.util.Optional;

public interface FriendRequestRepository extends JpaRepository<FriendRequest, Long> {
    List<FriendRequest> findByReceiverIdAndStatus(Long receiverId, FriendRequestStatus status);
    Optional<FriendRequest> findBySenderIdAndReceiverId(Long senderId, Long receiverId);
    boolean existsBySenderIdAndReceiverIdAndStatus(Long senderId, Long receiverId, FriendRequestStatus status);

    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("DELETE FROM FriendRequest fr WHERE (fr.sender.id = :u1 AND fr.receiver.id = :u2) OR (fr.sender.id = :u2 AND fr.receiver.id = :u1)")
    void deleteAllBetween(@Param("u1") Long u1, @Param("u2") Long u2);
}
