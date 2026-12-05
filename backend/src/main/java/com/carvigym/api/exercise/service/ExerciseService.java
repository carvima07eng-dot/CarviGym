package com.carvigym.api.exercise.service;

import com.carvigym.api.common.exception.BadRequestException;
import com.carvigym.api.common.exception.ForbiddenException;
import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.exercise.dto.ExerciseCreateRequest;
import com.carvigym.api.exercise.dto.ExerciseDTO;
import com.carvigym.api.exercise.dto.ExerciseUpdateRequest;
import com.carvigym.api.exercise.entity.Difficulty;
import com.carvigym.api.exercise.entity.Equipment;
import com.carvigym.api.exercise.entity.Exercise;
import com.carvigym.api.exercise.entity.MuscleGroup;
import com.carvigym.api.exercise.entity.UserFavoriteExercise;
import com.carvigym.api.exercise.repository.ExerciseRepository;
import com.carvigym.api.exercise.repository.UserFavoriteExerciseRepository;
import com.carvigym.api.user.entity.User;
import lombok.RequiredArgsConstructor;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageRequest;
import org.springframework.stereotype.Service;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.TransactionDefinition;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionTemplate;

import java.time.LocalDateTime;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Set;

@Service
@RequiredArgsConstructor
public class ExerciseService {

    private final ExerciseRepository exerciseRepository;
    private final UserFavoriteExerciseRepository favoriteRepository;
    private final PlatformTransactionManager transactionManager;

    @Transactional(readOnly = true)
    public List<ExerciseDTO> getAllExercises(String search, MuscleGroup muscleGroup, Long userId) {
        return getAllExercises(search, muscleGroup, null, null, false, false, userId);
    }

    @Transactional(readOnly = true)
    public List<ExerciseDTO> getAllExercises(String search,
                                             MuscleGroup muscleGroup,
                                             Equipment equipment,
                                             Difficulty difficulty,
                                             Boolean favoritesOnly,
                                             Boolean onlyCustom,
                                             Long userId) {
        boolean customOnly = Boolean.TRUE.equals(onlyCustom);
        boolean favsOnly = Boolean.TRUE.equals(favoritesOnly);
        Long effectiveUserId = (userId != null && userId > 0L) ? userId : null;

        if ((customOnly || favsOnly) && effectiveUserId == null) {
            return List.of();
        }

        Set<Long> favoriteIds = effectiveUserId != null
                ? new HashSet<>(favoriteRepository.findFavoriteExerciseIdsByUserId(effectiveUserId))
                : Set.of();

        if (favsOnly && favoriteIds.isEmpty()) {
            return List.of();
        }

        String searchPattern = toEscapedLikePattern(search);
        Page<Exercise> page = exerciseRepository.findExercisesFiltered(
                searchPattern, muscleGroup, equipment, difficulty, favsOnly, customOnly, effectiveUserId, PageRequest.of(0, 500));

        return page.getContent().stream()
                .map(e -> toDTO(e, favsOnly || favoriteIds.contains(e.getId())))
                .toList();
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
        boolean isFav = userId != null && userId > 0L
                && favoriteRepository.existsByUserIdAndExerciseId(userId, exercise.getId());
        return toDTO(exercise, isFav);
    }

    @Transactional
    public ExerciseDTO createExercise(ExerciseCreateRequest request, User user) {
        String name = request.getName().trim();
        if (exerciseRepository.existsConflictingNameForUser(name, user.getId(), null)) {
            throw new BadRequestException("Ya existe un ejercicio con ese nombre");
        }

        Exercise exercise = Exercise.builder()
                .name(name)
                .muscleGroup(request.getMuscleGroup())
                .category(request.getCategory())
                .description(trimOrNull(request.getDescription()))
                .equipment(request.getEquipment() != null ? request.getEquipment() : Equipment.OTHER)
                .difficulty(request.getDifficulty() != null ? request.getDifficulty() : Difficulty.INTERMEDIATE)
                .movementPattern(request.getMovementPattern())
                .defaultRestSeconds(request.getDefaultRestSeconds())
                .archived(false)
                .isDefault(false)
                .createdBy(user)
                .build();

        try {
            exercise = exerciseRepository.saveAndFlush(exercise);
        } catch (DataIntegrityViolationException ex) {
            throw new BadRequestException("Ya existe un ejercicio con ese nombre");
        }
        return toDTO(exercise, false);
    }

    @Transactional
    public ExerciseDTO updateExercise(Long id, ExerciseUpdateRequest request, User user) {
        Exercise exercise = exerciseRepository.findById(id)
                .orElseThrow(() -> new ResourceNotFoundException("Ejercicio no encontrado"));
        requireCustomOwner(exercise, user);
        if (Boolean.TRUE.equals(exercise.getArchived())) {
            throw new ResourceNotFoundException("Ejercicio no encontrado");
        }

        String name = request.getName().trim();
        if (exerciseRepository.existsConflictingNameForUser(name, user.getId(), id)) {
            throw new BadRequestException("Ya existe un ejercicio con ese nombre");
        }

        exercise.setName(name);
        exercise.setMuscleGroup(request.getMuscleGroup());
        exercise.setCategory(request.getCategory());
        exercise.setDescription(trimOrNull(request.getDescription()));
        if (request.getEquipment() != null) {
            exercise.setEquipment(request.getEquipment());
        }
        if (request.getDifficulty() != null) {
            exercise.setDifficulty(request.getDifficulty());
        }
        exercise.setMovementPattern(request.getMovementPattern());
        exercise.setDefaultRestSeconds(request.getDefaultRestSeconds());

        try {
            exercise = exerciseRepository.saveAndFlush(exercise);
        } catch (DataIntegrityViolationException ex) {
            throw new BadRequestException("Ya existe un ejercicio con ese nombre");
        }
        boolean isFav = favoriteRepository.existsByUserIdAndExerciseId(user.getId(), exercise.getId());
        return toDTO(exercise, isFav);
    }

