import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'auth_provider.dart';
import '../models/social.dart';
import '../repositories/api_client.dart';
import '../repositories/social_repository.dart';

/// Container-scoped invalidation bus so `paginatedFeedProvider('friends')`
/// syncs automatically whenever `feedProvider(0)` is invalidated — without
/// forcing an unwanted `/social/feed` HTTP fetch when `'friends'` mounts alone.
class _FeedInvalidationBus {
  final List<void Function(int uid)> _listeners = [];
  bool _disposed = false;

  void addListener(void Function(int uid) listener) {
    if (_disposed) return;
    _listeners.add(listener);
  }

  void removeListener(void Function(int uid) listener) {
    _listeners.remove(listener);
  }

  void notifyInvalidated(int uid) {
    if (_disposed || _listeners.isEmpty) return;
    for (final listener in List<void Function(int)>.of(_listeners)) {
      listener(uid);
    }
  }

  void dispose() {
    _disposed = true;
    _listeners.clear();
  }
}

final _feedInvalidationBusProvider = Provider<_FeedInvalidationBus>((ref) {
  final bus = _FeedInvalidationBus();
  ref.onDispose(bus.dispose);
  return bus;
});

final feedProvider =
    FutureProvider.autoDispose.family<PagedResponse<Post>, int>((ref, page) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) {
    return PagedResponse<Post>(
      content: const [],
      page: page,
      size: 20,
      totalElements: 0,
      totalPages: 0,
      last: true,
    );
  }
  if (page == 0) {
    final bus = ref.read(_feedInvalidationBusProvider);
    ref.onDispose(() {
      Future.microtask(() => bus.notifyInvalidated(uid));
    });
  }
  return ref.read(socialRepositoryProvider).getFeed(page: page);
});

final commentsProvider =
    FutureProvider.autoDispose.family<List<Comment>, int>((ref, postId) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const [];
  return ref.read(socialRepositoryProvider).getComments(postId);
});

final blockedUsersProvider =
    FutureProvider.autoDispose<List<BlockedUser>>((ref) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const [];
  return ref.read(socialRepositoryProvider).listBlockedUsers();
});

/// Invalidates both `'all'` and `'friends'` feed slices cleanly after create,
/// delete, block, or reaction mutations.
void invalidateAllFeeds(WidgetRef ref) {
  ref.invalidate(feedProvider(0));
  ref.invalidate(paginatedFeedProvider('all'));
  ref.invalidate(paginatedFeedProvider('friends'));
}

// ---------------------------------------------------------------------------
// Paginated Social Feed ('all' | 'friends')

class PaginatedFeedState {
  final List<Post> items;
  final int page;
  final bool hasMore;
  final bool isLoading;
  final bool loadingMore;
  final Object? error;

  const PaginatedFeedState({
    this.items = const [],
    this.page = 0,
    this.hasMore = false,
    this.isLoading = false,
    this.loadingMore = false,
    this.error,
  });

  bool get hasError => error != null;
  bool get isEmpty => !isLoading && items.isEmpty;

  PaginatedFeedState copyWith({
    List<Post>? items,
    int? page,
    bool? hasMore,
    bool? isLoading,
    bool? loadingMore,
    Object? error,
    bool clearError = false,
  }) =>
      PaginatedFeedState(
        items: items ?? this.items,
        page: page ?? this.page,
        hasMore: hasMore ?? this.hasMore,
        isLoading: isLoading ?? this.isLoading,
        loadingMore: loadingMore ?? this.loadingMore,
        error: clearError ? null : (error ?? this.error),
      );
}

class PaginatedFeedNotifier extends StateNotifier<PaginatedFeedState> {
  static const int _pageSize = 20;

  final Ref _ref;
  final bool _isFriends;
  final bool _loggedIn;
  int _generation = 0;
  bool _refreshing = false;

  PaginatedFeedNotifier(
    this._ref, {
    required bool isFriends,
    required bool loggedIn,
  })  : _isFriends = isFriends,
        _loggedIn = loggedIn,
        super(loggedIn ? const PaginatedFeedState(isLoading: true) : const PaginatedFeedState()) {
    if (loggedIn && isFriends) {
      _fetchFriendsPage(0, reset: true);
    }
  }

