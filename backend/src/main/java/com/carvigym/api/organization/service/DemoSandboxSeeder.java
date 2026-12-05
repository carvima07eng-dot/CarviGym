package com.carvigym.api.organization.service;

import com.carvigym.api.boss.repository.BossDamageLogRepository;
import com.carvigym.api.boss.service.BossFightService;
import com.carvigym.api.exercise.entity.Exercise;
import com.carvigym.api.exercise.repository.ExerciseRepository;
import com.carvigym.api.gamification.service.ChallengeService;
import com.carvigym.api.organization.entity.*;
import com.carvigym.api.organization.repository.*;
import com.carvigym.api.routine.entity.Routine;
import com.carvigym.api.routine.entity.RoutineExercise;
import com.carvigym.api.routine.repository.RoutineRepository;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.user.repository.UserRepository;
import com.carvigym.api.wellness.entity.DailyWellnessLog;
import com.carvigym.api.wellness.repository.DailyWellnessLogRepository;
import com.carvigym.api.workout.entity.Workout;
import com.carvigym.api.workout.entity.WorkoutSet;
import com.carvigym.api.workout.repository.WorkoutRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Component;

import java.security.SecureRandom;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.*;

/**
 * Seeds a realistic, fully populated 1-tap Demo Sandbox organization (GYM, CORPORATE, STUDIO, CHAIN)
 * backed by 10 reusable synthetic isDemo=true Spanish accounts that remain strictly isolated from
 * global leaderboards, leagues, rankings, Boss HP scaling, and public user search.
 */
@Component
@RequiredArgsConstructor
public class DemoSandboxSeeder {

    private static final String CODE_CHARS = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
    private static final SecureRandom RANDOM = new SecureRandom();

    private record DemoPersona(
            String username, String displayName, String goal, String level,
            OrganizationRole role, MembershipStatus status, String planName,
            String department, boolean shareWellness, int daysSinceJoined,
            int daysSinceLastCheckIn, boolean liveInGymNow,
            double sleepHours, int energy, int stress, int steps, int workoutsCount
    ) {}

    private static final List<DemoPersona> PERSONAS = List.of(
            new DemoPersona("demo_sofia", "Sofía Navarro (Coach)", "STRENGTH", "ADVANCED",
                    OrganizationRole.COACH, MembershipStatus.ACTIVE, "Staff Entrenadora",
                    "Operaciones", true, 90, 0, true, 7.8, 5, 2, 11200, 4),
            new DemoPersona("demo_mateo", "Mateo Serrano", "HYPERTROPHY", "ADVANCED",
                    OrganizationRole.MEMBER, MembershipStatus.ACTIVE, "Plan Performance",
                    "Ingeniería", true, 75, 0, true, 7.6, 5, 2, 10800, 5),
            new DemoPersona("demo_lucia", "Lucía Mendoza", "STRENGTH", "INTERMEDIATE",
                    OrganizationRole.MEMBER, MembershipStatus.ACTIVE, "Plan Ilimitado",
                    "Ingeniería", true, 60, 0, true, 8.0, 4, 2, 9500, 4),
            new DemoPersona("demo_diego", "Diego Herrera", "GENERAL", "INTERMEDIATE",
                    OrganizationRole.MEMBER, MembershipStatus.ACTIVE, "Plan Ilimitado",
                    "Ingeniería", true, 50, 0, true, 7.2, 4, 3, 8900, 3),
            new DemoPersona("demo_elena", "Elena Castillo", "FAT_LOSS", "BEGINNER",
                    OrganizationRole.MEMBER, MembershipStatus.TRIAL, "Prueba 14 Días",
                    "Ingeniería", true, 3, 0, true, 7.5, 4, 2, 8200, 2),
            new DemoPersona("demo_hugo", "Hugo Morales", "HYPERTROPHY", "INTERMEDIATE",
                    OrganizationRole.MEMBER, MembershipStatus.ACTIVE, "Plan Ilimitado",
                    "Ingeniería", true, 45, 9, false, 6.4, 3, 3, 6400, 1),
            new DemoPersona("demo_valeria", "Valeria Ortiz", "ENDURANCE", "INTERMEDIATE",
                    OrganizationRole.MEMBER, MembershipStatus.ACTIVE, "Plan Ilimitado",
                    "Producto", true, 42, 10, false, 6.8, 3, 3, 7100, 1),
            new DemoPersona("demo_adrian", "Adrián Vega", "GENERAL", "BEGINNER",
                    OrganizationRole.MEMBER, MembershipStatus.ACTIVE, "Plan Ilimitado",
                    "Producto", true, 65, 16, false, 5.5, 2, 4, 4800, 0),
            new DemoPersona("demo_clara", "Clara Domínguez", "FAT_LOSS", "BEGINNER",
                    OrganizationRole.MEMBER, MembershipStatus.ACTIVE, "Plan Ilimitado",
                    "Producto", true, 80, 24, false, 5.2, 2, 5, 4100, 0),
            new DemoPersona("demo_alex", "Álex Ruiz", "STRENGTH", "INTERMEDIATE",
                    OrganizationRole.MEMBER, MembershipStatus.EXPIRED, "Plan Ilimitado",
                    "Ventas", false, 95, 28, false, 6.0, 3, 3, 5200, 0)
    );

