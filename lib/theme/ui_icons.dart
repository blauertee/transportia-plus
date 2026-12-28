import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../utils/transportia_icons.dart';

/// Every icon the app draws, by what it means.
///
/// An icon lets a rider recognise a thing or an action at a glance. Before
/// adding, changing or reusing one, check that it is:
///
/// 1. Clear: one idea, by a familiar metaphor (magnifier = search).
/// 2. Simple: only the detail it needs, with a silhouette of its own.
/// 3. Consistent: the same stroke, corners, perspective and fill as the rest,
///    and one meaning in the whole app. Look here first: a thing that has an
///    icon keeps it, and an icon that has a meaning gets no second one.
/// 4. Legible: crisp at its smallest size (16 to 24 px), light and dark.
/// 5. Accessible: enough contrast, a tap target of 44 to 48 px, a label for
///    screen readers, and never told apart by colour alone.
/// 6. Purposeful: it helps scanning, breaks up a wall of text, stands in for
///    a missing label or saves room. If it does none of these, leave it out;
///    if it could mean two things, put a word beside it.
///
/// Take it from Lucide. Draw our own ([TransportiaIcons]) only when Lucide
/// has nothing that says it.
///
/// Name a member after what it means, never after how it looks. How a
/// transport mode looks is in `kModeLooks`; the icons riders pick and save by
/// name are in `AppIcons`.
abstract final class UiIcons {
  // The app's places.
  static const IconData searchTab = LucideIcons.route;
  static const IconData timetables = LucideIcons.listClock;
  static const IconData savedTrips = LucideIcons.bookmark;
  static const IconData settings = LucideIcons.settings;

  /// Every journey of a search drawn together.
  static const IconData mesh = TransportiaIcons.mesh;
  static const IconData list = LucideIcons.list;

  // Controls.
  static const IconData search = LucideIcons.search;
  static const IconData close = LucideIcons.x;
  static const IconData back = LucideIcons.chevronLeft;

  /// Leads on: to a page, an answer, the next one along.
  static const IconData next = LucideIcons.chevronRight;
  static const IconData expand = LucideIcons.chevronDown;
  static const IconData collapse = LucideIcons.chevronUp;
  static const IconData earlier = LucideIcons.chevronsLeft;
  static const IconData later = LucideIcons.chevronsRight;
  static const IconData add = LucideIcons.plus;
  static const IconData remove = LucideIcons.trash2;
  static const IconData edit = LucideIcons.pencil;
  static const IconData more = LucideIcons.ellipsis;
  static const IconData drag = LucideIcons.gripVertical;
  static const IconData swap = LucideIcons.arrowUpDown;
  static const IconData copy = LucideIcons.copy;
  static const IconData share = LucideIcons.share2;
  static const IconData open = LucideIcons.arrowRight;
  static const IconData openExternally = LucideIcons.externalLink;
  static const IconData refresh = LucideIcons.refreshCw;
  static const IconData reset = LucideIcons.rotateCcw;
  static const IconData replace = LucideIcons.replace;
  static const IconData favourite = LucideIcons.heart;

  /// Done, or the one selected.
  static const IconData check = LucideIcons.check;

  /// One of several that can be picked, picked or not.
  static const IconData picked = LucideIcons.circleCheck;
  static const IconData notPicked = LucideIcons.circle;

  // How things stand.
  static const IconData info = LucideIcons.info;

  /// Something to know before relying on it; [problem] is worse.
  static const IconData warning = LucideIcons.triangleAlert;

  /// It does not work out: a missed change, a cancelled ride.
  static const IconData problem = LucideIcons.octagonAlert;
  static const IconData error = LucideIcons.circleX;
  static const IconData confirmed = LucideIcons.circleCheck;
  static const IconData denied = LucideIcons.x;
  static const IconData blocked = LucideIcons.lock;

  // Where.
  static const IconData myLocation = LucideIcons.locateFixed;
  static const IconData place = LucideIcons.mapPin;
  static const IconData stop = LucideIcons.signpost;
  static const IconData viaStop = LucideIcons.mapPin;
  static const IconData origin = LucideIcons.circleDot;
  static const IconData destination = LucideIcons.flag;

  /// From here to there, between two names or towards the edge of a map.
  static const IconData towards = LucideIcons.arrowRight;
  static const IconData walkTo = LucideIcons.arrowDown;
  static const IconData map = LucideIcons.map;

  /// The map keeps the rider in its middle.
  static const IconData autoCenter = LucideIcons.focus;
  static const IconData floor = LucideIcons.building;
  static const IconData phone = LucideIcons.phone;
  static const IconData website = LucideIcons.globe;
  static const IconData placeDetails = LucideIcons.store;

  // When.
  static const IconData timeOfDay = LucideIcons.clock;
  static const IconData duration = LucideIcons.clock;

  /// The most time something may take.
  static const IconData timeBudget = LucideIcons.timer;
  static const IconData extraTime = LucideIcons.clockPlus;
  static const IconData offSchedule = LucideIcons.clockAlert;
  static const IconData scheduledOnly = LucideIcons.calendarClock;
  static const IconData date = LucideIcons.calendar;
  static const IconData pickDate = LucideIcons.calendarDays;
  static const IconData otherDay = LucideIcons.calendarX;

  /// Gets in after the time asked to be there by.
  static const IconData tooLate = LucideIcons.alarmClock;

  /// Past trips, recent searches, older versions.
  static const IconData history = LucideIcons.history;

