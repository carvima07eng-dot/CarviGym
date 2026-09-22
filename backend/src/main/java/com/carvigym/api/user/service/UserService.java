package com.carvigym.api.user.service;

import com.carvigym.api.common.dto.PagedResponse;
import com.carvigym.api.common.exception.ResourceNotFoundException;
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

    public UserProfileDTO getProfile(Long userId) {
        User user = userRepository.findById(userId)
                .orElseThrow(() -> new ResourceNotFoundException("Usuario no encontrado"));
        return toProfileDTO(user);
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

        user = userRepository.save(user);
        return toProfileDTO(user);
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

        return toProfileDTO(user);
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

    public UserProfileDTO toProfileDTO(User user) {
        long totalWorkouts = workoutRepository.countCompletedByUserId(user.getId());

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
                .followersCount(0)
                .followingCount(0)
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
