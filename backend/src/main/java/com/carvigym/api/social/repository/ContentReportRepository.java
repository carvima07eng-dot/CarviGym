package com.carvigym.api.social.repository;

import com.carvigym.api.social.entity.ContentReport;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;

public interface ContentReportRepository extends JpaRepository<ContentReport, Long> {

    boolean existsByReporterIdAndTargetTypeAndTargetIdAndStatus(
            Long reporterId, String targetType, Long targetId, String status);

    List<ContentReport> findByReporterIdOrderByCreatedAtDesc(Long reporterId);
}
