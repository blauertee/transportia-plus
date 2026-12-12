import 'dart:async';

import 'package:flutter/widgets.dart';

import '../models/my_location.dart';
import '../models/route_field_kind.dart';
import '../models/routing_options.dart';
import '../models/routing_params.dart';
import '../models/time_selection.dart';
import '../models/transitous/server_config.dart';
import '../navigation/routes.dart';
import '../services/location_service.dart';
import '../services/routing_options_service.dart';
import '../services/saved_places_service.dart';
import '../services/server_capabilities_service.dart';
import '../services/transitous_geocode_service.dart';
import '../utils/app_log.dart';
import '../widgets/app_page_scaffold.dart';
import '../widgets/route_bottom_card.dart';
import '../widgets/time_selection_overlay.dart';
import '../widgets/validation_toast.dart';
import 'location_search_screen.dart';
import 'via_stops_screen.dart';

const String _kLog = 'SearchCard';

/// The routing screen's search card on a page of its own, to change a
/// search whose results were opened from somewhere else: taking a trip
/// further, where [fixedEnd] is the trip's own end and stays. Answers with
/// the search as changed; null when the rider went back.
class SearchCardScreen extends StatefulWidget with Screen<RoutingParams> {
  const SearchCardScreen({
    super.key,
    required this.params,
    required this.fixedEnd,
  });

  /// The search as it is, with both ends known.
  final RoutingParams params;

  /// The trip's end: the search goes on from it, or leads to it.
  final RouteFieldKind fixedEnd;

  @override
  State<SearchCardScreen> createState() => _SearchCardScreenState();
}

class _SearchCardScreenState extends State<SearchCardScreen> {
  late final TextEditingController _fromCtrl = TextEditingController(
    text: widget.params.from?.name ?? '',
  );
  late final TextEditingController _toCtrl = TextEditingController(
    text: widget.params.to?.name ?? '',
  );
  late TransitousLocationSuggestion? _from = widget.params.from;
  late TransitousLocationSuggestion? _to = widget.params.to;
  late TimeSelection _time = widget.params.time;
  late RoutingOptions _options =
      widget.params.options ?? RoutingOptionsService.optionsListenable.value;
  RoutingOptions _stored = RoutingOptionsService.optionsListenable.value;
  ServerConfig _capabilities = ServerCapabilitiesService.capabilities.value;
  final LayerLink _fieldLink = LayerLink();
  final LayerLink _timeLink = LayerLink();

  @override
  void initState() {
    super.initState();
    RoutingOptionsService.optionsListenable.addListener(_onStoredChanged);
    ServerCapabilitiesService.capabilities.addListener(_onCapabilities);
    unawaited(RoutingOptionsService.load());
  }

  @override
  void dispose() {
    RoutingOptionsService.optionsListenable.removeListener(_onStoredChanged);
    ServerCapabilitiesService.capabilities.removeListener(_onCapabilities);
    _fromCtrl.dispose();
    _toCtrl.dispose();
    super.dispose();
  }

  void _onStoredChanged() {
    if (!mounted) return;
    setState(() => _stored = RoutingOptionsService.optionsListenable.value);
  }

  void _onCapabilities() {
    if (!mounted) return;
    setState(
      () => _capabilities = ServerCapabilitiesService.capabilities.value,
    );
  }

  void _unfocus() => FocusScope.of(context).unfocus();

  /// The trip's own end says why it stays; the other is searched for.
  Future<void> _pick(RouteFieldKind field) async {
    _unfocus();
    if (field == widget.fixedEnd) {
      _sayFixed();
      return;
    }
    final from = field == RouteFieldKind.from;
    final controller = from ? _fromCtrl : _toCtrl;
    final place = await context.open(
      LocationSearchScreen(
        title: from ? 'Origin' : 'Destination',
        bucket: SavedPlacesBucket.search,
        initialQuery: controller.text,
        showMyLocation: true,
      ),
    );
    if (place == null || !mounted) return;
    if (place.isMyLocation && !await LocationService.ensurePermission()) {
      if (mounted) {
        showValidationToast(
          context,
          'Location permission required to use My Location',
        );
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      controller.text = place.name;
      if (from) {
        _from = place;
      } else {
        _to = place;
      }
    });
  }

  void _sayFixed() => showValidationToast(
    context,
    widget.fixedEnd == RouteFieldKind.from
        ? 'This is where your trip ends: it goes on from here.'
        : 'This is where your trip starts: this gets you there.',
  );

  Future<void> _pickTime() async {
    _unfocus();
    final picked = await context.open(
      TimeSelectionOverlay(currentSelection: _time),
    );
    if (picked != null && mounted) setState(() => _time = picked);
  }

  void _search(TimeSelection time) {
    final from = _from;
    final to = _to;
    if (from == null || to == null) return;
    AppLog.info(_kLog, 'Searched again');
    widget.answer(
      context,
      RoutingParams(from: from, to: to, time: time, options: _options),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppPageScaffold(
      title: 'Change search',
      padding: EdgeInsets.zero,
      body: BottomCard(
        isCollapsed: false,
        fromCtrl: _fromCtrl,
        toCtrl: _toCtrl,
        onUnfocus: _unfocus,
        onSwapRequested: _sayFixed,
        options: _options,
        storedOptions: _stored,
        capabilities: _capabilities,
        onOptionsChanged: (options) => setState(() => _options = options),
        onResetOptions: () => setState(() => _options = _stored),
        onSaveOptionsAsDefault: () =>
            unawaited(RoutingOptionsService.save(_options)),
        onAddViaStop: () => context.open(
          ViaStopsScreen(
            options: _options,
            onChanged: (options) => setState(() => _options = options),
          ),
        ),
        onFromPressed: () => unawaited(_pick(RouteFieldKind.from)),
        onToPressed: () => unawaited(_pick(RouteFieldKind.to)),
        routeFieldLink: _fieldLink,
        fromLoading: false,
        toLoading: false,
        onSearch: _search,
        timeSelectionLayerLink: _timeLink,
        onTimeSelectionTap: () => unawaited(_pickTime()),
        timeSelection: _time,
        recentTrips: const [],
        onRecentTripTap: (_) {},
      ),
    );
  }
}