    @Transactional
    public void deleteExercise(Long id, User user) {
        Exercise exercise = exerciseRepository.findById(id)
                .orElseThrow(() -> new ResourceNotFoundException("Ejercicio no encontrado"));
        requireCustomOwner(exercise, user);
        if (Boolean.TRUE.equals(exercise.getArchived())) {
            return;
        }
        favoriteRepository.deleteByExerciseId(id);
        if (exerciseRepository.isExerciseReferenced(id)) {
            exercise.setArchived(true);
            exerciseRepository.saveAndFlush(exercise);
        } else {
            exerciseRepository.delete(exercise);
            exerciseRepository.flush();
        }
    }

    /**
     * Idempotent under concurrent double-favorite: handles unique-constraint violation OUTSIDE the
     * transaction boundary so PostgreSQL/Hibernate never fail commit with UnexpectedRollbackException.
     */
    public ExerciseDTO addFavorite(Long id, User user) {
        TransactionTemplate tx = new TransactionTemplate(transactionManager);
        tx.setPropagationBehavior(TransactionDefinition.PROPAGATION_REQUIRED);
        try {
            return tx.execute(status -> {
                Exercise exercise = exerciseRepository.findById(id)
                        .orElseThrow(() -> new ResourceNotFoundException("Ejercicio no encontrado"));
                if (Boolean.TRUE.equals(exercise.getArchived())) {
                    throw new ResourceNotFoundException("Ejercicio no encontrado");
                }
                if (!Boolean.TRUE.equals(exercise.getIsDefault())
                        && (exercise.getCreatedBy() == null || !exercise.getCreatedBy().getId().equals(user.getId()))) {
                    throw new ForbiddenException("No tienes acceso a este ejercicio");
                }
                if (!favoriteRepository.existsByUserIdAndExerciseId(user.getId(), id)) {
                    favoriteRepository.saveAndFlush(UserFavoriteExercise.builder()
                            .user(user)
                            .exercise(exercise)
                            .createdAt(LocalDateTime.now())
                            .build());
                }
                return toDTO(exercise, true);
            });
        } catch (DataIntegrityViolationException ex) {
            // Concurrent duplicate insert rolled back cleanly; confirm favorite now exists and return DTO
            TransactionTemplate readTx = new TransactionTemplate(transactionManager);
            readTx.setReadOnly(true);
            return readTx.execute(status -> {
                Exercise exercise = exerciseRepository.findById(id)
                        .orElseThrow(() -> new ResourceNotFoundException("Ejercicio no encontrado"));
                return toDTO(exercise, true);
            });
        }
    }

    @Transactional
    public void removeFavorite(Long id, User user) {
        favoriteRepository.deleteByUserIdAndExerciseId(user.getId(), id);
    }

    private static void requireCustomOwner(Exercise exercise, User user) {
        if (Boolean.TRUE.equals(exercise.getIsDefault())
                || exercise.getCreatedBy() == null
                || !exercise.getCreatedBy().getId().equals(user.getId())) {
            throw new ForbiddenException("Solo puedes modificar o eliminar tus propios ejercicios personalizados");
        }
    }

    private static String trimOrNull(String value) {
        if (value == null) return null;
        String trimmed = value.trim();
        return trimmed.isEmpty() ? null : trimmed;
    }

    public static String toEscapedLikePattern(String search) {
        if (search == null || search.isBlank()) {
            return null;
        }
        String escaped = search.trim()
                .toLowerCase(Locale.ROOT)
                .replace("!", "!!")
                .replace("%", "!%")
                .replace("_", "!_");
        return "%" + escaped + "%";
    }

    public ExerciseDTO toDTO(Exercise exercise) {
        return toDTO(exercise, false);
    }

    public ExerciseDTO toDTO(Exercise exercise, boolean isFavorite) {
        return ExerciseDTO.builder()
                .id(exercise.getId())
                .name(exercise.getName())
                .muscleGroup(exercise.getMuscleGroup())
                .category(exercise.getCategory())
                .description(exercise.getDescription())
                .imageUrl(exercise.getImageUrl())
                .equipment(exercise.getEquipment())
                .difficulty(exercise.getDifficulty())
                .movementPattern(exercise.getMovementPattern())
                .defaultRestSeconds(exercise.getDefaultRestSeconds())
                .isDefault(exercise.getIsDefault())
                .isFavorite(isFavorite)
                .archived(Boolean.TRUE.equals(exercise.getArchived()))
                .build();
    }
}