    private final UserRepository userRepository;
    private final PasswordEncoder passwordEncoder;
    private final OrganizationMemberRepository memberRepository;
    private final GymCheckInRepository checkInRepository;
    private final GymClassRepository classRepository;
    private final GymClassBookingRepository bookingRepository;
    private final ClubAnnouncementRepository announcementRepository;
    private final ExerciseRepository exerciseRepository;
    private final RoutineRepository routineRepository;
    private final WorkoutRepository workoutRepository;
    private final DailyWellnessLogRepository wellnessLogRepository;
    private final CoachingNoteRepository coachingNoteRepository;
    private final ChallengeService challengeService;
    private final BossFightService bossFightService;
    private final BossDamageLogRepository bossDamageLogRepository;

    public void populateDemoOrganization(Organization org, User owner, LocalDateTime now) {
        boolean corp = org.getOrgType() == OrganizationType.CORPORATE;
        boolean studio = org.getOrgType() == OrganizationType.STUDIO;

        List<User> demoUsers = new ArrayList<>();
        Map<String, User> byUsername = new HashMap<>();
        for (DemoPersona p : PERSONAS) {
            User u = getOrCreateDemoUser(p);
            demoUsers.add(u);
            byUsername.put(p.username(), u);
        }
        User demoCoach = byUsername.get("demo_sofia");

        // 1. Add all 10 demo members to the organization
        List<OrganizationMember> createdMembers = new ArrayList<>();
        for (DemoPersona p : PERSONAS) {
            User u = byUsername.get(p.username());
            boolean assignCoach = p.role() == OrganizationRole.MEMBER && !p.username().equals("demo_alex");
            OrganizationMember m = OrganizationMember.builder()
                    .organization(org)
                    .user(u)
                    .role(p.role())
                    .membershipStatus(p.status())
                    .planName(corp ? "Beneficio Empleado" : (studio ? "Membresía Boutique" : p.planName()))
                    .monthlyPriceEur(org.getMonthlyFeeEur())
                    .department(corp ? p.department() : (p.username().equals("demo_mateo") ? "Fuerza" : "General"))
                    .passToken(generateToken(16))
                    .renewalDate(p.status() == MembershipStatus.EXPIRED
                            ? LocalDate.now().minusDays(5)
                            : LocalDate.now().plusDays(22))
                    .joinedAt(now.minusDays(p.daysSinceJoined()))
                    .shareWellnessAggregate(p.shareWellness())
                    .wellnessConsentUpdatedAt(p.shareWellness() ? now.minusDays(10) : null)
                    .assignedCoach(assignCoach ? demoCoach : null)
                    .coachingCapacity(p.role() == OrganizationRole.COACH ? 30 : 25)
                    .coachSpecialty(p.role() == OrganizationRole.COACH ? "Fuerza, VBT & Recomposición" : null)
                    .targetWorkoutsPerWeek(p.role() == OrganizationRole.MEMBER ? 4 : null)
                    .targetCalories(p.role() == OrganizationRole.MEMBER ? 2350 : null)
                    .targetProteinG(p.role() == OrganizationRole.MEMBER ? 160 : null)
                    .bodyGoalSummary(p.role() == OrganizationRole.MEMBER ? "Mejorar sentadilla +15 kg y técnica verificada" : null)
                    .goalTargetDate(p.role() == OrganizationRole.MEMBER ? LocalDate.now().plusMonths(3) : null)
                    .lastCoachCheckinAt(assignCoach ? now.minusDays(2) : null)
                    .build();
            createdMembers.add(m);
        }
        memberRepository.saveAll(createdMembers);

        // 2. Seed check-ins: 5 live in-gym now + aged check-ins + coverage of all 7 peak-hour buckets
        List<GymCheckIn> checkIns = new ArrayList<>();
        int[] peakHours = {6, 8, 10, 12, 15, 18, 20, 22};
        for (int i = 0; i < PERSONAS.size(); i++) {
            DemoPersona p = PERSONAS.get(i);
            User u = byUsername.get(p.username());
            if (p.liveInGymNow()) {
                checkIns.add(GymCheckIn.builder()
                        .organization(org)
                        .user(u)
                        .checkedInByUserId(owner.getId())
                        .method("QR")
                        .checkedInAt(now.minusMinutes(10L + i * 7L))
                        .build());
                // Also add historical check-ins covering all peak-hour buckets across the last 10 days
                int h1 = peakHours[i % peakHours.length];
                int h2 = peakHours[(i + 3) % peakHours.length];
                LocalDateTime hist1 = LocalDate.now().minusDays(2 + (i % 5)).atTime(h1, 15);
                LocalDateTime hist2 = LocalDate.now().minusDays(4 + (i % 4)).atTime(h2, 30);
                checkIns.add(GymCheckIn.builder()
                        .organization(org).user(u).checkedInByUserId(owner.getId())
                        .method("QR").checkedInAt(hist1).checkedOutAt(hist1.plusMinutes(65)).build());
                checkIns.add(GymCheckIn.builder()
                        .organization(org).user(u).checkedInByUserId(owner.getId())
                        .method("KIOSK").checkedInAt(hist2).checkedOutAt(hist2.plusMinutes(55)).build());
            } else {
                LocalDateTime aged = now.minusDays(p.daysSinceLastCheckIn()).withHour(peakHours[i % peakHours.length]).withMinute(20);
                checkIns.add(GymCheckIn.builder()
                        .organization(org)
                        .user(u)
                        .checkedInByUserId(owner.getId())
                        .method("QR")
                        .checkedInAt(aged)
                        .checkedOutAt(aged.plusMinutes(60))
                        .build());
            }
        }
        // Guarantee remaining peak buckets (06:00, 14:00, 22:00) have check-ins within 14d
        User mateo = byUsername.get("demo_mateo");
        for (int h : new int[]{6, 12, 15, 18, 20, 22}) {
            LocalDateTime t = LocalDate.now().minusDays(3).atTime(h, 10);
            checkIns.add(GymCheckIn.builder()
                    .organization(org).user(mateo).checkedInByUserId(owner.getId())
                    .method("QR").checkedInAt(t).checkedOutAt(t.plusMinutes(50)).build());
        }
        checkInRepository.saveAll(checkIns);

        // 3. Seed starter classes + bookings + waitlist on the first class
        LocalDateTime nextHour = now.plusHours(2).withMinute(0).withSecond(0).withNano(0);
        GymClass c1 = GymClass.builder()
                .organization(org)
                .title(corp ? "Pausa Activa & Movilidad Cervical" : (studio ? "PT Small Group Fuerza & VBT" : "Fuerza & Técnica con Spotter IA"))
                .description(corp
                        ? "Sesión express para liberar espalda, hombros y recuperar energía entre reuniones."
                        : "Sentadilla, press y peso muerto con análisis biomecánico en directo.")
                .category(corp ? "WELLNESS" : "STRENGTH")
                .coachName(OrganizationAccessGuard.displayName(demoCoach))
                .coachUser(demoCoach)
                .room(corp ? "Sala Wellness / Online" : "Zona Rack 1")
                .startTime(nextHour)
                .durationMinutes(corp ? 35 : 55)
                .capacity(3)
                .createdBy(owner)
                .createdAt(now)
                .build();
        GymClass c2 = GymClass.builder()
                .organization(org)
                .title(corp ? "HIIT Post-Oficina 45'" : "HIIT Metabólico & Core")
                .description("Circuito metabólico adaptable a todos los niveles.")
                .category("HIIT")
                .coachName(OrganizationAccessGuard.displayName(demoCoach))
                .coachUser(demoCoach)
                .room(corp ? "Gimnasio Sede Central" : "Estudio Functional")
                .startTime(nextHour.plusHours(3))
                .durationMinutes(45)
                .capacity(18)
                .createdBy(owner)
                .createdAt(now)
                .build();
        GymClass c3 = GymClass.builder()
                .organization(org)
                .title(corp ? "Yoga & Respiración Anti-Estrés" : "Powerlifting & VBT Club")
                .description(corp
                        ? "Desconexión mental, respiración guiada y flexibilidad."
                        : "Entrenamiento basado en velocidad de barra y récords verificados.")
                .category(corp ? "YOGA" : "CROSS_TRAINING")
                .coachName(OrganizationAccessGuard.displayName(owner))
                .coachUser(owner)
                .room(corp ? "Terraza Bienestar" : "Plataforma Olímpica")
                .startTime(nextHour.plusDays(1))
                .durationMinutes(50)
                .capacity(16)
                .createdBy(owner)
                .createdAt(now)
                .build();
        List<GymClass> classes = classRepository.saveAll(List.of(c1, c2, c3));

        // Fill capacity-3 class + 1 waitlisted booking
        List<GymClassBooking> bookings = List.of(
                GymClassBooking.builder().gymClass(classes.get(0)).user(byUsername.get("demo_mateo")).status(BookingStatus.CONFIRMED).bookedAt(now.minusHours(3)).build(),
                GymClassBooking.builder().gymClass(classes.get(0)).user(byUsername.get("demo_lucia")).status(BookingStatus.CONFIRMED).bookedAt(now.minusHours(2)).build(),
                GymClassBooking.builder().gymClass(classes.get(0)).user(byUsername.get("demo_diego")).status(BookingStatus.CONFIRMED).bookedAt(now.minusHours(1)).build(),
                GymClassBooking.builder().gymClass(classes.get(0)).user(byUsername.get("demo_elena")).status(BookingStatus.WAITLISTED).bookedAt(now.minusMinutes(30)).build(),
                GymClassBooking.builder().gymClass(classes.get(1)).user(byUsername.get("demo_mateo")).status(BookingStatus.CONFIRMED).bookedAt(now.minusMinutes(45)).build()
        );
        bookingRepository.saveAll(bookings);

        // 4. Seed pinned welcome announcement (clamped <= 120 chars)
        String welcomeTitle = corp
                ? "¡Bienvenidos al Programa de Bienestar Corporativo!"
                : OrganizationAccessGuard.clamp("¡Bienvenidos a " + org.getName() + " en CarviGym!", 120);
        announcementRepository.save(ClubAnnouncement.builder()
                .organization(org)
                .author(owner)
                .title(welcomeTitle)
                .content("Usa tu Pase QR digital para fichar entrada, reserva tus clases en 1 toque y sube al ranking interno con series verificadas por Spotter IA. Código de invitación: " + org.getInviteCode())
                .category(corp ? "WELLNESS" : "GENERAL")
                .pinned(true)
                .createdAt(now)
                .build());

        // 5. Seed wellness logs (last 5 days) for demo personas if not already present today
        seedDemoWellnessLogs(byUsername);

        // 6. Seed 2 shared club routine templates + sample workouts for active demo members
        List<Exercise> defaults = exerciseRepository.findByIsDefaultTrue();
        if (defaults.size() >= 4) {
            Routine tpl1 = createClubTemplate(org, demoCoach, "Fuerza Base Club · 4 Días",
                    "Plantilla oficial del club enfocada en técnica verificada y sobrecarga progresiva.",
                    defaults.subList(0, 4));
            createClubTemplate(org, demoCoach, corp ? "Movilidad & Core Oficina 30'" : "Hipertrofia Torso-Pierna Pro",
                    "Sesión equilibrada con control de velocidad de barra y descanso optimizado.",
                    defaults.subList(Math.min(4, defaults.size() - 1), Math.min(8, defaults.size())));

            // Seed 1 recent verified workout per power demo user (only if they don't already have workouts)
            for (DemoPersona p : PERSONAS) {
                User u = byUsername.get(p.username());
                if (p.workoutsCount() > 0 && workoutRepository.countCompletedByUserId(u.getId()) == 0) {
                    Workout w = Workout.builder()
                            .user(u)
                            .routine(tpl1)
                            .startedAt(now.minusDays(1).minusHours(1))
                            .finishedAt(now.minusDays(1))
                            .durationMinutes(52)
                            .totalVolume(3600.0)
                            .isLive(false)
                            .notes("Sesión demo con Spotter IA")
                            .build();
                    w.setSets(List.of(
                            WorkoutSet.builder()
                                    .workout(w).exercise(defaults.get(0)).setNumber(1)
                                    .weight(90.0).reps(8).rpe(8.0).estimated1RM(114.0)
                                    .formScore(92).verified(true).avgVelocity(0.68)
                                    .completedAt(now.minusDays(1).minusMinutes(25)).build(),
                            WorkoutSet.builder()
                                    .workout(w).exercise(defaults.get(1)).setNumber(1)
                                    .weight(60.0).reps(10).rpe(8.0).estimated1RM(80.0)
                                    .formScore(89).verified(true).avgVelocity(0.71)
                                    .completedAt(now.minusDays(1).minusMinutes(10)).build()
                    ));
                    workoutRepository.save(w);
                }
            }
        }

        // 7. Seed a pinned coaching note + a club Boss hit + an active org challenge
        coachingNoteRepository.save(CoachingNote.builder()
                .organization(org)
                .client(mateo)
                .author(demoCoach)
                .category("TECHNIQUE")
                .visibility("SHARED_WITH_CLIENT")
                .content("Excelente estabilidad de barra en sentadilla (92/100). Próxima semana subimos +2,5 kg manteniendo RIR 2.")
                .pinned(true)
                .createdAt(now.minusDays(1))
                .updatedAt(now.minusDays(1))
                .build());

        if (bossDamageLogRepository.countByUserId(mateo.getId()) == 0) {
            bossFightService.seedDemoClubHit(mateo, 4200.0, true, true,
                    "¡CRÍTICO + TÉCNICA! Mateo Serrano infligió -4200 HP (1 PR)");
        }
        User lucia = byUsername.get("demo_lucia");
        if (lucia != null && bossDamageLogRepository.countByUserId(lucia.getId()) == 0) {
            bossFightService.seedDemoClubHit(lucia, 3150.0, false, true,
                    "Técnica verificada x1.25 · Lucía Mendoza infligió -3150 HP");
        }

        challengeService.createOrganizationChallenge(
                org, owner,
                corp ? "Reto 50.000 Pasos por Departamentos" : "Reto Constancia del Club",
                corp ? "Acumula pasos y check-ins de bienestar junto a tu departamento esta quincena."
                        : "Registra 12 visitas al club en 14 días para probar el reto interno del club.",
                corp ? ChallengeService.METRIC_TOTAL_STEPS : ChallengeService.METRIC_CLUB_CHECKINS,
                corp ? "DEPARTMENT" : "INDIVIDUAL",
                LocalDate.now().minusDays(3),
                LocalDate.now().plusDays(11),
                corp ? 50000.0 : 12.0,
                0,
                true
        );
    }

