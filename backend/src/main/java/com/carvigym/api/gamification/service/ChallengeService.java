package com.carvigym.api.gamification.service;

import com.carvigym.api.common.exception.BadRequestException;
import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.exercise.entity.Exercise;
import com.carvigym.api.exercise.entity.MuscleGroup;
import com.carvigym.api.exercise.repository.ExerciseRepository;
import com.carvigym.api.gamification.dto.ChallengeCreateRequest;
import com.carvigym.api.gamification.dto.ChallengeDTO;
import com.carvigym.api.gamification.dto.ChallengeLeaderboardDTO;
import com.carvigym.api.gamification.entity.*;
import com.carvigym.api.gamification.repository.ChallengeParticipantRepository;
import com.carvigym.api.gamification.repository.ChallengeRepository;
import com.carvigym.api.user.entity.User;
import lombok.RequiredArgsConstructor;
import com.carvigym.api.workout.entity.Workout;
import com.carvigym.api.workout.entity.WorkoutSet;
import lombok.extern.slf4j.Slf4j;
import org.springframework.boot.context.event.ApplicationReadyEvent;
import org.springframework.context.event.EventListener;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.ArrayList;
import java.util.List;
import java.util.Random;
import java.util.Set;
import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
@Slf4j
public class ChallengeService {

    public static final String METRIC_MAX_WEIGHT = "max_weight";
    public static final String METRIC_TOTAL_VOLUME = "total_volume";
    public static final String METRIC_TOTAL_WORKOUTS = "total_workouts";
    private static final Set<String> METRICS =
            Set.of(METRIC_MAX_WEIGHT, METRIC_TOTAL_VOLUME, METRIC_TOTAL_WORKOUTS);

    private final ChallengeRepository challengeRepository;
    private final ChallengeParticipantRepository participantRepository;
    private final ExerciseRepository exerciseRepository;

    @EventListener(ApplicationReadyEvent.class)
    @Transactional
    public void ensureActiveChallenges() {
        deactivateExpiredChallenges();
        if (challengeRepository.findActiveChallenges().isEmpty()) {
            generateWeeklyChallenges();
            generateMonthlyChallenges();
        }
    }

    @Transactional
    public void updateProgressForWorkout(Long userId, Workout workout) {
        LocalDate today = LocalDate.now();
        for (ChallengeParticipant participant : participantRepository.findByUserId(userId)) {
            Challenge challenge = participant.getChallenge();
            if (!Boolean.TRUE.equals(challenge.getIsActive())
                    || today.isBefore(challenge.getStartDate()) || today.isAfter(challenge.getEndDate())) {
                continue;
            }
            List<WorkoutSet> sets = workout.getSets().stream()
                    .filter(s -> setCountsFor(challenge, s))
                    .toList();
            double current = participant.getCurrentValue() != null ? participant.getCurrentValue() : 0.0;

            switch (challenge.getTargetMetric()) {
                case METRIC_MAX_WEIGHT -> sets.stream().mapToDouble(WorkoutSet::getWeight).max()
                        .ifPresent(max -> participant.setCurrentValue(Math.max(current, max)));
                case METRIC_TOTAL_VOLUME -> participant.setCurrentValue(current
                        + sets.stream().mapToDouble(s -> s.getWeight() * s.getReps()).sum());
                case METRIC_TOTAL_WORKOUTS -> participant.setCurrentValue(current + 1);
                default -> log.warn("Métrica de desafío desconocida: {}", challenge.getTargetMetric());
            }
        }
    }

    private boolean setCountsFor(Challenge challenge, WorkoutSet set) {
        if (challenge.getTargetExercise() != null
                && !challenge.getTargetExercise().getId().equals(set.getExercise().getId())) {
            return false;
        }
        return challenge.getTargetMuscleGroup() == null
                || challenge.getTargetMuscleGroup() == set.getExercise().getMuscleGroup();
    }

