import 'package:flutter/widgets.dart';

/// Implemented by a top-level page's `State` so `MainShell` can tell it to
/// scroll to top and refresh when its bottom-nav icon is double-tapped
/// (Instagram convention).
mixin ScrollsToTopOnDoubleTap<T extends StatefulWidget> on State<T> {
  void scrollToTopAndRefresh();

  /// Whether the page is scrolled to the very top (the phone's back on Home closes the app
  /// only from there; `ShellBack`).
  bool get isScrolledToTop => true;

  /// The page came into view again (a tab tap or a swipe). Tabs stay built once opened, so a
  /// page that would otherwise show what it loaded an hour ago can check here whether that is
  /// old enough to load again, quietly.
  void onTabShown() {}
}
