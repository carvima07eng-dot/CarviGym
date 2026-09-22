package com.carvigym.api.social.service;

import com.carvigym.api.common.dto.PagedResponse;
import com.carvigym.api.social.dto.PostDTO;
import com.carvigym.api.social.entity.Post;
import com.carvigym.api.social.repository.PostRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageRequest;
import org.springframework.stereotype.Service;

import java.util.List;
import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
public class FeedService {

    private final PostRepository postRepository;
    private final PostService postService;
    private final FollowService followService;

    public PagedResponse<PostDTO> getFeed(Long userId, int page, int size) {
        List<Long> followedIds = followService.getFollowedIds(userId);
        followedIds.add(userId);

        Page<Post> posts = postRepository.findFeedPosts(followedIds, PageRequest.of(page, size));
        List<PostDTO> content = posts.getContent().stream()
                .map(p -> postService.toDTO(p, userId))
                .collect(Collectors.toList());

        return new PagedResponse<>(content, posts.getNumber(), posts.getSize(),
                posts.getTotalElements(), posts.getTotalPages(), posts.isLast());
    }

    public PagedResponse<PostDTO> getFriendsFeed(Long userId, List<Long> friendIds, int page, int size) {
        List<Long> ids = new java.util.ArrayList<>(friendIds);
        ids.add(userId);

        Page<Post> posts = postRepository.findByAuthorIds(ids, PageRequest.of(page, size));
        List<PostDTO> content = posts.getContent().stream()
                .map(p -> postService.toDTO(p, userId))
                .collect(Collectors.toList());

        return new PagedResponse<>(content, posts.getNumber(), posts.getSize(),
                posts.getTotalElements(), posts.getTotalPages(), posts.isLast());
    }
}
