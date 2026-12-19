package com.carvigym.api.user.repository;

import com.carvigym.api.user.entity.User;
import jakarta.persistence.LockModeType;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.time.LocalDateTime;
import java.util.Collection;
import java.util.Optional;

public interface UserRepository extends JpaRepository<User, Long> {

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT u FROM User u WHERE u.id = :id")
    Optional<User> findByIdForUpdate(@Param("id") Long id);

    Optional<User> findByUsername(String username);

    Optional<User> findByUsernameNormalized(String usernameNormalized);

    Optional<User> findByEmail(String email);

    boolean existsByUsername(String username);

    boolean existsByUsernameNormalized(String usernameNormalized);

    boolean existsByEmail(String email);

    long countByIsDemoFalse();

    @Query("SELECT u FROM User u WHERE u.isDemo = false " +
            "AND (u.id = :viewerId OR u.profileVisibility = 'PUBLIC' " +
            "OR (u.profileVisibility = 'FRIENDS_ONLY' AND :viewerId IS NOT NULL AND EXISTS (" +
            "SELECT 1 FROM Friendship f WHERE (f.user1.id = :viewerId AND f.user2.id = u.id) " +
            "OR (f.user2.id = :viewerId AND f.user1.id = u.id)))) " +
            "AND (LOWER(u.username) LIKE LOWER(CONCAT('%', :query, '%')) ESCAPE '\\' " +
            "OR LOWER(u.displayName) LIKE LOWER(CONCAT('%', :query, '%')) ESCAPE '\\')")
    Page<User> searchUsers(@Param("query") String query, @Param("viewerId") Long viewerId, Pageable pageable);

    @Query("SELECT u FROM User u WHERE u.isDemo = false AND u.id NOT IN :excludedIds " +
            "AND (u.id = :viewerId OR u.profileVisibility = 'PUBLIC' " +
            "OR (u.profileVisibility = 'FRIENDS_ONLY' AND :viewerId IS NOT NULL AND EXISTS (" +
            "SELECT 1 FROM Friendship f WHERE (f.user1.id = :viewerId AND f.user2.id = u.id) " +
            "OR (f.user2.id = :viewerId AND f.user1.id = u.id)))) " +
            "AND (LOWER(u.username) LIKE LOWER(CONCAT('%', :query, '%')) ESCAPE '\\' " +
            "OR LOWER(u.displayName) LIKE LOWER(CONCAT('%', :query, '%')) ESCAPE '\\')")
    Page<User> searchUsersExcluding(@Param("query") String query,
                                    @Param("excludedIds") Collection<Long> excludedIds,
                                    @Param("viewerId") Long viewerId,
                                    Pageable pageable);

    @Modifying
    @Query("UPDATE User u SET u.isOnline = :online, u.lastSeen = :lastSeen WHERE u.id = :userId")
    void updateOnlineStatus(@Param("userId") Long userId,
                            @Param("online") boolean online,
                            @Param("lastSeen") LocalDateTime lastSeen);

    @Modifying
    @Query("UPDATE User u SET u.lastSeen = :lastSeen WHERE u.id = :userId")
    void updateLastSeen(@Param("userId") Long userId,
                        @Param("lastSeen") LocalDateTime lastSeen);

    @Modifying
    @Query("UPDATE User u SET u.isOnline = false WHERE u.isOnline = true")
    void resetAllOnlineStatus();
}