  // A journey and its rides.
  static const IconData changes = LucideIcons.arrowLeftRight;
  static const IconData fare = LucideIcons.ticket;

  /// The price among a ride's tags, which #198 reworks.
  static const IconData priceTag = LucideIcons.coins;
  static const IconData live = LucideIcons.radio;
  static const IconData cancelled = LucideIcons.x;
  static const IconData calories = LucideIcons.flame;
  static const IconData distance = LucideIcons.ruler;
  static const IconData operator = LucideIcons.building;
  static const IconData lineName = LucideIcons.route;
  static const IconData staysSeated = LucideIcons.link;
  static const IconData shortest = LucideIcons.timer;
  static const IconData firstToArrive = LucideIcons.flag;
  static const IconData faster = LucideIcons.zap;
  static const IconData unknownMode = LucideIcons.circleQuestionMark;

  // Saved trips and their plans.
  static const IconData saved = LucideIcons.bookmarkCheck;
  static const IconData newTrip = LucideIcons.bookmarkPlus;

  /// A trip with several plans.
  static const IconData plans = LucideIcons.layers;
  static const IconData addToPlan = LucideIcons.circlePlus;
  static const IconData makeFirstPlan = LucideIcons.arrowUpToLine;

  /// A stretch more at either end of a trip.
  static const IconData extendTrip = LucideIcons.mapPinPlus;

  /// Another way on from a stop. Turned upside down, so it runs down as the
  /// Mesh does.
  static const IconData backup = LucideIcons.split;

  /// Other ways to a ride that is kept. Turned upside down, as [backup].
  static const IconData waysToCatch = LucideIcons.merge;

  /// A ride that is kept while the rest of the journey changes.
  static const IconData heldRide = LucideIcons.lock;

  // Search options.
  static const IconData options = LucideIcons.slidersHorizontal;
  static const IconData quickIcons = LucideIcons.layoutGrid;
  static const IconData optionsFolded = LucideIcons.chevronsDownUp;
  static const IconData optionsUnfolded = LucideIcons.chevronsUpDown;
  static const IconData walking = LucideIcons.footprints;
  static const IconData pace = LucideIcons.gauge;
  static const IconData stepFree = LucideIcons.accessibility;
  static const IconData sharedVehicle = LucideIcons.scooter;
  static const IconData myProviders = LucideIcons.userCheck;
  static const IconData bikeOnBoard = LucideIcons.bike;
  static const IconData carOnBoard = LucideIcons.car;
  static const IconData noReservation = TransportiaIcons.seatOff;
  static const IconData unlimited = LucideIcons.infinity;

  /// The way from the station goes as the way to it, or is set on its own.
  static const IconData linked = LucideIcons.link2;
  static const IconData unlinked = LucideIcons.unlink2;
  static const IconData inclines = LucideIcons.mountain;
  static const IconData noDetour = LucideIcons.moveRight;
  static const IconData smallDetour = LucideIcons.spline;
  static const IconData largeDetour = LucideIcons.waypoints;

  // Settings pages and what is on them.
  static const IconData appearance = LucideIcons.palette;
  static const IconData appTheme = LucideIcons.sunMoon;
  static const IconData light = LucideIcons.sun;
  static const IconData dark = LucideIcons.moon;
  static const IconData resultsView = LucideIcons.listTree;
  static const IconData vibration = LucideIcons.vibrate;
  static const IconData advanced = LucideIcons.terminal;
  static const IconData gtfsFields = LucideIcons.codeXml;
  static const IconData logs = LucideIcons.scrollText;
  static const IconData automatic = LucideIcons.wandSparkles;
  static const IconData impeller = LucideIcons.cpu;
  static const IconData hybridComposition = LucideIcons.layers;
  static const IconData surfaceView = LucideIcons.frame;
  static const IconData server = LucideIcons.server;
  static const IconData legal = LucideIcons.scale;
  static const IconData terms = LucideIcons.fileText;
  static const IconData privacy = LucideIcons.shieldCheck;
  static const IconData bug = LucideIcons.bug;
  static const IconData email = LucideIcons.mail;

  // Calendar sync.
  static const IconData calendarSync = LucideIcons.calendarSync;
  static const IconData addToCalendar = LucideIcons.calendarPlus;
  static const IconData leaveCalendar = LucideIcons.calendarX;
  static const IconData thisPhone = LucideIcons.smartphone;
  static const IconData online = LucideIcons.cloud;

  // Files in and out.
  static const IconData geoData = LucideIcons.mapPinned;
  static const IconData exportFile = LucideIcons.fileUp;
  static const IconData importFile = LucideIcons.fileDown;
  static const IconData pickFile = LucideIcons.folderOpen;

  /// KML is what is inside a KMZ, so it is the same package, opened.
  static const IconData kmz = LucideIcons.package;
  static const IconData kml = LucideIcons.packageOpen;
  static const IconData gpx = LucideIcons.navigation;
  static const IconData geoJson = LucideIcons.braces;
  static const IconData onlyAdds = LucideIcons.listPlus;
  static const IconData tracks = LucideIcons.lineSquiggle;
  static const IconData backupFile = LucideIcons.archive;
  static const IconData restoreFile = LucideIcons.archiveRestore;
  static const IconData notEncrypted = LucideIcons.lockOpen;
  static const IconData leftOut = LucideIcons.eraser;
  static const IconData shareAsText = LucideIcons.text;
}
