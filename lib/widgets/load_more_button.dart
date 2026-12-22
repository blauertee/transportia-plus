import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'skeletons/skeleton_shimmer.dart';
import 'buttons/text_action.dart';

class LoadMoreButton extends StatelessWidget {
  const LoadMoreButton({
    required this.onTap,
    required this.isLoading,
    this.label = 'Load more',
    this.icon = LucideIcons.chevronDown,
    super.key,
  });

  final VoidCallback onTap;
  final bool isLoading;
  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 12),
      alignment: Alignment.center,
      child: isLoading
          ? IgnorePointer(
              child: SkeletonShimmer(
                baseColor: const Color(0xFFE2E7EC),
                highlightColor: const Color(0xFFF7F9FC),
                period: const Duration(milliseconds: 1100),
                child: Container(
                  width: 96,
                  height: 20,
                  decoration: BoxDecoration(
                    color: const Color(0xFFE2E7EC),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
            )
          : TextAction(label: label, chevron: icon, onTap: onTap),
    );
  }
}
