import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../models/map_poi.dart';
import '../../models/place_details.dart';
import '../../theme/app_colors.dart';
import '../../utils/place_caption.dart';
import '../../utils/place_icons.dart';
import 'map_selection_modal.dart';
import 'place_details_sheet.dart';
import '../../theme/text_formats.dart';
import '../buttons/text_action.dart';

/// Offers a place tapped on the main map — a shop, a school, a café — as an
/// origin or destination.
///
/// The same [PlaceDetailsBody] the place picker shows at its foot, in a
/// card: on the main map the search card takes the foot of the screen, and
/// a stop or a held point opens a card too.
class PlaceSelectionModal extends StatelessWidget {
  const PlaceSelectionModal({
    super.key,
    required this.place,
    required this.details,
    required this.isLoading,
    required this.onSelectFrom,
    required this.onSelectTo,
    required this.onDismissRequested,
    required this.onClosed,
    required this.isClosing,
  });

  final MapPoi place;

  /// What Nominatim knows, null while [isLoading], when it knows nothing,
  /// or when the rider turned place details off.
  final PlaceDetails? details;
  final bool isLoading;
  final VoidCallback onSelectFrom;
  final VoidCallback onSelectTo;
  final VoidCallback onDismissRequested;
  final VoidCallback onClosed;
  final bool isClosing;

  @override
  Widget build(BuildContext context) {
    return MapSelectionModal(
      identity: place.ref,
      isClosing: isClosing,
      onClosed: onClosed,
      onDismissRequested: onDismissRequested,
      horizontalPadding: 28,
      maxCardWidth: 360,
      cardPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: PlaceDetailsBody.place(
              icon: placeIcon('PLACE'),
              title: place.name,
              caption: null,
              category: categoryLabel(place.kind),
              details: details,
              isLoading: isLoading,
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'Use this place as:',
            style: TextFormats.bodyMedium.copyWith(
              color: AppColors.black.withValues(alpha: 0.6),
            ),
          ),
          const SizedBox(height: 12),
          OriginDestinationPicker(
            onSelectFrom: onSelectFrom,
            onSelectTo: onSelectTo,
          ),
          const SizedBox(height: 18),
          Center(
            child: TextAction(
              icon: LucideIcons.x,
              label: 'Dismiss',
              onTap: onDismissRequested,
            ),
          ),
        ],
      ),
    );
  }
}
