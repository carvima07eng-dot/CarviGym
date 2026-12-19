package com.carvigym.api.workout.repository;

import com.carvigym.api.workout.dto.ExerciseRecordsDTO;
import com.carvigym.api.workout.dto.ExerciseSessionHistoryDTO;
import com.carvigym.api.workout.dto.ExerciseSessionSetDTO;
import com.carvigym.api.workout.entity.SetType;
import lombok.RequiredArgsConstructor;
import org.springframework.jdbc.core.RowCallbackHandler;
import org.springframework.jdbc.core.namedparam.NamedParameterJdbcTemplate;
import org.springframework.stereotype.Repository;

import java.sql.ResultSet;
import java.sql.SQLException;
import java.time.LocalDateTime;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

@Repository
@RequiredArgsConstructor
public class ExerciseHistoryRepository {
    private final NamedParameterJdbcTemplate jdbc;

    // Rank complete workouts, then join back to the sets of only the latest N.
    // The global records are computed before applying the history limit.
    private static final String HISTORY = """
            SELECT h.*, w.notes AS workout_notes, s.id, s.set_number, s.weight, s.reps, s.rpe,
                   s.set_type, s.estimated1rm, s.superset_group, s.notes, s.verified, s.form_score
            FROM (
                SELECT totals.*,
                       ROW_NUMBER() OVER (PARTITION BY exercise_id ORDER BY finished_at DESC, workout_id DESC) AS position_no,
                       MAX(session_best) OVER (PARTITION BY exercise_id) AS lifetime_best,
                       FIRST_VALUE(workout_id) OVER winners AS ghost_id,
                       FIRST_VALUE(finished_at) OVER winners AS ghost_date,
                       FIRST_VALUE(volume_kg) OVER winners AS ghost_volume,
                       FIRST_VALUE(session_best) OVER winners AS ghost_best
                FROM (
                    SELECT ws.exercise_id, ws.workout_id, wo.finished_at,
                           SUM(CASE
                                 WHEN ws.set_type = 'WARMUP' THEN 0
                                 WHEN ws.weight > 0 THEN ws.weight * ws.reps
                                 ELSE ws.reps
                               END) AS volume_kg,
                           MAX(CASE
                                 WHEN ws.set_type = 'WARMUP' THEN NULL
                                 WHEN ws.weight > 0 THEN COALESCE(ws.estimated1rm, ws.weight * (1 + LEAST(ws.reps, 15) / 30.0))
                                 WHEN ws.weight = 0 AND ws.reps > 0 THEN COALESCE(NULLIF(ws.estimated1rm, 0), CAST(ws.reps AS DOUBLE PRECISION))
                                 ELSE ws.estimated1rm
                               END) AS session_best
                    FROM workouts wo JOIN workout_sets ws ON ws.workout_id = wo.id
                    WHERE wo.user_id = :userId AND wo.finished_at IS NOT NULL AND ws.exercise_id IN (:exerciseIds)
                    GROUP BY ws.exercise_id, ws.workout_id, wo.finished_at
                ) totals
                WINDOW winners AS (PARTITION BY exercise_id ORDER BY volume_kg DESC, finished_at DESC, workout_id DESC)
            ) h
            JOIN workouts w ON w.id = h.workout_id
            JOIN workout_sets s ON s.workout_id = h.workout_id AND s.exercise_id = h.exercise_id
            WHERE h.position_no <= :sessions
            ORDER BY h.exercise_id, h.position_no, s.set_number, s.completed_at, s.id
            """;

    public Map<Long, List<ExerciseSessionHistoryDTO>> findHistory(Long userId, List<Long> exerciseIds, int sessions) {
        Map<Long, List<ExerciseSessionHistoryDTO>> result = new LinkedHashMap<>();
        for (Long id : exerciseIds) result.put(id, new ArrayList<>());
        jdbc.query(HISTORY, Map.of("userId", userId, "exerciseIds", exerciseIds, "sessions", sessions),
                (RowCallbackHandler) row -> {
                    List<ExerciseSessionHistoryDTO> history = result.get(row.getLong("exercise_id"));
                    long workoutId = row.getLong("workout_id");
                    if (history.isEmpty() || history.getLast().getWorkoutId() != workoutId) {
                        history.add(readSession(row, workoutId, history.isEmpty()));
                    }
                    history.getLast().getSets().add(ExerciseSessionSetDTO.builder()
                            .id(row.getLong("id"))
                            .setNumber(row.getInt("set_number"))
                            .weight(row.getDouble("weight"))
                            .reps(row.getInt("reps"))
                            .rpe(row.getObject("rpe", Double.class))
                            .setType(SetType.valueOf(row.getString("set_type")))
                            .estimated1RM(row.getObject("estimated1rm", Double.class))
                            .supersetGroup(row.getString("superset_group"))
                            .notes(row.getString("notes"))
                            .verified(row.getBoolean("verified"))
                            .formScore(row.getObject("form_score", Integer.class))
                            .build());
                });
        return result;
    }

    private static ExerciseSessionHistoryDTO readSession(ResultSet row, long workoutId, boolean first) throws SQLException {
        Double best = row.getObject("session_best", Double.class);
        return ExerciseSessionHistoryDTO.builder()
                .workoutId(workoutId)
                .date(row.getObject("finished_at", LocalDateTime.class))
                .workoutNotes(row.getString("workout_notes"))
                .bestWorking1RM(best == null ? null : Math.round(best * 10.0) / 10.0)
                .workingVolume(Math.round(row.getDouble("volume_kg") * 10.0) / 10.0)
                .sets(new ArrayList<>())
                .records(first ? new ExerciseRecordsDTO(
                        row.getLong("ghost_id"),
                        row.getObject("ghost_date", LocalDateTime.class),
                        row.getDouble("ghost_volume"),
                        row.getObject("ghost_best", Double.class),
                        row.getObject("lifetime_best", Double.class)) : null)
                .build();
    }
}
