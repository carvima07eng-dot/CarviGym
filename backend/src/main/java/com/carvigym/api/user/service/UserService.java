package com.carvigym.api.user.service;

import com.carvigym.api.common.dto.PagedResponse;
import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.common.util.PaginationUtils;
import com.carvigym.api.friends.repository.FriendshipRepository;
import com.carvigym.api.social.repository.FollowRepository;
import com.carvigym.api.social.service.BlockService;
import com.carvigym.api.upload.service.FileStorageService;
import com.carvigym.api.user.dto.UpdateProfileRequest;
import com.carvigym.api.user.dto.UserProfileDTO;
import com.carvigym.api.user.dto.UserSummaryDTO;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.user.repository.UserRepository;
import com.carvigym.api.wellness.service.WellnessService;
import com.carvigym.api.workout.repository.WorkoutRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.data.domain.Page;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionSynchronization;
import org.springframework.transaction.support.TransactionSynchronizationManager;
import org.springframework.web.multipart.MultipartFile;

@Service
@RequiredArgsConstructor
public class UserService {

    private final UserRepository userRepository;
    private final WorkoutRepository workoutRepository;
    private final FileStorageService fileStorageService;
    private final FollowRepository followRepository;
    private final WellnessService wellnessService;
    private final BlockService blockService;
    private final FriendshipRepository friendshipRepository;

    @Transactional(readOnly = true)
    public UserProfileDTO getProfile(Long userId) {
        return getProfile(userId, userId);
    }

    @Transactional(readOnly = true)
    public UserProfileDTO getProfile(Long userId, Long viewerId) {
        if (viewerId != null && !viewerId.equals(userId)) {
            blockService.assertNotBlocked(viewerId, userId, "No puedes ver este perfil");
        }
        User user = userRepository.findById(userId)
                .orElseThrow(() -> new ResourceNotFoundException("Usuario no encontrado"));
        assertProfileVisible(user, viewerId);
        return toProfileDTO(user, viewerId);
    }

    @Transactional
    public UserProfileDTO updateProfile(Long userId, UpdateProfileRequest request) {
        User user = userRepository.findById(userId)
                .orElseThrow(() -> new ResourceNotFoundException("Usuario no encontrado"));

        if (request.getDisplayName() != null) {
            user.setDisplayName(request.getDisplayName().trim());
        }
        if (request.getBio() != null) {
            user.setBio(request.getBio().trim());
        }
        boolean goalChanged = request.getFitnessGoal() != null
                && !request.getFitnessGoal().equals(user.getFitnessGoal());
        if (request.getFitnessGoal() != null) {
            user.setFitnessGoal(request.getFitnessGoal());
        }
        if (request.getExperienceLevel() != null) {
            user.setExperienceLevel(request.getExperienceLevel());
        }
        if (request.getWeeklyGoal() != null) {
            user.setWeeklyGoal(request.getWeeklyGoal());
        }
        if (request.getOnboardingCompleted() != null) {
            user.setOnboardingCompleted(request.getOnboardingCompleted());
        }
        if (request.getProfileVisibility() != null) {
            user.setProfileVisibility(request.getProfileVisibility());
        }
        if (request.getAllowDmsFrom() != null) {
            user.setAllowDmsFrom(request.getAllowDmsFrom());
        }
        if (request.getAvatarMorphology() != null) {
            user.setAvatarMorphology(request.getAvatarMorphology());
        }
        if (request.getCustomCaloriesTarget() != null) {
            user.setCustomCaloriesTarget(request.getCustomCaloriesTarget());
        }
        if (request.getCustomProteinTargetG() != null) {
            user.setCustomProteinTargetG(request.getCustomProteinTargetG());
        }
        if (request.getCustomCarbsTargetG() != null) {
            user.setCustomCarbsTargetG(request.getCustomCarbsTargetG());
        }
        if (request.getCustomFatTargetG() != null) {
            user.setCustomFatTargetG(request.getCustomFatTargetG());
        }
        if (request.getCustomWaterTargetMl() != null) {
            user.setCustomWaterTargetMl(request.getCustomWaterTargetMl());
        }
        if (request.getBiologicalSex() != null) {
            user.setBiologicalSex(request.getBiologicalSex());
        }
        if (request.getBirthYear() != null) {
            user.setBirthYear(request.getBirthYear());
        }
        if (request.getActivityLevel() != null) {
            user.setActivityLevel(request.getActivityLevel());
        }

        user = userRepository.save(user);
        if (goalChanged) {
            wellnessService.recalculateTodayTargetsIfPresent(user);
        }
        return toProfileDTO(user, userId);
    }

