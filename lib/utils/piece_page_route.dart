import 'package:flutter/material.dart';

/// How a piece's page opens: the app's normal page route, so it comes in from the right and
/// an edge swipe takes it back on iPhone (the system back on Android). Pieces used to slide up
/// from the bottom with no back swipe (testing fix #10). [page] is kept for tests.
class PiecePageRoute<T> extends MaterialPageRoute<T> {
  PiecePageRoute({required this.page, super.settings}) : super(builder: (_) => page);

  final Widget page;
}
