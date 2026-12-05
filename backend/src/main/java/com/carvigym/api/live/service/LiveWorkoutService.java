package com.carvigym.api.live.service;

import com.carvigym.api.common.exception.ForbiddenException;
import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.friends.repository.FriendshipRepository;
import com.carvigym.api.live.dto.LiveStatusDTO;
import com.carvigym.api.live.dto.LiveUpdateDTO;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.workout.dto.WorkoutSetDTO;
import com.carvigym.api.workout.entity.SetType;
import com.carvigym.api.workout.entity.Workout;
import com.carvigym.api.workout.entity.WorkoutSet;
import com.carvigym.api.workout.repository.WorkoutRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.messaging.simp.SimpMessagingTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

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

    @Transactional(readOnly = true)
    public LiveStatusDTO getLiveStatus(Long viewerId, Long userId) {
        if (!canWatch(viewerId, userId)) {
            throw new ForbiddenException("Solo tus amigos pueden ver tu entreno en directo");
        }
        Workout workout = workoutRepository.findActiveWorkout(userId)
                .orElseThrow(() -> new ResourceNotFoundException("No hay entrenamiento activo"));
        if (!viewerId.equals(userId) && !Boolean.TRUE.equals(workout.getIsLive())) {
            throw new ResourceNotFoundException("No hay entrenamiento en directo");
        }
        return buildStatus(workout);
    }

    @Transactional(readOnly = true)
    public LiveStatusDTO getLiveStatus(Long userId) {
        Workout workout = workoutRepository.findActiveWorkout(userId)
                .orElseThrow(() -> new ResourceNotFoundException("No hay entrenamiento activo"));
        return buildStatus(workout);
    }

    public LiveUpdateDTO buildSetAddedUpdate(Workout workout, WorkoutSet set, User user) {
        return buildSetEventUpdate("SET_ADDED", workout, set, user);
    }

    public LiveUpdateDTO buildSetUpdatedUpdate(Workout workout, WorkoutSet set, User user) {
        return buildSetEventUpdate("SET_UPDATED", workout, set, user);
    }

    public LiveUpdateDTO buildSetDeletedUpdate(Workout workout, WorkoutSet set, User user) {
        return buildSetEventUpdate("SET_DELETED", workout, set, user);
    }

    private LiveUpdateDTO buildSetEventUpdate(String eventType, Workout workout, WorkoutSet set, User user) {
        LiveUpdateDTO update = new LiveUpdateDTO();
        update.setType(eventType);
        update.setWorkoutId(workout.getId());
        update.setUserId(user.getId());
        update.setUsername(user.getUsername());
        update.setExerciseId(set.getExercise().getId());
        update.setExerciseName(set.getExercise().getName());
        update.setWeight(set.getWeight());
        update.setReps(set.getReps());
        update.setRpe(set.getRpe());
        update.setSetType(set.getSetType() != null ? set.getSetType() : SetType.NORMAL);
        update.setSupersetGroup(set.getSupersetGroup());
        update.setNotes(set.getNotes());
        update.setEstimated1RM(set.getEstimated1RM());
        update.setElapsedSeconds(Math.max(0, Duration.between(workout.getStartedAt(), LocalDateTime.now()).getSeconds()));
        update.setTotalVolume(workingVolumeOf(workout));
        return update;
    }

    public LiveUpdateDTO buildWorkoutFinishedUpdate(Workout workout, User user) {
        LiveUpdateDTO update = new LiveUpdateDTO();
        update.setType("WORKOUT_FINISHED");
        update.setWorkoutId(workout.getId());
        update.setUserId(user.getId());
        update.setUsername(user.getUsername());
        update.setTotalVolume(workingVolumeOf(workout));
        int minutes = workout.getDurationMinutes() != null ? workout.getDurationMinutes() : 0;
        update.setElapsedSeconds(minutes * 60L);
        return update;
    }

    public void sendUpdate(Long userId, LiveUpdateDTO update) {
        messagingTemplate.convertAndSend("/topic/live/" + userId, update);
    }

    public void broadcastSetAdded(Workout workout, WorkoutSet set) {
        User owner = workout.getUser();
        sendUpdate(owner.getId(), buildSetAddedUpdate(workout, set, owner));
    }

    public void broadcastWorkoutFinished(Workout workout) {
        User owner = workout.getUser();
        sendUpdate(owner.getId(), buildWorkoutFinishedUpdate(workout, owner));
    }

    private LiveStatusDTO buildStatus(Workout workout) {
        long elapsed = Math.max(0, Duration.between(workout.getStartedAt(), LocalDateTime.now()).getSeconds());
        List<WorkoutSetDTO> recentSets = workout.getSets().stream()
                .sorted((a, b) -> b.getCompletedAt().compareTo(a.getCompletedAt()))
                .limit(5)
                .map(s -> WorkoutSetDTO.builder()
                        .id(s.getId()).exerciseId(s.getExercise().getId())
                        .exerciseName(s.getExercise().getName())
                        .muscleGroup(s.getExercise().getMuscleGroup().name())
                        .setNumber(s.getSetNumber()).weight(s.getWeight())
                        .reps(s.getReps()).rpe(s.getRpe())
                        .setType(s.getSetType() != null ? s.getSetType() : SetType.NORMAL)
                        .supersetGroup(s.getSupersetGroup())
                        .notes(s.getNotes())
                        .estimated1RM(s.getEstimated1RM())
                        .formScore(s.getFormScore()).verified(Boolean.TRUE.equals(s.getVerified()))
                        .avgVelocity(s.getAvgVelocity()).formFeedback(s.getFormFeedback())
                        .completedAt(s.getCompletedAt()).build())
                .collect(Collectors.toList());

        double volume = workingVolumeOf(workout);

        return LiveStatusDTO.builder()
                .workoutId(workout.getId()).userId(workout.getUser().getId())
                .username(workout.getUser().getUsername())
                .startedAt(workout.getStartedAt()).elapsedSeconds(elapsed)
                .totalSets(workout.getSets().size())
                .totalVolume(volume).recentSets(recentSets).build();
    }

    private static double workingVolumeOf(Workout workout) {
        if (workout.getTotalVolume() != null) {
            return workout.getTotalVolume();
        }
        return workout.getSets().stream()
                .filter(WorkoutSet::isWorkingSet)
                .mapToDouble(s -> s.getWeight() * s.getReps())
                .sum();
    }
}
