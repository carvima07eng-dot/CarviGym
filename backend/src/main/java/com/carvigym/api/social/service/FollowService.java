package com.carvigym.api.social.service;

import com.carvigym.api.common.dto.PagedResponse;
import com.carvigym.api.common.exception.BadRequestException;
import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.social.dto.FollowDTO;
import com.carvigym.api.social.entity.Follow;
import com.carvigym.api.social.repository.FollowRepository;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.user.repository.UserRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageRequest;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;
import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
public class FollowService {

    private final FollowRepository followRepository;
    private final UserRepository userRepository;

    @Transactional
    public void follow(Long followerId, Long followedId) {
        if (followerId.equals(followedId)) {
            throw new BadRequestException("No puedes seguirte a ti mismo");
        }

        if (!userRepository.existsById(followedId)) {
            throw new ResourceNotFoundException("Usuario no encontrado");
        }

        if (followRepository.existsByFollowerIdAndFollowedId(followerId, followedId)) {
            throw new BadRequestException("Ya sigues a este usuario");
        }

        User follower = userRepository.findById(followerId).orElseThrow();
        User followed = userRepository.findById(followedId).orElseThrow();

        Follow follow = Follow.builder().follower(follower).followed(followed).build();
        followRepository.save(follow);
    }

    @Transactional
    public void unfollow(Long followerId, Long followedId) {
        Follow follow = followRepository.findByFollowerIdAndFollowedId(followerId, followedId)
                .orElseThrow(() -> new BadRequestException("No sigues a este usuario"));
        followRepository.delete(follow);
    }

    public PagedResponse<FollowDTO> getFollowers(Long userId, Long currentUserId, int page, int size) {
        Page<Follow> followers = followRepository.findByFollowedId(userId, PageRequest.of(page, size));
        List<FollowDTO> content = followers.getContent().stream()
                .map(f -> toDTO(f.getFollower(), currentUserId))
                .collect(Collectors.toList());
        return new PagedResponse<>(content, followers.getNumber(), followers.getSize(),
                followers.getTotalElements(), followers.getTotalPages(), followers.isLast());
    }

    public PagedResponse<FollowDTO> getFollowing(Long userId, Long currentUserId, int page, int size) {
        Page<Follow> following = followRepository.findByFollowerId(userId, PageRequest.of(page, size));
        List<FollowDTO> content = following.getContent().stream()
                .map(f -> toDTO(f.getFollowed(), currentUserId))
                .collect(Collectors.toList());
        return new PagedResponse<>(content, following.getNumber(), following.getSize(),
                following.getTotalElements(), following.getTotalPages(), following.isLast());
    }

    public int getFollowersCount(Long userId) {
        return followRepository.countByFollowedId(userId);
    }

    public int getFollowingCount(Long userId) {
        return followRepository.countByFollowerId(userId);
    }

    public List<Long> getFollowedIds(Long userId) {
        return followRepository.findFollowedIds(userId);
    }

    private FollowDTO toDTO(User user, Long currentUserId) {
        return FollowDTO.builder()
                .userId(user.getId())
                .username(user.getUsername())
                .displayName(user.getDisplayName())
                .profileImageUrl(user.getProfileImageUrl())
                .followedByMe(followRepository.existsByFollowerIdAndFollowedId(currentUserId, user.getId()))
                .build();
    }
}
