import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import '../models/map_render_profile.dart';
import '../widgets/map/configured_map_platform.dart';
import '../utils/app_log.dart';

const String _kLog = 'MapRendering';

/// How maps are drawn on this phone (`android/.../MapRendering.kt` is the
/// other end, and decides). Some older GPUs leave the map blank, or crash,
/// with maplibre_gl's defaults; the advanced settings can override the
/// choice.
class MapRenderingService extends ChangeNotifier {
  MapRenderingService._(this._channel);

  static final MapRenderingService instance = MapRenderingService._(
    const MethodChannel('transportia/map_rendering'),
  );

  final MethodChannel _channel;

  MapRenderState _state = MapRenderState.fallback;
  MapRenderState get state => _state;

  /// Lets drafts and tests show a phone other than the one they run on.
  @visibleForTesting
  set debugState(MapRenderState state) {
    _state = state;
    notifyListeners();
  }

  /// The running Dart version, without its build details; it changes with
  /// every Flutter release.
  static String get _dartVersion => Platform.version.split(' ').first;

  /// Whether this platform has a choice at all: only Android does.
  bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Reads the choice and puts it in place for every map built afterwards.
  /// From `main()`, before the first map.
  Future<void> load() async {
    if (!isSupported) return;
    // Read at each map's creation, so a change applies to the next map.
    MapLibrePlatform.createInstance = () =>
        ConfiguredMapLibreChannel(_state.effective);
    try {
      final wire = await _channel.invokeMapMethod<Object?, Object?>('state');
      if (wire != null) _state = MapRenderState.fromWire(wire);
      _logState('Loaded');
      // The renderer for this run is already chosen; the next start is
      // automatic again.
      if (_state.overrideOutdatedFor(_dartVersion)) await setOverride(null);
    } on PlatformException catch (e) {
      AppLog.warning(_kLog, 'Keeping the defaults', error: e);
    } on MissingPluginException {
      AppLog.debug(_kLog, 'No native side; keeping the defaults');
      return;
    }
  }

  void _logState(String what) {
    final s = _state;
    AppLog.info(
      _kLog,
      '$what: ${_profile(s.effective)}, '
      '${s.isAutomatic ? 'detected' : 'set by hand'}, '
      'renderer in use ${s.rendererInUse.name}'
      '${s.mapsOff ? ', maps off' : ''}',
    );
  }

  static String _profile(MapRenderProfile p) =>
      '${p.renderer.name}/${p.composition.name}/${p.surface.name}';

  /// Turns every map off, or back on. Maps already open follow at once.
  Future<void> setMapsOff(bool mapsOff) async {
    _state = _state.withMapsOff(mapsOff);
    _logState('Maps ${mapsOff ? 'off' : 'on'}');
    notifyListeners();
    await _channel.invokeMethod<void>('setMapsOff', mapsOff);
  }

  /// Sets the profile by hand, or with null lets the app choose again.
  Future<void> setOverride(MapRenderProfile? override) async {
    _state = _state.withOverride(override, dartVersion: _dartVersion);
    _logState('Override ${override == null ? 'cleared' : 'set'}');
    notifyListeners();
    await _channel.invokeMethod<void>(
      'setOverride',
      override == null
          ? null
          : {...override.toWire(), 'dartVersion': _dartVersion},
    );
  }
}