    public List<ChallengeDTO> getActiveChallenges(Long userId) {
        List<Challenge> challenges = challengeRepository.findActiveChallenges();
        return challenges.stream()
                .map(c -> toChallengeDTO(c, userId))
                .collect(Collectors.toList());
    }

    public ChallengeDTO getChallengeDetail(Long challengeId, Long userId) {
        Challenge challenge = challengeRepository.findById(challengeId)
                .orElseThrow(() -> new ResourceNotFoundException("Desafío no encontrado"));
        return toChallengeDTO(challenge, userId);
    }

    public List<ChallengeLeaderboardDTO> getChallengeLeaderboard(Long challengeId) {
        List<ChallengeParticipant> participants = participantRepository
                .findByChallengeIdOrderByCurrentValueDesc(challengeId);

        List<ChallengeLeaderboardDTO> result = new ArrayList<>();
        int pos = 1;
        for (ChallengeParticipant cp : participants) {
            User user = cp.getUser();
            result.add(ChallengeLeaderboardDTO.builder()
                    .position(pos++)
                    .userId(user.getId())
                    .username(user.getUsername())
                    .displayName(user.getDisplayName())
                    .profileImageUrl(user.getProfileImageUrl())
                    .currentValue(cp.getCurrentValue())
                    .build());
        }
        return result;
    }

    @Transactional
    public void joinChallenge(Long challengeId, User user) {
        Challenge challenge = challengeRepository.findById(challengeId)
                .orElseThrow(() -> new ResourceNotFoundException("Desafío no encontrado"));

        if (!challenge.getIsActive()) {
            throw new BadRequestException("El desafío ya no está activo");
        }

        if (participantRepository.existsByChallengeIdAndUserId(challengeId, user.getId())) {
            throw new BadRequestException("Ya estás participando en este desafío");
        }

        ChallengeParticipant participant = ChallengeParticipant.builder()
                .challenge(challenge)
                .user(user)
                .currentValue(0.0)
                .joinedAt(LocalDateTime.now())
                .build();

        participantRepository.save(participant);
    }

    @Transactional
    public ChallengeDTO createChallenge(ChallengeCreateRequest request, User user) {
        if (!METRICS.contains(request.getTargetMetric())) {
            throw new BadRequestException("Métrica no válida. Usa: " + String.join(", ", METRICS));
        }
        if (METRIC_MAX_WEIGHT.equals(request.getTargetMetric()) && request.getTargetExerciseId() == null) {
            throw new BadRequestException("La métrica max_weight requiere un ejercicio objetivo");
        }
        LocalDate startDate = LocalDate.now();
        LocalDate endDate = request.getType() == ChallengeType.WEEKLY
                ? startDate.plusWeeks(1)
                : startDate.plusMonths(1);

        Exercise targetExercise = null;
        if (request.getTargetExerciseId() != null) {
            targetExercise = exerciseRepository.findById(request.getTargetExerciseId())
                    .orElseThrow(() -> new ResourceNotFoundException("Ejercicio no encontrado"));
        }

        Challenge challenge = Challenge.builder()
                .title(request.getTitle())
                .description(request.getDescription())
                .type(request.getType())
                .scope(ChallengeScope.FRIENDS)
                .createdBy(user)
                .targetExercise(targetExercise)
                .targetMuscleGroup(request.getTargetMuscleGroup())
                .targetMetric(request.getTargetMetric())
                .startDate(startDate)
                .endDate(endDate)
                .isActive(true)
                .build();

        challenge = challengeRepository.save(challenge);

        ChallengeParticipant creator = ChallengeParticipant.builder()
                .challenge(challenge)
                .user(user)
                .currentValue(0.0)
                .joinedAt(LocalDateTime.now())
                .build();
        participantRepository.save(creator);

        return toChallengeDTO(challenge, user.getId());
    }

