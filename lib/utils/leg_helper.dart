import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../constants/mode_looks.dart';
import '../models/transitous/enums.dart';

/// The icon of a leg's [mode], as the server spells it. A mode this build
/// does not know gets a question mark.
IconData getLegIcon(String mode) =>
    kModeLooks[TransitMode.fromWire(mode)]?.icon ??
    LucideIcons.circleQuestionMark;

/// The name of a leg's [mode], as the server spells it. A mode this build
/// does not know keeps the server's word.
String getTransitModeName(String mode) =>
    kModeLooks[TransitMode.fromWire(mode)]?.name ?? mode;
