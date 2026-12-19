package com.carvigym.api.workout.repository;

import com.carvigym.api.common.exception.BadRequestException;
import com.carvigym.api.workout.dto.WorkoutSetCreateRequest;
import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.ObjectMapper;
import lombok.RequiredArgsConstructor;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.HexFormat;
import java.util.Optional;

/**
 * Runs in the same transaction as the insert, under the parent workout's write lock.
 * The receipt survives an explicit set deletion but is removed with its workout.
 */
@Repository
@RequiredArgsConstructor
public class WorkoutSetOperations {
    private final JdbcTemplate jdbc;
    private final ObjectMapper json;

    public Optional<Long> lookup(Long workoutId, WorkoutSetCreateRequest request) {
        return jdbc.query("""
                select request_hash, set_id from workout_set_operations
                where workout_id = ? and operation_id = ?
                """, (rs, row) -> {
            if (!rs.getString(1).equals(hash(request))) {
                throw new BadRequestException("La operación ya se usó para otra serie");
            }
            Long setId = rs.getObject(2, Long.class);
            if (setId == null) {
                throw new BadRequestException("La serie ya se eliminó");
            }
            return setId;
        }, workoutId, request.getOperationId()).stream().findFirst();
    }

    public void record(Long workoutId, WorkoutSetCreateRequest request, Long setId) {
        jdbc.update("""
                insert into workout_set_operations (workout_id, operation_id, request_hash, set_id)
                values (?, ?, ?, ?)
                """, workoutId, request.getOperationId(), hash(request), setId);
    }

    private String hash(WorkoutSetCreateRequest request) {
        try {
            byte[] digest = MessageDigest.getInstance("SHA-256").digest(json.writeValueAsBytes(request));
            return HexFormat.of().formatHex(digest);
        } catch (JsonProcessingException | NoSuchAlgorithmException e) {
            throw new IllegalStateException("No se pudo identificar la serie", e);
        }
    }
}
