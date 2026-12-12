import '../models/itinerary.dart';
import 'journey_colors.dart' show isStreetLeg;

enum DisplayLegType { normal, transfer }

class DisplayLegInfo {
  final Leg leg;
  final DisplayLegType type;

  const DisplayLegInfo({required this.leg, this.type = DisplayLegType.normal});

  bool get isTransfer => type == DisplayLegType.transfer;
}

/// Every leg of [legs], in order, each marked as a change or not.
///
/// None is left out, however short: a station searched by its stop id
/// starts on the platform, and a walk from a point on the street, however
/// short, is the first thing the rider does and what the journey's
/// departure time counts from.
List<DisplayLegInfo> buildDisplayLegs(List<Leg> legs) => [
  for (final (i, leg) in legs.indexed)
    DisplayLegInfo(
      leg: leg,
      type: _shouldShowAsTransfer(legs, i)
          ? DisplayLegType.transfer
          : DisplayLegType.normal,
    ),
];

/// A street leg with a ride on either side of it is a change, whatever the
/// distance.
///
/// Getting between two services is one act to the traveller — the question is
/// "have I time, and which platform", not "how far".
///
/// Being at an edge is the whole of the distinction: the leg that gets you
/// *to* the first stop, or home from the last, is your own journey rather
/// than a change between someone else's services.
///
/// Two walks in a row are no change: the first gets somewhere the journey
/// stops at, the second leaves it again, as a trip with a journey joined on
/// from where it ended does (see `appendJourney`). Each is a walk of its
/// own.
bool _shouldShowAsTransfer(List<Leg> legs, int index) {
  final leg = legs[index];
  if (!isStreetLeg(leg.mode)) return false;
  final isEdge = index == 0 || index == legs.length - 1;
  if (isEdge) return false;
  bool walks(int i) => legs[i].mode == 'WALK';
  final atStopover = walks(index) && (walks(index - 1) || walks(index + 1));
  return !atStopover;
}

/// Names the planner uses for the query's own origin and destination when
/// those were plain coordinates rather than stops.
///
/// A journey planned from a map pin to an address comes back as
/// `START → S+U Hauptbahnhof → Flughafen BER → END`: the real places are
/// there, just never on the outermost edges. Anything showing an endpoint
/// to a person has to look past them.
const Set<String> kPlaceholderEndpointNames = {'START', 'END'};

bool isPlaceholderEndpointName(String? name) {
  if (name == null) return true;
  final trimmed = name.trim();
  if (trimmed.isEmpty) return true;
  return kPlaceholderEndpointNames.contains(trimmed.toUpperCase());
}

/// What to call the start or the end of a journey, given the planner's
/// [name] for it: that, unless it is a placeholder, else the name the
/// journey was [searched] by, else [fallback].
String endpointLabel(
  String? name, {
  String? searched,
  required String fallback,
}) {
  if (!isPlaceholderEndpointName(name)) return name!.trim();
  if (!isPlaceholderEndpointName(searched)) return searched!.trim();
  return fallback;
}

/// What the end of [legs] is called on the journey's last row.
String destinationLabel(List<Leg> legs, {String? searched}) {
  if (legs.isEmpty) return searched ?? 'Destination';
  return endpointLabel(
    legs.last.toName,
    searched: searched,
    fallback: 'Destination',
  );
}

/// The first real place name at the start of [legs] — normally the stop
/// where the traveller boards, when the journey opens with a walk from an
/// unnamed point.
///
/// Returns null when nothing in the itinerary is named, which happens for a
/// walk between two coordinates. Callers decide what to show instead.
String? resolveOriginName(List<Leg> legs) {
  for (final leg in legs) {
    for (final name in [leg.fromName, leg.toName]) {
      if (!isPlaceholderEndpointName(name)) return name.trim();
    }
  }
  return null;
}

/// The last real place name in [legs] — normally the stop where the
/// traveller gets off. See [resolveOriginName] for the null case.
String? resolveDestinationName(List<Leg> legs) {
  for (final leg in legs.reversed) {
    for (final name in [leg.toName, leg.fromName]) {
      if (!isPlaceholderEndpointName(name)) return name.trim();
    }
  }
  return null;
}
