package com.carvigym.api.live.service;

import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.friends.repository.FriendshipRepository;
import com.carvigym.api.live.dto.LiveStatusDTO;
import com.carvigym.api.live.dto.LiveUpdateDTO;
import com.carvigym.api.workout.dto.WorkoutSetDTO;
import com.carvigym.api.workout.entity.Workout;
import com.carvigym.api.workout.entity.WorkoutSet;
import com.carvigym.api.workout.repository.WorkoutRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.messaging.simp.SimpMessagingTemplate;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.stereotype.Service;

import java.time.Duration;
import java.time.LocalDateTime;
import java.util.List;
import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
public class LiveWorkoutService {

    private final WorkoutRepository workoutRepository;
    private final SimpMessagingTemplate messagingTemplate;
    private final FriendshipRepository friendshipRepository;

    public boolean canWatch(Long viewerId, Long userId) {
        return viewerId.equals(userId) || friendshipRepository.areFriends(viewerId, userId);
    }

    public LiveStatusDTO getLiveStatus(Long viewerId, Long userId) {
        if (!canWatch(viewerId, userId)) {
            throw new AccessDeniedException("Solo tus amigos pueden ver tu entreno en directo");
        }
        return getLiveStatus(userId);
    }

    public LiveStatusDTO getLiveStatus(Long userId) {
        Workout workout = workoutRepository.findActiveWorkout(userId)
                .orElseThrow(() -> new ResourceNotFoundException("No hay entrenamiento activo"));
        return buildStatus(workout);
    }

    public void broadcastSetAdded(Workout workout, WorkoutSet set) {
        LiveUpdateDTO update = new LiveUpdateDTO();
        update.setType("SET_ADDED");
        update.setWorkoutId(workout.getId());
        update.setUserId(workout.getUser().getId());
        update.setUsername(workout.getUser().getUsername());
        update.setExerciseId(set.getExercise().getId());
        update.setExerciseName(set.getExercise().getName());
        update.setWeight(set.getWeight());
        update.setReps(set.getReps());
        update.setEstimated1RM(set.getEstimated1RM());
        update.setElapsedSeconds(Duration.between(workout.getStartedAt(), LocalDateTime.now()).getSeconds());
        update.setTotalVolume(workout.getTotalVolume());

        messagingTemplate.convertAndSend("/topic/live/" + workout.getUser().getId(), update);
    }

    public void broadcastWorkoutFinished(Workout workout) {
        LiveUpdateDTO update = new LiveUpdateDTO();
        update.setType("WORKOUT_FINISHED");
        update.setWorkoutId(workout.getId());
        update.setUserId(workout.getUser().getId());
        update.setUsername(workout.getUser().getUsername());
        update.setTotalVolume(workout.getTotalVolume());
        update.setElapsedSeconds((long) (workout.getDurationMinutes() * 60));

        messagingTemplate.convertAndSend("/topic/live/" + workout.getUser().getId(), update);
    }

    private LiveStatusDTO buildStatus(Workout workout) {
        long elapsed = Duration.between(workout.getStartedAt(), LocalDateTime.now()).getSeconds();
        List<WorkoutSetDTO> recentSets = workout.getSets().stream()
                .sorted((a, b) -> b.getCompletedAt().compareTo(a.getCompletedAt()))
                .limit(5)
                .map(s -> WorkoutSetDTO.builder()
                        .id(s.getId()).exerciseId(s.getExercise().getId())
                        .exerciseName(s.getExercise().getName())
                        .setNumber(s.getSetNumber()).weight(s.getWeight())
                        .reps(s.getReps()).rpe(s.getRpe()).estimated1RM(s.getEstimated1RM())
                        .completedAt(s.getCompletedAt()).build())
                .collect(Collectors.toList());

        return LiveStatusDTO.builder()
                .workoutId(workout.getId()).userId(workout.getUser().getId())
                .username(workout.getUser().getUsername())
                .startedAt(workout.getStartedAt()).elapsedSeconds(elapsed)
                .totalSets(workout.getSets().size())
                .totalVolume(workout.getTotalVolume()).recentSets(recentSets).build();
    }
}
