import 'package:flutter/widgets.dart';

/// Keeps a tab of the shell's PageView alive once it has been opened, so leaving it and coming
/// back shows it exactly as it was (data, scroll position) instead of building and loading it
/// again. The PageView still builds a tab only when it's first opened.
class KeepAliveTab extends StatefulWidget {
  const KeepAliveTab({super.key, required this.child});

  final Widget child;

  @override
  State<KeepAliveTab> createState() => _KeepAliveTabState();
}

class _KeepAliveTabState extends State<KeepAliveTab> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
