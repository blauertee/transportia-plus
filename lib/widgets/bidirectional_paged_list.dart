import 'dart:math' as math;

import 'package:flutter/rendering.dart' show RenderSliver;
import 'package:flutter/widgets.dart';

import '../theme/ui_icons.dart';
import 'load_more_button.dart';

/// A list that can grow at both ends, anchored so that loading earlier items
/// does not move the ones already on screen.
///
/// [items] is one list; [centerIndex] says where the anchor sits inside it.
/// Items before the anchor are laid out in a reverse-growth sliver above it,
/// items from the anchor onwards in a normal sliver below.
class BidirectionalPagedList<T> extends StatefulWidget {
  const BidirectionalPagedList({
    super.key,
    required this.controller,
    required this.centerKey,
    required this.items,
    required this.centerIndex,
    required this.itemBuilder,
    this.headingBuilder,
    required this.hasPrevious,
    required this.hasNext,
    required this.isLoadingPrevious,
    required this.isLoadingNext,
    required this.onLoadPrevious,
    required this.onLoadNext,
    this.padding = EdgeInsets.zero,
    this.trailingExtent = 0,
    this.roomFromAnchor,
  });

  final ScrollController controller;

  /// Identifies the anchor sliver. Must be unique within the scroll view and
  /// stable across rebuilds.
  final Key centerKey;

  final List<T> items;
  final int centerIndex;
  final Widget Function(T item) itemBuilder;

  /// What goes over the item at an index of [items], such as the day that
  /// starts there; null for nothing. Loading a page can change it for items
  /// already listed: the day over the first one moves up with an earlier
  /// page of that day.
  final Widget? Function(int index)? headingBuilder;

  final bool hasPrevious;
  final bool hasNext;
  final bool isLoadingPrevious;
  final bool isLoadingNext;
  final VoidCallback onLoadPrevious;
  final VoidCallback onLoadNext;

  /// Applied to both item slivers, not to the trailing spacer.
  final EdgeInsetsGeometry padding;

  /// Empty space kept below the last item, for chrome floating over the list.
  final double trailingExtent;

  /// For a list that opens on a place within it, [centerIndex]: how much from
  /// there on is in view as it opens, at the bottom, with what comes before
  /// filling the rest. Null opens with the anchor at the top edge.
  ///
  /// The heading there then belongs to the place, and stands below the
  /// anchor: it comes with the first item from there on, and what is above
  /// must not move for it.
  final double? roomFromAnchor;

  @override
  State<BidirectionalPagedList<T>> createState() =>
      _BidirectionalPagedListState<T>();
}

class _BidirectionalPagedListState<T> extends State<BidirectionalPagedList<T>> {
  final GlobalKey _aboveKey = GlobalKey();

  /// How tall what comes before the anchor was as the list opened. The anchor
  /// is never further down than that, which would leave a gap at the top.
  /// Kept from then on: an earlier page must not move the anchor.
  double _aboveAtOpen = double.infinity;

  @override
  void initState() {
    super.initState();
    if (widget.roomFromAnchor == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _measureAbove();
    });
  }

  /// Exact where it matters: when it does not fill the room above the anchor,
  /// all of it has been laid out.
  void _measureAbove() {
    final above = _aboveKey.currentContext?.findRenderObject();
    if (above is! RenderSliver) return;
    setState(() => _aboveAtOpen = above.geometry!.scrollExtent);
  }

  Widget? _headingOf(int index) =>
      index < widget.items.length ? widget.headingBuilder?.call(index) : null;

  /// Whether the anchor's heading stands above the anchor. An earlier page
  /// can take it away, and below the anchor that would move every item on
  /// screen. With nothing above there is no scrolling up to it, so it then
  /// goes below.
  bool get _isAnchorHeadingAbove =>
      widget.roomFromAnchor == null &&
      (widget.hasPrevious || widget.centerIndex > 0);

  @override
  Widget build(BuildContext context) {
    final room = widget.roomFromAnchor;
    if (room == null) return _buildList(anchor: 0);
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight;
        final above = math.min(_aboveAtOpen, math.max(0, height - room));
        return _buildList(anchor: above / height);
      },
    );
  }

  /// The list, its anchor at [anchor] of its height.
  Widget _buildList({required double anchor}) {
    final BidirectionalPagedList(
      :centerIndex,
      :hasPrevious,
      :hasNext,
      :items,
      :padding,
    ) = widget;
    final anchorHeading = _headingOf(centerIndex);
    final headingAbove = _isAnchorHeadingAbove ? anchorHeading : null;
    final headingBelow = _isAnchorHeadingAbove ? null : anchorHeading;

    return CustomScrollView(
      controller: widget.controller,
      center: widget.centerKey,
      anchor: anchor,
      slivers: [
        SliverPadding(
          key: _aboveKey,
          padding: padding,
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                if (headingAbove == null) return _buildBefore(index);
                return index == 0 ? headingAbove : _buildBefore(index - 1);
              },
              childCount:
                  (headingAbove == null ? 0 : 1) +
                  centerIndex +
                  (hasPrevious ? 1 : 0),
            ),
          ),
        ),
        SliverPadding(
          key: widget.centerKey,
          padding: padding,
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, index) => _buildAfter(index, headingBelow),
              childCount: items.length - centerIndex + (hasNext ? 1 : 0),
            ),
          ),
        ),
        SliverToBoxAdapter(child: SizedBox(height: widget.trailingExtent)),
      ],
    );
  }

  Widget _withHeading(Widget? heading, Widget item) => heading == null
      ? item
      : Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [heading, item],
        );

  /// Within a reverse-growth sliver, index 0 is adjacent to the center
  /// anchor, so items are listed nearest-first with the "See previous"
  /// button last — farthest away, requiring a scroll up to reach it.
  Widget _buildBefore(int index) {
    if (index < widget.centerIndex) {
      final at = widget.centerIndex - 1 - index;
      return _withHeading(_headingOf(at), widget.itemBuilder(widget.items[at]));
    }
    return LoadMoreButton(
      onTap: widget.onLoadPrevious,
      isLoading: widget.isLoadingPrevious,
      label: 'See previous',
      icon: UiIcons.collapse,
    );
  }

  Widget _buildAfter(int index, Widget? anchorHeading) {
    final at = widget.centerIndex + index;
    if (at < widget.items.length) {
      return _withHeading(
        index == 0 ? anchorHeading : _headingOf(at),
        widget.itemBuilder(widget.items[at]),
      );
    }
    return LoadMoreButton(
      onTap: widget.onLoadNext,
      isLoading: widget.isLoadingNext,
    );
  }
}

/// Scrolls up to a "See previous" button that has appeared above the anchor,
/// so the list opens with it whole on screen.
///
/// The list opens at its anchor, which leaves the button above the top edge.
/// Showing only part of it is no help: the text and the tap target sit in
/// its middle, so a tap on the part left showing misses.
///
/// Call after the frame that first renders the button.
void scrollToSeePrevious(ScrollController controller) {
  if (!controller.hasClients) return;
  controller.jumpTo(controller.position.minScrollExtent);
}