  bool get hasMore => state.hasMore;
  bool get loadingMore => state.loadingMore;

  void onFeedPageZeroChanged(AsyncValue<PagedResponse<Post>> next) {
    if (!mounted || !_loggedIn) return;
    if (next.isLoading) {
      _generation++;
      _refreshing = true;
      if (state.items.isEmpty) {
        state = state.copyWith(isLoading: true, loadingMore: false, clearError: true);
      } else if (state.loadingMore) {
        state = state.copyWith(loadingMore: false);
      }
      return;
    }
    _refreshing = false;
    if (next.hasError) {
      state = state.copyWith(
        isLoading: false,
        loadingMore: false,
        error: next.error,
      );
      return;
    }
    final data = next.valueOrNull;
    if (data != null) {
      _applyFirstPage(data);
    }
  }

  void _applyFirstPage(PagedResponse<Post> data, {bool bumpGeneration = true}) {
    if (!mounted) return;
    if (bumpGeneration) _generation++;
    state = PaginatedFeedState(
      items: List<Post>.unmodifiable(data.content),
      page: data.page,
      hasMore: !data.last,
      isLoading: false,
      loadingMore: false,
    );
  }

  Future<void> _fetchFriendsPage(int page, {required bool reset}) async {
    final gen = reset ? ++_generation : _generation;
    if (reset) _refreshing = true;
    try {
      final res = await _ref
          .read(socialRepositoryProvider)
          .getFriendsFeed(page: page, size: _pageSize);
      if (!mounted || gen != _generation) return;
      if (reset) {
        _applyFirstPage(res, bumpGeneration: false);
      } else {
        _appendPage(res);
      }
    } catch (e) {
      if (!mounted || gen != _generation) return;
      state = state.copyWith(
        isLoading: false,
        loadingMore: false,
        error: e,
      );
    } finally {
      if (reset && gen == _generation) {
        _refreshing = false;
      }
    }
  }

  void _appendPage(PagedResponse<Post> res) {
    if (!mounted) return;
    final existingIds = {for (final p in state.items) p.id};
    final merged = <Post>[
      ...state.items,
      for (final p in res.content)
        if (existingIds.add(p.id)) p,
    ];
    state = state.copyWith(
      items: List<Post>.unmodifiable(merged),
      page: res.page,
      hasMore: !res.last,
      isLoading: false,
      loadingMore: false,
      clearError: true,
    );
  }

  Future<void> refresh() async {
    if (!_loggedIn || !mounted) return;
    if (!_isFriends) {
      final gen = ++_generation;
      _refreshing = true;
      if (state.loadingMore) {
        state = state.copyWith(loadingMore: false, clearError: true);
      }
      try {
        final page0 = await _ref.refresh(feedProvider(0).future);
        if (!mounted || gen != _generation) return;
        _applyFirstPage(page0, bumpGeneration: false);
      } catch (e) {
        if (!mounted || gen != _generation) return;
        state = state.copyWith(
          isLoading: false,
          loadingMore: false,
          error: e,
        );
      } finally {
        if (gen == _generation) {
          _refreshing = false;
        }
      }
      return;
    }
    if (state.items.isEmpty) {
      state = state.copyWith(isLoading: true, loadingMore: false, clearError: true);
    } else if (state.loadingMore) {
      state = state.copyWith(loadingMore: false, clearError: true);
    }
    await _fetchFriendsPage(0, reset: true);
  }

  Future<void> loadMore() async {
    if (!_loggedIn || !mounted) return;
    if (!state.hasMore || state.loadingMore || state.isLoading || _refreshing) return;
    final gen = _generation;
    final nextPage = state.page + 1;
    state = state.copyWith(loadingMore: true, clearError: true);
    if (_isFriends) {
      await _fetchFriendsPage(nextPage, reset: false);
      return;
    }
    try {
      final res = await _ref
          .read(socialRepositoryProvider)
          .getFeed(page: nextPage, size: _pageSize);
      if (!mounted || gen != _generation) return;
      _appendPage(res);
    } catch (e) {
      if (!mounted || gen != _generation) return;
      state = state.copyWith(loadingMore: false, error: e);
    }
  }
}

