package com.carvigym.api.social.service;

import com.carvigym.api.common.dto.PagedResponse;
import com.carvigym.api.common.exception.BadRequestException;
import com.carvigym.api.common.exception.ResourceNotFoundException;
import com.carvigym.api.common.util.PaginationUtils;
import com.carvigym.api.social.dto.FollowDTO;
import com.carvigym.api.social.entity.Follow;
import com.carvigym.api.social.repository.FollowRepository;
import com.carvigym.api.user.entity.User;
import com.carvigym.api.user.repository.UserRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.data.domain.Page;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.Collections;
import java.util.List;
import java.util.Set;
import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
public class FollowService {

    private final FollowRepository followRepository;
    private final UserRepository userRepository;
    private final BlockService blockService;

    @Transactional
    public void follow(Long followerId, Long followedId) {
        if (followerId.equals(followedId)) {
            throw new BadRequestException("No puedes seguirte a ti mismo");
        }
        blockService.assertNotBlocked(followerId, followedId, "No puedes seguir a este usuario");

        User followed = userRepository.findById(followedId)
                .orElseThrow(() -> new ResourceNotFoundException("Usuario no encontrado"));

        if (followRepository.existsByFollowerIdAndFollowedId(followerId, followedId)) {
            throw new BadRequestException("Ya sigues a este usuario");
        }

        User follower = userRepository.findById(followerId)
                .orElseThrow(() -> new ResourceNotFoundException("Usuario no encontrado"));

        Follow follow = Follow.builder().follower(follower).followed(followed).build();
        followRepository.save(follow);
    }

    @Transactional
    public void unfollow(Long followerId, Long followedId) {
        Follow follow = followRepository.findByFollowerIdAndFollowedId(followerId, followedId)
                .orElseThrow(() -> new BadRequestException("No sigues a este usuario"));
        followRepository.delete(follow);
    }

    @Transactional(readOnly = true)
    public PagedResponse<FollowDTO> getFollowers(Long userId, Long currentUserId, int page, int size) {
        blockService.assertNotBlocked(currentUserId, userId, "No tienes acceso a esta información");
        Set<Long> blockedIds = blockService.getAllBlockedPeerIds(currentUserId);
        Page<Follow> followers = followRepository.findByFollowedId(userId, PaginationUtils.of(page, size));
        List<User> users = followers.getContent().stream()
                .map(Follow::getFollower)
                .filter(u -> !blockedIds.contains(u.getId()))
                .collect(Collectors.toList());
        return toPagedDTO(users, currentUserId, followers);
    }

    @Transactional(readOnly = true)
    public PagedResponse<FollowDTO> getFollowing(Long userId, Long currentUserId, int page, int size) {
        blockService.assertNotBlocked(currentUserId, userId, "No tienes acceso a esta información");
        Set<Long> blockedIds = blockService.getAllBlockedPeerIds(currentUserId);
        Page<Follow> following = followRepository.findByFollowerId(userId, PaginationUtils.of(page, size));
        List<User> users = following.getContent().stream()
                .map(Follow::getFollowed)
                .filter(u -> !blockedIds.contains(u.getId()))
                .collect(Collectors.toList());
        return toPagedDTO(users, currentUserId, following);
    }

    @Transactional(readOnly = true)
    public int getFollowersCount(Long userId) {
        return followRepository.countByFollowedId(userId);
    }

    @Transactional(readOnly = true)
    public int getFollowingCount(Long userId) {
        return followRepository.countByFollowerId(userId);
    }

    @Transactional(readOnly = true)
    public List<Long> getFollowedIds(Long userId) {
        return followRepository.findFollowedIds(userId);
    }

    private PagedResponse<FollowDTO> toPagedDTO(List<User> users, Long currentUserId, Page<Follow> page) {
        Set<Long> followedByMe = users.isEmpty()
                ? Collections.emptySet()
                : followRepository.findFollowedIdsIn(
                        currentUserId, users.stream().map(User::getId).collect(Collectors.toList()));
        List<FollowDTO> content = users.stream()
                .map(user -> FollowDTO.builder()
                        .userId(user.getId())
                        .username(user.getUsername())
                        .displayName(user.getDisplayName())
                        .profileImageUrl(user.getProfileImageUrl())
                        .followedByMe(followedByMe.contains(user.getId()))
                        .build())
                .collect(Collectors.toList());
        return new PagedResponse<>(content, page.getNumber(), page.getSize(),
                page.getTotalElements(), page.getTotalPages(), page.isLast());
    }
}
