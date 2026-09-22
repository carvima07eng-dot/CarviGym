package com.carvigym.api.exercise.service;

import com.carvigym.api.common.exception.BadRequestException;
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

    public List<ExerciseDTO> getAllExercises(String search, MuscleGroup muscleGroup, Long userId) {
        Page<Exercise> exercises = exerciseRepository.findExercises(
                search, muscleGroup, userId, PageRequest.of(0, 200));
        return exercises.map(this::toDTO).getContent();
    }

    public ExerciseDTO getExercise(Long id) {
        Exercise exercise = exerciseRepository.findById(id)
                .orElseThrow(() -> new ResourceNotFoundException("Ejercicio no encontrado"));
        return toDTO(exercise);
    }

    @Transactional
    public ExerciseDTO createExercise(ExerciseCreateRequest request, User user) {
        if (exerciseRepository.existsByNameIgnoreCase(request.getName())) {
            throw new BadRequestException("Ya existe un ejercicio con ese nombre");
        }

        Exercise exercise = Exercise.builder()
                .name(request.getName())
                .muscleGroup(request.getMuscleGroup())
                .category(request.getCategory())
                .description(request.getDescription())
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