    @Scheduled(cron = "0 0 1 * * MON")
    @Transactional
    public void generateWeeklyChallenges() {
        log.info("Generando desafíos semanales...");
        List<Exercise> exercises = exerciseRepository.findByIsDefaultTrue();
        Random random = new Random();

        if (!exercises.isEmpty()) {
            Exercise randomExercise = exercises.get(random.nextInt(exercises.size()));
            createSystemChallenge(
                    "Supera tu PR en " + randomExercise.getName(),
                    "Registra tu mejor peso en " + randomExercise.getName() + " esta semana",
                    ChallengeType.WEEKLY,
                    randomExercise, null, METRIC_MAX_WEIGHT
            );
        }

        MuscleGroup[] groups = MuscleGroup.values();
        MuscleGroup randomGroup = groups[random.nextInt(groups.length)];
        createSystemChallenge(
                "Volumen total en " + randomGroup.name(),
                "Acumula el mayor volumen posible en " + randomGroup.name() + " esta semana",
                ChallengeType.WEEKLY,
                null, randomGroup, METRIC_TOTAL_VOLUME
        );

        log.info("Desafíos semanales generados.");
    }

    @Scheduled(cron = "0 0 1 1 * *")
    @Transactional
    public void generateMonthlyChallenges() {
        log.info("Generando desafíos mensuales...");

        createSystemChallenge(
                "Entrena 20 días este mes",
                "Completa 20 entrenamientos en un mes",
                ChallengeType.MONTHLY,
                null, null, METRIC_TOTAL_WORKOUTS
        );

        log.info("Desafíos mensuales generados.");
    }

    @Scheduled(cron = "0 0 2 * * *")
    @Transactional
    public void deactivateExpiredChallenges() {
        List<Challenge> active = challengeRepository.findByIsActiveTrue();
        LocalDate today = LocalDate.now();
        for (Challenge c : active) {
            if (c.getEndDate().isBefore(today)) {
                c.setIsActive(false);
                challengeRepository.save(c);
            }
        }
    }

    private void createSystemChallenge(String title, String description, ChallengeType type,
                                        Exercise exercise, MuscleGroup muscleGroup, String metric) {
        LocalDate startDate = LocalDate.now();
        LocalDate endDate = type == ChallengeType.WEEKLY ? startDate.plusWeeks(1) : startDate.plusMonths(1);

        Challenge challenge = Challenge.builder()
                .title(title)
                .description(description)
                .type(type)
                .scope(ChallengeScope.GLOBAL)
                .targetExercise(exercise)
                .targetMuscleGroup(muscleGroup)
                .targetMetric(metric)
                .startDate(startDate)
                .endDate(endDate)
                .isActive(true)
                .build();

        challengeRepository.save(challenge);
    }

    private ChallengeDTO toChallengeDTO(Challenge challenge, Long userId) {
        boolean joined = participantRepository.existsByChallengeIdAndUserId(challenge.getId(), userId);
        Double myProgress = null;
        if (joined) {
            myProgress = participantRepository.findByChallengeIdAndUserId(challenge.getId(), userId)
                    .map(ChallengeParticipant::getCurrentValue)
                    .orElse(0.0);
        }

        return ChallengeDTO.builder()
                .id(challenge.getId())
                .title(challenge.getTitle())
                .description(challenge.getDescription())
                .type(challenge.getType().name())
                .scope(challenge.getScope().name())
                .targetMetric(challenge.getTargetMetric())
                .targetMuscleGroup(challenge.getTargetMuscleGroup() != null ? challenge.getTargetMuscleGroup().name() : null)
                .targetExerciseName(challenge.getTargetExercise() != null ? challenge.getTargetExercise().getName() : null)
                .startDate(challenge.getStartDate())
                .endDate(challenge.getEndDate())
                .participantCount(challenge.getParticipants().size())
                .joined(joined)
                .myProgress(myProgress)
                .build();
    }
}
