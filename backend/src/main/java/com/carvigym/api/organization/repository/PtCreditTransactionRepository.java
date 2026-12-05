package com.carvigym.api.organization.repository;

import com.carvigym.api.organization.entity.PtCreditTransaction;
import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.time.LocalDateTime;
import java.util.List;

public interface PtCreditTransactionRepository extends JpaRepository<PtCreditTransaction, Long> {

    @EntityGraph(attributePaths = {"pack", "actor"})
    List<PtCreditTransaction> findTop20ByOrganizationIdAndUserIdOrderByCreatedAtDesc(Long organizationId, Long userId);

    @EntityGraph(attributePaths = {"pack"})
    List<PtCreditTransaction> findByOrganizationIdAndTransactionTypeAndCreatedAtAfter(
            Long organizationId, String transactionType, LocalDateTime since);

    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("DELETE FROM PtCreditTransaction t WHERE t.organization.id = :orgId")
    void deleteByOrganizationId(@Param("orgId") Long orgId);
}
