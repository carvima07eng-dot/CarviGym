package com.carvigym.api.routine.service;

import com.carvigym.api.common.dto.PagedResponse;
import com.carvigym.api.common.exception.BadRequestException;
import com.carvigym.api.common.exception.ForbiddenException;
import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.common.util.PaginationUtils;
import com.carvigym.api.exercise.entity.Exercise;
import com.carvigym.api.exercise.repository.ExerciseRepository;
import com.carvigym.api.exercise.service.ExerciseService;
import com.carvigym.api.organization.entity.OrganizationRole;
import com.carvigym.api.organization.repository.OrganizationMemberRepository;
import com.carvigym.api.routine.dto.*;
import com.carvigym.api.routine.entity.Routine;
import com.carvigym.api.routine.entity.RoutineExercise;
import com.carvigym.api.routine.repository.RoutineRepository;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.workout.service.WorkoutService;
import lombok.RequiredArgsConstructor;
import org.springframework.data.domain.Page;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.ArrayList;
import java.util.EnumSet;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.function.Function;
import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
public class RoutineService {

    private static final Set<OrganizationRole> STAFF_ROLES =
            EnumSet.of(OrganizationRole.OWNER, OrganizationRole.ADMIN, OrganizationRole.COACH);
    private static final Set<OrganizationRole> ADMIN_ROLES =
            EnumSet.of(OrganizationRole.OWNER, OrganizationRole.ADMIN);

    private final RoutineRepository routineRepository;
    private final ExerciseRepository exerciseRepository;
    private final OrganizationMemberRepository organizationMemberRepository;

    @Transactional
    public RoutineDTO createRoutine(RoutineCreateRequest request, User user) {
        boolean isPublic = Boolean.TRUE.equals(request.getIsPublic());
        Routine routine = Routine.builder()
                .creator(user)
                .name(request.getName().trim())
                .description(request.getDescription() != null ? clamp(request.getDescription().trim(), 500) : null)
                .isPublic(isPublic)
                .isClubTemplate(false)
                .build();

        routine.setExercises(buildRoutineExercises(routine, request.getExercises(), user.getId(), isPublic));
        routine = routineRepository.save(routine);
        return toDTO(routine);
    }

    @Transactional(readOnly = true)
    public PagedResponse<RoutineDTO> getMyRoutines(Long userId, int page, int size) {
        Page<Routine> routines = routineRepository.findByCreatorIdAndIsClubTemplateFalseOrderByCreatedAtDesc(
                userId, PaginationUtils.of(page, size));
        List<RoutineDTO> content = routines.getContent().stream().map(RoutineService::toDTO).collect(Collectors.toList());
        return new PagedResponse<>(content, routines.getNumber(), routines.getSize(),
                routines.getTotalElements(), routines.getTotalPages(), routines.isLast());
    }

    @Transactional(readOnly = true)
    public RoutineDTO getRoutine(Long id, User user) {
        Routine routine = routineRepository.findById(id)
                .orElseThrow(() -> new ResourceNotFoundException("Rutina no encontrada"));
        boolean isClubTemplate = Boolean.TRUE.equals(routine.getIsClubTemplate()) && routine.getOrganization() != null;
        // Club templates belong to the club: a fired (LEFT) coach who originally created one must NOT retain read access
        boolean isOwner = !isClubTemplate && user != null && routine.getCreator().getId().equals(user.getId());
        boolean isClubMember = user != null
                && isClubTemplate
                && organizationMemberRepository.existsByOrganizationIdAndUserId(
                routine.getOrganization().getId(), user.getId());
        boolean isClubStaff = user != null && (
                (isClubTemplate
                        && organizationMemberRepository.existsActiveStaff(routine.getOrganization().getId(), user.getId(), STAFF_ROLES))
                || (routine.getAssignedByOrg() != null
                        && organizationMemberRepository.existsActiveStaff(routine.getAssignedByOrg().getId(), user.getId(), STAFF_ROLES))
        );
        if (!Boolean.TRUE.equals(routine.getIsPublic()) && !isOwner && !isClubMember && !isClubStaff) {
            throw new ForbiddenException("No tienes permiso para ver esta rutina");
        }
        return toDTO(routine);
    }

