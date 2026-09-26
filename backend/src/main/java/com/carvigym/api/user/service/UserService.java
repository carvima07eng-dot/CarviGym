package com.carvigym.api.user.service;

import com.carvigym.api.common.dto.PagedResponse;
import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.social.repository.FollowRepository;
import com.carvigym.api.upload.service.FileStorageService;
import com.carvigym.api.user.dto.UpdateProfileRequest;
import com.carvigym.api.user.dto.UserProfileDTO;
import com.carvigym.api.user.dto.UserSummaryDTO;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.user.repository.UserRepository;
import com.carvigym.api.workout.repository.WorkoutRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageRequest;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.multipart.MultipartFile;

@Service
@RequiredArgsConstructor
public class UserService {

    private final UserRepository userRepository;
    private final WorkoutRepository workoutRepository;
    private final FileStorageService fileStorageService;
    private final FollowRepository followRepository;

    public UserProfileDTO getProfile(Long userId) {
        return getProfile(userId, userId);
    }

    public UserProfileDTO getProfile(Long userId, Long viewerId) {
        User user = userRepository.findById(userId)
                .orElseThrow(() -> new ResourceNotFoundException("Usuario no encontrado"));
        return toProfileDTO(user, viewerId);
    }

    @Transactional
    public UserProfileDTO updateProfile(Long userId, UpdateProfileRequest request) {
        User user = userRepository.findById(userId)
                .orElseThrow(() -> new ResourceNotFoundException("Usuario no encontrado"));

        if (request.getDisplayName() != null) {
            user.setDisplayName(request.getDisplayName());
        }
        if (request.getBio() != null) {
            user.setBio(request.getBio());
        }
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

        user = userRepository.save(user);
        return toProfileDTO(user, userId);
    }

    @Transactional
    public UserProfileDTO updateAvatar(Long userId, MultipartFile file) {
        User user = userRepository.findById(userId)
                .orElseThrow(() -> new ResourceNotFoundException("Usuario no encontrado"));

        if (user.getProfileImageUrl() != null) {
            fileStorageService.deleteFile(user.getProfileImageUrl());
        }

        String imageUrl = fileStorageService.storeFile(file, "avatars");
        user.setProfileImageUrl(imageUrl);
        user = userRepository.save(user);

        return toProfileDTO(user, userId);
    }

    public PagedResponse<UserSummaryDTO> searchUsers(String query, int page, int size) {
        Page<User> users = userRepository.searchUsers(query, PageRequest.of(page, size));
        return new PagedResponse<>(
                users.map(this::toSummaryDTO).getContent(),
                users.getNumber(),
                users.getSize(),
                users.getTotalElements(),
                users.getTotalPages(),
                users.isLast()
        );
    }

    public UserProfileDTO toProfileDTO(User user, Long viewerId) {
        long totalWorkouts = workoutRepository.countCompletedByUserId(user.getId());
        boolean followedByMe = viewerId != null && !viewerId.equals(user.getId())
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
