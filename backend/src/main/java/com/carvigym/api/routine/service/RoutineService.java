package com.carvigym.api.routine.service;

import com.carvigym.api.common.dto.PagedResponse;
import com.carvigym.api.common.exception.BadRequestException;
import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.exercise.entity.Exercise;
import com.carvigym.api.exercise.repository.ExerciseRepository;
import com.carvigym.api.routine.dto.*;
import com.carvigym.api.routine.entity.Routine;
import com.carvigym.api.routine.entity.RoutineExercise;
import com.carvigym.api.routine.repository.RoutineRepository;
import com.carvigym.api.user.entity.User;
import lombok.RequiredArgsConstructor;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageRequest;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.ArrayList;
import java.util.List;
import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
public class RoutineService {

    private final RoutineRepository routineRepository;
    private final ExerciseRepository exerciseRepository;

    @Transactional
    public RoutineDTO createRoutine(RoutineCreateRequest request, User user) {
        Routine routine = Routine.builder()
                .creator(user).name(request.getName()).description(request.getDescription())
                .isPublic(request.getIsPublic() != null && request.getIsPublic()).build();

        List<RoutineExercise> exercises = new ArrayList<>();
        for (int i = 0; i < request.getExercises().size(); i++) {
            RoutineExerciseRequest er = request.getExercises().get(i);
            Exercise exercise = exerciseRepository.findById(er.getExerciseId())
                    .orElseThrow(() -> new ResourceNotFoundException("Ejercicio no encontrado"));
            exercises.add(RoutineExercise.builder()
                    .routine(routine).exercise(exercise).orderIndex(i)
                    .targetSets(er.getTargetSets()).targetReps(er.getTargetReps())
                    .targetWeight(er.getTargetWeight())
                    .restSeconds(er.getRestSeconds() != null ? er.getRestSeconds() : 90)
                    .notes(er.getNotes()).build());
        }
        routine.setExercises(exercises);
        routine = routineRepository.save(routine);
        return toDTO(routine);
    }

    public PagedResponse<RoutineDTO> getMyRoutines(Long userId, int page, int size) {
        Page<Routine> routines = routineRepository.findByCreatorIdOrderByCreatedAtDesc(userId, PageRequest.of(page, size));
        List<RoutineDTO> content = routines.getContent().stream().map(this::toDTO).collect(Collectors.toList());
        return new PagedResponse<>(content, routines.getNumber(), routines.getSize(),
                routines.getTotalElements(), routines.getTotalPages(), routines.isLast());
    }

    public RoutineDTO getRoutine(Long id) {
        Routine routine = routineRepository.findById(id)
                .orElseThrow(() -> new ResourceNotFoundException("Rutina no encontrada"));
        return toDTO(routine);
    }

    @Transactional
    public RoutineDTO updateRoutine(Long id, RoutineCreateRequest request, User user) {
        Routine routine = routineRepository.findById(id)
                .orElseThrow(() -> new ResourceNotFoundException("Rutina no encontrada"));
        if (!routine.getCreator().getId().equals(user.getId()))
            throw new BadRequestException("No puedes editar esta rutina");

        routine.setName(request.getName());
        routine.setDescription(request.getDescription());
        if (request.getIsPublic() != null) routine.setIsPublic(request.getIsPublic());

        routine.getExercises().clear();
        for (int i = 0; i < request.getExercises().size(); i++) {
            RoutineExerciseRequest er = request.getExercises().get(i);
            Exercise exercise = exerciseRepository.findById(er.getExerciseId())
                    .orElseThrow(() -> new ResourceNotFoundException("Ejercicio no encontrado"));
            routine.getExercises().add(RoutineExercise.builder()
                    .routine(routine).exercise(exercise).orderIndex(i)
                    .targetSets(er.getTargetSets()).targetReps(er.getTargetReps())
                    .targetWeight(er.getTargetWeight())
                    .restSeconds(er.getRestSeconds() != null ? er.getRestSeconds() : 90)
                    .notes(er.getNotes()).build());
        }
        routine = routineRepository.save(routine);
        return toDTO(routine);
    }

    @Transactional
    public void deleteRoutine(Long id, User user) {
        Routine routine = routineRepository.findById(id)
                .orElseThrow(() -> new ResourceNotFoundException("Rutina no encontrada"));
        if (!routine.getCreator().getId().equals(user.getId()))
            throw new BadRequestException("No puedes eliminar esta rutina");
        routineRepository.delete(routine);
    }

    @Transactional
    public RoutineDTO importRoutine(Long id, User user) {
        Routine original = routineRepository.findById(id)
                .orElseThrow(() -> new ResourceNotFoundException("Rutina no encontrada"));

        Routine copy = Routine.builder()
                .creator(user).name(original.getName()).description(original.getDescription())
                .isPublic(false).build();

        List<RoutineExercise> exercises = original.getExercises().stream()
                .map(re -> RoutineExercise.builder()
                        .routine(copy).exercise(re.getExercise()).orderIndex(re.getOrderIndex())
                        .targetSets(re.getTargetSets()).targetReps(re.getTargetReps())
                        .targetWeight(re.getTargetWeight()).restSeconds(re.getRestSeconds())
                        .notes(re.getNotes()).build())
                .collect(Collectors.toList());
        copy.setExercises(exercises);
        Routine saved = routineRepository.save(copy);

        original.setTimesImported(original.getTimesImported() + 1);
        routineRepository.save(original);

        return toDTO(saved);
    }

    public PagedResponse<RoutineDTO> getPublicRoutines(String search, int page, int size) {
        Page<Routine> routines = routineRepository.findPublicRoutines(search, PageRequest.of(page, size));
        List<RoutineDTO> content = routines.getContent().stream().map(this::toDTO).collect(Collectors.toList());
        return new PagedResponse<>(content, routines.getNumber(), routines.getSize(),
                routines.getTotalElements(), routines.getTotalPages(), routines.isLast());
    }

    private RoutineDTO toDTO(Routine r) {
        List<RoutineExerciseDTO> exercises = r.getExercises().stream()
                .map(re -> RoutineExerciseDTO.builder()
                        .id(re.getId()).exerciseId(re.getExercise().getId())
                        .exerciseName(re.getExercise().getName())
                        .muscleGroup(re.getExercise().getMuscleGroup().name())
                        .orderIndex(re.getOrderIndex()).targetSets(re.getTargetSets())
                        .targetReps(re.getTargetReps()).targetWeight(re.getTargetWeight())
                        .restSeconds(re.getRestSeconds()).notes(re.getNotes()).build())
                .collect(Collectors.toList());

        return RoutineDTO.builder()
                .id(r.getId()).creatorId(r.getCreator().getId())
                .creatorUsername(r.getCreator().getUsername())
                .name(r.getName()).description(r.getDescription())
                .isPublic(r.getIsPublic()).timesImported(r.getTimesImported())
                .createdAt(r.getCreatedAt()).exercises(exercises).build();
    }
}