    @Transactional
    public UserProfileDTO updateAvatar(Long userId, MultipartFile file) {
        User user = userRepository.findById(userId)
                .orElseThrow(() -> new ResourceNotFoundException("Usuario no encontrado"));

        String previousAvatar = user.getProfileImageUrl();
        String imageUrl = fileStorageService.storeFile(file, "avatars");
        user.setProfileImageUrl(imageUrl);
        user = userRepository.save(user);

        if (TransactionSynchronizationManager.isSynchronizationActive()) {
            TransactionSynchronizationManager.registerSynchronization(new TransactionSynchronization() {
                @Override
                public void afterCommit() {
                    if (previousAvatar != null) {
                        fileStorageService.deleteFile(previousAvatar);
                    }
                }

                @Override
                public void afterCompletion(int status) {
                    if (status != STATUS_COMMITTED) {
                        fileStorageService.deleteFile(imageUrl);
                    }
                }
            });
        } else if (previousAvatar != null) {
            fileStorageService.deleteFile(previousAvatar);
        }

        return toProfileDTO(user, userId);
    }

    @Transactional(readOnly = true)
    public PagedResponse<UserSummaryDTO> searchUsers(String query, int page, int size) {
        return searchUsers(query, page, size, null);
    }

    @Transactional(readOnly = true)
    public PagedResponse<UserSummaryDTO> searchUsers(String query, int page, int size, Long viewerId) {
        var pageable = PaginationUtils.of(page, size);
        if (query == null || query.isBlank()) {
            return new PagedResponse<>(java.util.List.of(), pageable.getPageNumber(), pageable.getPageSize(), 0, 0, true);
        }
        String escaped = query.trim()
                .replace("\\", "\\\\")
                .replace("%", "\\%")
                .replace("_", "\\_");
        java.util.Set<Long> blockedIds = viewerId != null ? blockService.getAllBlockedPeerIds(viewerId) : java.util.Set.of();
        Page<User> users = blockedIds.isEmpty()
                ? userRepository.searchUsers(escaped, viewerId, pageable)
                : userRepository.searchUsersExcluding(escaped, blockedIds, viewerId, pageable);
        return new PagedResponse<>(
                users.map(this::toSummaryDTO).getContent(),
                users.getNumber(),
                users.getSize(),
                users.getTotalElements(),
                users.getTotalPages(),
                users.isLast()
        );
    }

    private void assertProfileVisible(User target, Long viewerId) {
        String visibility = target.getProfileVisibility();
        if (visibility == null || "PUBLIC".equals(visibility)) {
            return;
        }
        Long targetId = target.getId();
        if (viewerId != null && viewerId.equals(targetId)) {
            return;
        }
        if ("FRIENDS_ONLY".equals(visibility)) {
            if (viewerId != null && friendshipRepository.areFriends(viewerId, targetId)) {
                return;
            }
            throw new ResourceNotFoundException("Usuario no encontrado");
        }
        // PRIVATE or unknown value: fail closed, indistinguishable from missing.
        throw new ResourceNotFoundException("Usuario no encontrado");
    }

    public UserProfileDTO toProfileDTO(User user, Long viewerId) {
        long totalWorkouts = workoutRepository.countCompletedByUserId(user.getId());
        boolean isSelf = viewerId != null && viewerId.equals(user.getId());
        boolean followedByMe = viewerId != null && !isSelf
                && followRepository.existsByFollowerIdAndFollowedId(viewerId, user.getId());

        return UserProfileDTO.builder()
                .id(user.getId())
                .username(user.getUsername())
                .displayName(user.getDisplayName())
                .bio(user.getBio())
                .profileImageUrl(user.getProfileImageUrl())
                .isOnline(user.getIsOnline())
                .lastSeen(user.getLastSeen())
                .createdAt(user.getCreatedAt())
                .totalWorkouts(totalWorkouts)
                .followersCount(followRepository.countByFollowedId(user.getId()))
                .followingCount(followRepository.countByFollowerId(user.getId()))
                .followedByMe(followedByMe)
                .fitnessGoal(user.getFitnessGoal())
                .experienceLevel(user.getExperienceLevel())
                .weeklyGoal(user.getWeeklyGoal())
                .onboardingCompleted(user.getOnboardingCompleted())
                .deloadShieldUntil(user.getDeloadShieldUntil())
                .profileVisibility(user.getProfileVisibility())
                .allowDmsFrom(user.getAllowDmsFrom())
                .avatarMorphology(user.getAvatarMorphology())
                .customCaloriesTarget(isSelf ? user.getCustomCaloriesTarget() : null)
                .customProteinTargetG(isSelf ? user.getCustomProteinTargetG() : null)
                .customCarbsTargetG(isSelf ? user.getCustomCarbsTargetG() : null)
                .customFatTargetG(isSelf ? user.getCustomFatTargetG() : null)
                .customWaterTargetMl(isSelf ? user.getCustomWaterTargetMl() : null)
                .biologicalSex(isSelf ? user.getBiologicalSex() : null)
                .birthYear(isSelf ? user.getBirthYear() : null)
                .activityLevel(isSelf ? user.getActivityLevel() : null)
                .build();
    }

    public UserSummaryDTO toSummaryDTO(User user) {
        return UserSummaryDTO.builder()
                .id(user.getId())
                .username(user.getUsername())
                .displayName(user.getDisplayName())
                .profileImageUrl(user.getProfileImageUrl())
                .build();
    }
}