    @Transactional
    public RoutineDTO updateRoutine(Long id, RoutineCreateRequest request, User user) {
        Routine routine = routineRepository.findById(id)
                .orElseThrow(() -> new ResourceNotFoundException("Rutina no encontrada"));
        if (!canMutateRoutine(routine, user)) {
            throw new ForbiddenException("No puedes editar esta rutina");
        }

        routine.setName(request.getName().trim());
        routine.setDescription(request.getDescription() != null ? clamp(request.getDescription().trim(), 500) : null);
        if (request.getIsPublic() != null && !Boolean.TRUE.equals(routine.getIsClubTemplate())) {
            routine.setIsPublic(request.getIsPublic());
        }

        routine.getExercises().clear();
        routine.getExercises().addAll(buildRoutineExercises(
                routine, request.getExercises(), user.getId(),
                Boolean.TRUE.equals(routine.getIsPublic()) || Boolean.TRUE.equals(routine.getIsClubTemplate())));
        routine = routineRepository.save(routine);
        return toDTO(routine);
    }

    @Transactional
    public void deleteRoutine(Long id, User user) {
        Routine routine = routineRepository.findById(id)
                .orElseThrow(() -> new ResourceNotFoundException("Rutina no encontrada"));
        if (!canMutateRoutine(routine, user)) {
            throw new ForbiddenException("No puedes eliminar esta rutina");
        }
        routineRepository.delete(routine);
    }

    @Transactional
    public RoutineDTO importRoutine(Long id, User user) {
        Routine original = routineRepository.findById(id)
                .orElseThrow(() -> new ResourceNotFoundException("Rutina no encontrada"));
        boolean isClubTemplate = Boolean.TRUE.equals(original.getIsClubTemplate()) && original.getOrganization() != null;
        boolean isCreator = original.getCreator().getId().equals(user.getId());
        boolean isPersonalOwner = !isClubTemplate && isCreator;
        boolean isActiveClubMember = isClubTemplate
                && organizationMemberRepository.existsByOrganizationIdAndUserId(
                original.getOrganization().getId(), user.getId());
        if (!Boolean.TRUE.equals(original.getIsPublic()) && !isPersonalOwner && !isActiveClubMember) {
            throw new ForbiddenException("No puedes importar una rutina privada");
        }

        for (RoutineExercise re : original.getExercises()) {
            if (Boolean.TRUE.equals(re.getExercise().getArchived())) {
                throw new BadRequestException("La rutina contiene ejercicios archivados y no se puede importar");
            }
            boolean isDefault = Boolean.TRUE.equals(re.getExercise().getIsDefault());
            boolean ownedByUser = re.getExercise().getCreatedBy() != null
                    && re.getExercise().getCreatedBy().getId().equals(user.getId());
            if (!isDefault && !ownedByUser) {
                throw new ForbiddenException("No tienes acceso a uno de los ejercicios de la rutina");
            }
        }

        Routine copy = Routine.builder()
                .creator(user).name(original.getName()).description(original.getDescription())
                .sourceRoutine(original)
                .isPublic(false)
                .isClubTemplate(false)
                .build();

        List<RoutineExercise> exercises = original.getExercises().stream()
                .map(re -> RoutineExercise.builder()
                        .routine(copy).exercise(re.getExercise()).orderIndex(re.getOrderIndex())
                        .targetSets(re.getTargetSets()).targetReps(re.getTargetReps())
                        .targetWeight(re.getTargetWeight()).restSeconds(re.getRestSeconds())
                        .supersetGroup(re.getSupersetGroup())
                        .notes(re.getNotes()).build())
                .collect(Collectors.toList());
        copy.setExercises(exercises);
        Routine saved = routineRepository.save(copy);

        if (!isCreator) {
            routineRepository.incrementTimesImported(original.getId());
        }

        return toDTO(saved);
    }

    @Transactional(readOnly = true)
    public PagedResponse<RoutineDTO> getPublicRoutines(String search, int page, int size) {
        String searchPattern = ExerciseService.toEscapedLikePattern(search);
        Page<Routine> routines = routineRepository.findPublicRoutines(
                searchPattern, PaginationUtils.of(page, size));
        List<RoutineDTO> content = routines.getContent().stream().map(RoutineService::toDTO).collect(Collectors.toList());
        return new PagedResponse<>(content, routines.getNumber(), routines.getSize(),
                routines.getTotalElements(), routines.getTotalPages(), routines.isLast());
    }