/// Paginated social feed provider supporting `'all'` and `'friends'` modes.
///
/// Automatically resets on logout/account switch (`currentUserIdProvider`) and stays
/// synced whenever external call sites invoke `ref.invalidate(feedProvider(0))`.
final paginatedFeedProvider = StateNotifierProvider.autoDispose
    .family<PaginatedFeedNotifier, PaginatedFeedState, String>((ref, mode) {
  final uid = ref.watch(currentUserIdProvider);
  final isFriends = mode.trim().toLowerCase() == 'friends';
  final notifier = PaginatedFeedNotifier(
    ref,
    isFriends: isFriends,
    loggedIn: uid != null,
  );
  if (uid != null) {
    if (!isFriends) {
      ref.listen<AsyncValue<PagedResponse<Post>>>(
        feedProvider(0),
        (_, next) => notifier.onFeedPageZeroChanged(next),
        fireImmediately: true,
      );
    } else {
      final bus = ref.read(_feedInvalidationBusProvider);
      void onFeedInvalidated(int invalidatedUid) {
        if (invalidatedUid == uid) {
          notifier.refresh();
        }
      }

      bus.addListener(onFeedInvalidated);
      ref.onDispose(() => bus.removeListener(onFeedInvalidated));

      // If feedProvider(0) already exists (e.g. user visited 'all' first), keep it
      // live silently so repeated ref.invalidate(feedProvider(0)) calls continue
      // firing its onDispose hook without adding an extra fetch on mount.
      if (ref.exists(feedProvider(0))) {
        ref.listen<AsyncValue<PagedResponse<Post>>>(
          feedProvider(0),
          (_, __) {},
        );
      }
    }
  }
  return notifier;
});

// ---------------------------------------------------------------------------
// Paginated Post Comments

class PaginatedCommentsState {
  final List<Comment> items;
  final int page;
  final bool hasMore;
  final bool isLoading;
  final bool loadingMore;
  final Object? error;

  const PaginatedCommentsState({
    this.items = const [],
    this.page = 0,
    this.hasMore = false,
    this.isLoading = false,
    this.loadingMore = false,
    this.error,
  });

  bool get hasError => error != null;
  bool get isEmpty => !isLoading && items.isEmpty;

  PaginatedCommentsState copyWith({
    List<Comment>? items,
    int? page,
    bool? hasMore,
    bool? isLoading,
    bool? loadingMore,
    Object? error,
    bool clearError = false,
  }) =>
      PaginatedCommentsState(
        items: items ?? this.items,
        page: page ?? this.page,
        hasMore: hasMore ?? this.hasMore,
        isLoading: isLoading ?? this.isLoading,
        loadingMore: loadingMore ?? this.loadingMore,
        error: clearError ? null : (error ?? this.error),
      );
}

class PaginatedCommentsNotifier extends StateNotifier<PaginatedCommentsState> {
  static const int _pageSize = 20;

  final Ref _ref;
  final int _postId;
  final bool _loggedIn;
  int _generation = 0;
  bool _refreshing = false;
  final Set<int> _locallyAppendedIds = {};
  final List<Comment> _appendedDuringReset = [];

  PaginatedCommentsNotifier(
    this._ref,
    this._postId, {
    required bool loggedIn,
  })  : _loggedIn = loggedIn,
        super(
          loggedIn
              ? const PaginatedCommentsState(isLoading: true)
              : const PaginatedCommentsState(),
        ) {
    if (loggedIn) {
      _loadPage(0, reset: true);
    }
  }

  bool get hasMore => state.hasMore;
  bool get loadingMore => state.loadingMore;

