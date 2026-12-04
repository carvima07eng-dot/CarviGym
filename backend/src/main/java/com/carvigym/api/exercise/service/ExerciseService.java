package com.carvigym.api.exercise.service;

import com.carvigym.api.common.exception.BadRequestException;
import com.carvigym.api.common.exception.ForbiddenException;
import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.exercise.dto.ExerciseCreateRequest;
import com.carvigym.api.exercise.dto.ExerciseDTO;
import com.carvigym.api.exercise.entity.Exercise;
import com.carvigym.api.exercise.entity.MuscleGroup;
import com.carvigym.api.exercise.repository.ExerciseRepository;
import com.carvigym.api.user.entity.User;
import lombok.RequiredArgsConstructor;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageRequest;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;

@Service
@RequiredArgsConstructor
public class ExerciseService {

    private final ExerciseRepository exerciseRepository;

    @Transactional(readOnly = true)
    public List<ExerciseDTO> getAllExercises(String search, MuscleGroup muscleGroup, Long userId) {
        String normalizedSearch = search != null && !search.isBlank() ? search.trim() : null;
        Page<Exercise> exercises = exerciseRepository.findExercises(
                normalizedSearch, muscleGroup, userId, PageRequest.of(0, 500));
        return exercises.map(this::toDTO).getContent();
    }

    @Transactional(readOnly = true)
    public ExerciseDTO getExercise(Long id, Long userId) {
        Exercise exercise = exerciseRepository.findById(id)
                .orElseThrow(() -> new ResourceNotFoundException("Ejercicio no encontrado"));
        if (!Boolean.TRUE.equals(exercise.getIsDefault())) {
            boolean isOwner = userId != null
                    && exercise.getCreatedBy() != null
                    && exercise.getCreatedBy().getId().equals(userId);
            if (!isOwner) {
                throw new ForbiddenException("No tienes acceso a este ejercicio");
            }
        }
        return toDTO(exercise);
    }

    @Transactional
    public ExerciseDTO createExercise(ExerciseCreateRequest request, User user) {
        String name = request.getName().trim();
        if (exerciseRepository.existsByNameIgnoreCase(name)) {
            throw new BadRequestException("Ya existe un ejercicio con ese nombre");
        }

        Exercise exercise = Exercise.builder()
                .name(name)
                .muscleGroup(request.getMuscleGroup())
                .category(request.getCategory())
                .description(request.getDescription() != null ? request.getDescription().trim() : null)
                .isDefault(false)
                .createdBy(user)
                .build();

        exercise = exerciseRepository.save(exercise);
        return toDTO(exercise);
    }

    public ExerciseDTO toDTO(Exercise exercise) {
        return ExerciseDTO.builder()
                .id(exercise.getId())
                .name(exercise.getName())
                .muscleGroup(exercise.getMuscleGroup())
                .category(exercise.getCategory())
                .description(exercise.getDescription())
                .imageUrl(exercise.getImageUrl())
                .isDefault(exercise.getIsDefault())
                .build();
    }
}