    public List<RoutineExercise> buildRoutineExercises(Routine routine,
                                                       List<RoutineExerciseRequest> requests,
                                                       Long userId,
                                                       boolean catalogOnly) {
        if (requests == null || requests.isEmpty() || requests.size() > 40) {
            throw new BadRequestException("La rutina debe tener entre 1 y 40 ejercicios");
        }
        Set<Long> seenIds = new HashSet<>();
        for (RoutineExerciseRequest er : requests) {
            if (er.getExerciseId() == null || !seenIds.add(er.getExerciseId())) {
                throw new BadRequestException("No puedes repetir el mismo ejercicio dentro de una rutina");
            }
        }

        List<Long> ids = new ArrayList<>(seenIds);
        Map<Long, Exercise> exerciseMap = exerciseRepository.findAllById(ids).stream()
                .collect(Collectors.toMap(Exercise::getId, Function.identity()));

        List<RoutineExercise> result = new ArrayList<>();
        for (int i = 0; i < requests.size(); i++) {
            RoutineExerciseRequest er = requests.get(i);
            Exercise exercise = exerciseMap.get(er.getExerciseId());
            if (exercise == null) {
                throw new ResourceNotFoundException("Ejercicio no encontrado");
            }
            if (Boolean.TRUE.equals(exercise.getArchived())) {
                throw new BadRequestException("Uno de los ejercicios seleccionados ha sido archivado");
            }
            boolean isDefault = Boolean.TRUE.equals(exercise.getIsDefault());
            if (!isDefault && (exercise.getCreatedBy() == null || !exercise.getCreatedBy().getId().equals(userId))) {
                throw new ForbiddenException("No tienes acceso a uno de los ejercicios seleccionados");
            }
            if (catalogOnly && !isDefault) {
                throw new BadRequestException("Las rutinas públicas o plantillas del club solo pueden incluir ejercicios del catálogo");
            }
            String supersetGroup = WorkoutService.normalizeSupersetGroup(er.getSupersetGroup());
            result.add(RoutineExercise.builder()
                    .routine(routine).exercise(exercise).orderIndex(i)
                    .targetSets(er.getTargetSets()).targetReps(er.getTargetReps().trim())
                    .targetWeight(er.getTargetWeight())
                    .restSeconds(er.getRestSeconds() != null ? er.getRestSeconds() : 90)
                    .supersetGroup(supersetGroup)
                    .notes(er.getNotes()).build());
        }
        return result;
    }

    private boolean canMutateRoutine(Routine routine, User user) {
        if (user == null) {
            return false;
        }
        if (Boolean.TRUE.equals(routine.getIsClubTemplate()) && routine.getOrganization() != null) {
            Long orgId = routine.getOrganization().getId();
            if (organizationMemberRepository.existsActiveStaff(orgId, user.getId(), ADMIN_ROLES)) {
                return true;
            }
            return routine.getCreator().getId().equals(user.getId())
                    && organizationMemberRepository.existsActiveStaff(orgId, user.getId(), STAFF_ROLES);
        }
        return routine.getCreator().getId().equals(user.getId());
    }

    public static RoutineDTO toDTO(Routine r) {
        List<RoutineExerciseDTO> exercises = r.getExercises().stream()
                .map(re -> RoutineExerciseDTO.builder()
                        .id(re.getId()).exerciseId(re.getExercise().getId())
                        .exerciseName(re.getExercise().getName())
                        .muscleGroup(re.getExercise().getMuscleGroup().name())
                        .orderIndex(re.getOrderIndex()).targetSets(re.getTargetSets())
                        .targetReps(re.getTargetReps()).targetWeight(re.getTargetWeight())
                        .restSeconds(re.getRestSeconds())
                        .supersetGroup(re.getSupersetGroup())
                        .notes(re.getNotes()).build())
                .collect(Collectors.toList());

        User assignedBy = r.getAssignedByUser();
        String assignedByName = assignedBy == null ? null
                : (assignedBy.getDisplayName() != null && !assignedBy.getDisplayName().isBlank()
                ? assignedBy.getDisplayName() : assignedBy.getUsername());

        return RoutineDTO.builder()
                .id(r.getId())
                .creatorId(r.getCreator().getId())
                .creatorUsername(r.getCreator().getUsername())
                .name(r.getName())
                .description(r.getDescription())
                .isPublic(r.getIsPublic())
                .timesImported(r.getTimesImported())
                .createdAt(r.getCreatedAt())
                .assignedByUserId(assignedBy != null ? assignedBy.getId() : null)
                .assignedByName(assignedByName)
                .assignedByOrgId(r.getAssignedByOrg() != null ? r.getAssignedByOrg().getId() : null)
                .assignedByOrgName(r.getAssignedByOrg() != null ? r.getAssignedByOrg().getName() : null)
                .sourceRoutineId(r.getSourceRoutine() != null ? r.getSourceRoutine().getId() : null)
                .coachNote(r.getCoachNote())
                .targetDaysPerWeek(r.getTargetDaysPerWeek())
                .assignedAt(r.getAssignedAt())
                .organizationId(r.getOrganization() != null ? r.getOrganization().getId() : null)
                .isClubTemplate(Boolean.TRUE.equals(r.getIsClubTemplate()))
                .exercises(exercises)
                .build();
    }

    private static String clamp(String s, int max) {
        return s.length() <= max ? s : s.substring(0, max);
    }
}
