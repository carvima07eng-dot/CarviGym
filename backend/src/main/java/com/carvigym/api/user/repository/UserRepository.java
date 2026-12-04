package com.carvigym.api.user.repository;

import com.carvigym.api.user.entity.User;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.time.LocalDateTime;
import java.util.Optional;

public interface UserRepository extends JpaRepository<User, Long> {

    Optional<User> findByUsername(String username);

    Optional<User> findByEmail(String email);

    boolean existsByUsername(String username);

    boolean existsByEmail(String email);

    long countByIsDemoFalse();

    @Query("SELECT u FROM User u WHERE u.isDemo = false AND (" +
            "LOWER(u.username) LIKE LOWER(CONCAT('%', :query, '%')) ESCAPE '\\' " +
            "OR LOWER(u.displayName) LIKE LOWER(CONCAT('%', :query, '%')) ESCAPE '\\')")
    Page<User> searchUsers(@Param("query") String query, Pageable pageable);

    @Modifying
    @Query("UPDATE User u SET u.isOnline = :online, u.lastSeen = :lastSeen WHERE u.id = :userId")
    void updateOnlineStatus(@Param("userId") Long userId,
                            @Param("online") boolean online,
                            @Param("lastSeen") LocalDateTime lastSeen);

    @Modifying
    @Query("UPDATE User u SET u.isOnline = false WHERE u.isOnline = true")
    void resetAllOnlineStatus();
}