  Future<void> _loadPage(int page, {required bool reset}) async {
    final gen = reset ? ++_generation : _generation;
    if (reset) {
      _refreshing = true;
      _appendedDuringReset.clear();
    }
    try {
      final res = await _ref
          .read(socialRepositoryProvider)
          .getCommentsPaged(_postId, page: page, size: _pageSize);
      if (!mounted || gen != _generation) return;
      if (reset) {
        _locallyAppendedIds.clear();
        final seen = {for (final c in res.content) c.id};
        final merged = <Comment>[...res.content];
        for (final c in _appendedDuringReset) {
          if (seen.add(c.id)) {
            merged.add(c);
            if (!res.last) {
              _locallyAppendedIds.add(c.id);
            }
          }
        }
        _appendedDuringReset.clear();
        state = PaginatedCommentsState(
          items: List<Comment>.unmodifiable(merged),
          page: res.page,
          hasMore: !res.last,
          isLoading: false,
          loadingMore: false,
        );
      } else {
        final baseItems = <Comment>[];
        final pendingTail = <Comment>[];
        for (final c in state.items) {
          if (_locallyAppendedIds.contains(c.id)) {
            pendingTail.add(c);
          } else {
            baseItems.add(c);
          }
        }
        final seen = {for (final c in baseItems) c.id};
        final merged = <Comment>[
          ...baseItems,
          for (final c in res.content)
            if (seen.add(c.id)) c,
        ];
        for (final c in res.content) {
          _locallyAppendedIds.remove(c.id);
        }
        for (final c in pendingTail) {
          if (seen.add(c.id)) {
            merged.add(c);
          }
        }
        if (res.last) {
          _locallyAppendedIds.clear();
        }
        state = state.copyWith(
          items: List<Comment>.unmodifiable(merged),
          page: res.page,
          hasMore: !res.last,
          isLoading: false,
          loadingMore: false,
          clearError: true,
        );
      }
    } catch (e) {
      if (!mounted || gen != _generation) return;
      state = state.copyWith(isLoading: false, loadingMore: false, error: e);
    } finally {
      if (reset && gen == _generation) {
        _refreshing = false;
        _appendedDuringReset.clear();
      }
    }
  }

  /// Appends a newly created comment cleanly without collapsing already-loaded
  /// pages back to page 0. Deduplicates by `id` and preserves chronological
  /// order across in-flight refreshes and subsequent [loadMore] fetches.
  void appendComment(Comment created) {
    if (!mounted) return;
    if (state.items.any((c) => c.id == created.id)) return;
    if (_refreshing) {
      if (!_appendedDuringReset.any((c) => c.id == created.id)) {
        _appendedDuringReset.add(created);
      }
    } else if (state.hasMore) {
      _locallyAppendedIds.add(created.id);
    }
    state = state.copyWith(
      items: List<Comment>.unmodifiable([...state.items, created]),
      isLoading: false,
      clearError: true,
    );
  }

  Future<void> refresh() async {
    if (!_loggedIn || !mounted) return;
    if (state.items.isEmpty) {
      state = state.copyWith(isLoading: true, loadingMore: false, clearError: true);
    } else if (state.loadingMore) {
      state = state.copyWith(loadingMore: false, clearError: true);
    }
    await _loadPage(0, reset: true);
  }

  Future<void> loadMore() async {
    if (!_loggedIn || !mounted) return;
    if (!state.hasMore || state.loadingMore || state.isLoading || _refreshing) return;
    state = state.copyWith(loadingMore: true, clearError: true);
    await _loadPage(state.page + 1, reset: false);
  }

  Future<void> deleteComment(int commentId) async {
    if (!_loggedIn || !mounted) return;
    await _ref.read(socialRepositoryProvider).deleteComment(commentId);
    if (!mounted) return;
    _locallyAppendedIds.remove(commentId);
    _appendedDuringReset.removeWhere((c) => c.id == commentId);
    state = state.copyWith(
      items: List<Comment>.unmodifiable(
        state.items.where((c) => c.id != commentId),
      ),
    );
    _ref.invalidate(commentsProvider(_postId));
  }
}

final paginatedCommentsProvider = StateNotifierProvider.autoDispose
    .family<PaginatedCommentsNotifier, PaginatedCommentsState, int>((ref, postId) {
  final uid = ref.watch(currentUserIdProvider);
  return PaginatedCommentsNotifier(ref, postId, loggedIn: uid != null);
});
