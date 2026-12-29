import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Keeps its child at the top of a scroll view, as [PinnedHeaderSliver] does,
/// and lets it change its height there without moving what is under it: while it
/// [isGrown] it covers more of that, or less, and the page stays as long as it
/// was. So neither a finger nor the end of a short page can bring it back and
/// forth.
class PinnedHeadSliver extends SingleChildRenderObjectWidget {
  const PinnedHeadSliver({super.key, required this.isGrown, super.child});

  /// Whether the child has another height than it takes up in the page. Only
  /// once it is scrolled up against the top.
  final bool isGrown;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPinnedHead(isGrown);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderPinnedHead).isGrown = isGrown;
}

class _RenderPinnedHead extends RenderSliverSingleBoxAdapter {
  _RenderPinnedHead(this._isGrown);

  bool _isGrown;
  set isGrown(bool value) {
    if (value == _isGrown) return;
    _isGrown = value;
    markNeedsLayout();
  }

  /// The child's height while it wasn't grown, which it keeps in the page.
  double? _inPage;

  @override
  double childMainAxisPosition(RenderObject child) => 0;

  @override
  void performLayout() {
    final constraints = this.constraints;
    child?.layout(constraints.asBoxConstraints(), parentUsesSize: true);
    final height = child?.size.height ?? 0;
    final inPage = _isGrown ? _inPage ??= height : _inPage = height;

    final room = math.max(
      0.0,
      constraints.remainingPaintExtent - constraints.overlap,
    );
    final painted = math.min(height, room);
    geometry = SliverGeometry(
      scrollExtent: inPage,
      paintOrigin: constraints.overlap,
      paintExtent: painted,
      layoutExtent: (inPage - constraints.scrollOffset).clamp(0, painted),
      maxPaintExtent: height,
      maxScrollObstructionExtent: height,
      cacheExtent: calculateCacheOffset(constraints, from: 0, to: inPage),
      hasVisualOverflow: true,
    );
  }
}
