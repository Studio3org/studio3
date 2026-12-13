import 'package:flutter/material.dart';

import '../../models/feed_preview_item.dart';
import '../../services/social_service.dart';
import '../../utils/require_login.dart';
import '../follow_button.dart';

/// Shared follow-toggle wiring for piece/scene detail pages, mirroring
/// ProfilePage's `_toggleFollow` (busy-guard, optimistic update reconciled with the
/// server's answer, rollback + error SnackBar) against the same [SocialService]
/// follow/unfollow endpoints.
mixin DetailFollowState<T extends StatefulWidget> on State<T> {
  FollowState followState = FollowState.none;

  /// Kept false: the toggle is optimistic, so the button shows its new label, not a
  /// spinner. Taps while a request is out are ignored ([_followInFlight]).
  bool followBusy = false;
  bool _followInFlight = false;

  /// The artist's username (without a leading '@') to follow/unfollow.
  String get followUsername;

  void applyFollowState(FeedPreviewItem item) {
    if (!mounted) return;
    setState(() {
      followState =
          item.authorIsFollowing ? FollowState.following : FollowState.none;
    });
  }

  Future<void> toggleFollow() async {
    if (_followInFlight || followUsername.isEmpty) return;
    if (!await requireLogin(
      context,
      title: 'Sign in to follow',
      message: 'Log in or create a free account to follow artists.',
    )) {
      return;
    }
    if (!mounted) return;
    final before = followState;
    final wasFollowingOrPending = before != FollowState.none;
    // Optimistic: the button moves at once (Following until a private account's answer
    // says Requested); the server's answer settles it, a failure puts it back.
    _followInFlight = true;
    setState(() {
      followState = wasFollowingOrPending ? FollowState.none : FollowState.following;
    });
    try {
      if (wasFollowingOrPending) {
        await SocialService.instance.unfollow(followUsername);
      } else {
        final result = await SocialService.instance.follow(followUsername);
        if (!mounted) return;
        setState(() {
          followState = result.following
              ? FollowState.following
              : (result.requested ? FollowState.pending : FollowState.none);
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => followState = before);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Something went wrong: $e')),
      );
    } finally {
      _followInFlight = false;
    }
  }
}