    private void seedDemoWellnessLogs(Map<String, User> byUsername) {
        LocalDate today = LocalDate.now();
        for (DemoPersona p : PERSONAS) {
            User u = byUsername.get(p.username());
            for (int d = 0; d < 4; d++) {
                LocalDate date = today.minusDays(d);
                if (wellnessLogRepository.findByUserIdAndLogDate(u.getId(), date).isEmpty()) {
                    wellnessLogRepository.save(DailyWellnessLog.builder()
                            .user(u)
                            .logDate(date)
                            .caloriesConsumed(2150)
                            .caloriesTarget(2300)
                            .proteinG(148)
                            .proteinTargetG(155)
                            .carbsG(220)
                            .carbsTargetG(240)
                            .fatG(65)
                            .fatTargetG(70)
                            .waterMl(2600)
                            .waterTargetMl(2800)
                            .sleepHours(p.sleepHours())
                            .energyLevel(p.energy())
                            .stressLevel(p.stress())
                            .sorenessLevel(2)
                            .wellbeingCheckInLogged(true)
                            .bodyWeightKg(74.0)
                            .steps(p.steps())
                            .updatedAt(LocalDateTime.now())
                            .build());
                }
            }
        }
    }

    private Routine createClubTemplate(Organization org, User creator, String name, String desc, List<Exercise> exercises) {
        Routine r = Routine.builder()
                .creator(creator)
                .organization(org)
                .isClubTemplate(true)
                .isPublic(false)
                .name(name)
                .description(desc)
                .build();
        List<RoutineExercise> list = new ArrayList<>();
        for (int i = 0; i < exercises.size(); i++) {
            list.add(RoutineExercise.builder()
                    .routine(r)
                    .exercise(exercises.get(i))
                    .orderIndex(i)
                    .targetSets(4)
                    .targetReps("8-10")
                    .restSeconds(90)
                    .build());
        }
        r.setExercises(list);
        return routineRepository.save(r);
    }

    private User getOrCreateDemoUser(DemoPersona p) {
        return userRepository.findByUsername(p.username()).orElseGet(() -> userRepository.save(User.builder()
                .username(p.username())
                .email(p.username() + "@demo.carvigym.local")
                .passwordHash(passwordEncoder.encode("Demo!" + UUID.randomUUID()))
                .displayName(p.displayName())
                .fitnessGoal(p.goal())
                .experienceLevel(p.level())
                .weeklyGoal(4)
                .onboardingCompleted(true)
                .isOnline(false)
                .isDemo(true)
                .build()));
    }

    private static String generateToken(int length) {
        StringBuilder sb = new StringBuilder(length);
        for (int i = 0; i < length; i++) {
            sb.append(CODE_CHARS.charAt(RANDOM.nextInt(CODE_CHARS.length())));
        }
        return sb.toString();
    }
}
