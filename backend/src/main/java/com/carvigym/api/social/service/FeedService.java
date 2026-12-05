package com.carvigym.api.social.service;

import com.carvigym.api.common.dto.PagedResponse;
import com.carvigym.api.common.util.PaginationUtils;
import com.carvigym.api.friends.service.FriendService;
import com.carvigym.api.social.dto.PostDTO;
import com.carvigym.api.social.entity.Post;
import com.carvigym.api.social.entity.ReactionType;
import com.carvigym.api.social.repository.PostLikeRepository;
import com.carvigym.api.social.repository.PostRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.data.domain.Page;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.*;
import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
@Transactional(readOnly = true)
public class FeedService {

    private final PostRepository postRepository;
    private final PostLikeRepository postLikeRepository;
    private final PostService postService;
    private final FriendService friendService;
    private final BlockService blockService;

    public PagedResponse<PostDTO> getFeed(Long userId, int page, int size) {
        Set<Long> blockedIds = blockService.getAllBlockedPeerIds(userId);
        List<Long> friendAndSelfIds = friendService.getFriendIds(userId).stream()
                .filter(id -> !blockedIds.contains(id))
                .collect(Collectors.toCollection(ArrayList::new));
        friendAndSelfIds.add(userId);

        Page<Post> posts = blockedIds.isEmpty()
                ? postRepository.findFeedPosts(friendAndSelfIds, PaginationUtils.of(page, size))
                : postRepository.findFeedPostsExcluding(friendAndSelfIds, blockedIds, PaginationUtils.of(page, size));
        return toPagedResponse(posts, userId);
    }

    public PagedResponse<PostDTO> getFriendsFeed(Long userId, List<Long> friendIds, int page, int size) {
        Set<Long> blockedIds = blockService.getAllBlockedPeerIds(userId);
        List<Long> ids = friendIds.stream()
                .filter(id -> !blockedIds.contains(id))
                .collect(Collectors.toCollection(ArrayList::new));
        ids.add(userId);

        Page<Post> posts = postRepository.findByAuthorIds(ids, PaginationUtils.of(page, size));
        return toPagedResponse(posts, userId);
    }

    private PagedResponse<PostDTO> toPagedResponse(Page<Post> posts, Long userId) {
        List<Post> items = posts.getContent();
        if (items.isEmpty()) {
            return new PagedResponse<>(List.of(), posts.getNumber(), posts.getSize(),
                    posts.getTotalElements(), posts.getTotalPages(), posts.isLast());
        }

        List<Long> postIds = items.stream().map(Post::getId).toList();
        Map<Long, String> myReactions = new HashMap<>();
        for (Object[] row : postLikeRepository.findUserReactionsByPostIds(userId, postIds)) {
            Long pid = ((Number) row[0]).longValue();
            ReactionType rt = (ReactionType) row[1];
            myReactions.put(pid, rt != null ? rt.name() : ReactionType.FIRE.name());
        }

        Map<Long, Map<String, Long>> reactionCountsByPost = new HashMap<>();
        for (Object[] row : postLikeRepository.countReactionsByPostIds(postIds)) {
            Long pid = ((Number) row[0]).longValue();
            ReactionType rt = (ReactionType) row[1];
            long count = ((Number) row[2]).longValue();
            if (rt != null && count > 0) {
                reactionCountsByPost
                        .computeIfAbsent(pid, k -> new LinkedHashMap<>())
                        .put(rt.name(), count);
            }
        }

        List<PostDTO> content = items.stream()
                .map(p -> postService.toDTO(
                        p,
                        myReactions.get(p.getId()),
                        reactionCountsByPost.getOrDefault(p.getId(), Collections.emptyMap())))
                .collect(Collectors.toList());

        return new PagedResponse<>(content, posts.getNumber(), posts.getSize(),
                posts.getTotalElements(), posts.getTotalPages(), posts.isLast());
    }
}
