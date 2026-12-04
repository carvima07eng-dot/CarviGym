package com.carvigym.api.social.service;

import com.carvigym.api.common.dto.PagedResponse;
import com.carvigym.api.common.util.PaginationUtils;
import com.carvigym.api.friends.service.FriendService;
import com.carvigym.api.social.dto.PostDTO;
import com.carvigym.api.social.entity.Post;
import com.carvigym.api.social.repository.PostLikeRepository;
import com.carvigym.api.social.repository.PostRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.data.domain.Page;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Set;
import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
@Transactional(readOnly = true)
public class FeedService {

    private final PostRepository postRepository;
    private final PostLikeRepository postLikeRepository;
    private final PostService postService;
    private final FriendService friendService;

    public PagedResponse<PostDTO> getFeed(Long userId, int page, int size) {
        List<Long> friendAndSelfIds = new ArrayList<>(friendService.getFriendIds(userId));
        friendAndSelfIds.add(userId);

        Page<Post> posts = postRepository.findFeedPosts(friendAndSelfIds, PaginationUtils.of(page, size));
        return toPagedResponse(posts, userId);
    }

    public PagedResponse<PostDTO> getFriendsFeed(Long userId, List<Long> friendIds, int page, int size) {
        List<Long> ids = new ArrayList<>(friendIds);
        ids.add(userId);

        Page<Post> posts = postRepository.findByAuthorIds(ids, PaginationUtils.of(page, size));
        return toPagedResponse(posts, userId);
    }

    private PagedResponse<PostDTO> toPagedResponse(Page<Post> posts, Long userId) {
        List<Post> items = posts.getContent();
        Set<Long> likedIds = items.isEmpty()
                ? Collections.emptySet()
                : postLikeRepository.findLikedPostIds(
                        userId, items.stream().map(Post::getId).collect(Collectors.toList()));

        List<PostDTO> content = items.stream()
                .map(p -> postService.toDTO(p, likedIds.contains(p.getId())))
                .collect(Collectors.toList());

        return new PagedResponse<>(content, posts.getNumber(), posts.getSize(),
                posts.getTotalElements(), posts.getTotalPages(), posts.isLast());
    }
}
