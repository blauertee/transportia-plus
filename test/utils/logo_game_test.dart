import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/utils/logo_game.dart';

/// Enough levels to see every number of trains and the fullest boards.
const int _kLevels = 80;

void main() {
  final games = [for (var i = 1; i <= _kLevels; i++) LogoGame(i)];

  test('a level is the same every time', () {
    String describe(LogoGame game) => [
      for (final train in game.map.trains) '${train.line} ${train.start}',
      for (final p in game.passengers) '${p.line} ${p.train} ${p.seat}',
    ].join(', ');

    expect(describe(LogoGame(9)), describe(LogoGame(9)));
    expect(describe(LogoGame(9)), isNot(describe(LogoGame(10))));
  });

  test('every level has someone in the wrong train and changes to spare', () {
    for (final game in games) {
      expect(game.isSolved, isFalse, reason: 'level ${game.level}');
      expect(game.changesLeft, greaterThan(game.fewestChanges));
    }
  });

  test('the fewest changes are what everyone is apart from their line', () {
    for (final game in games) {
      final apart = [
        for (final passenger in game.passengers)
          game.map.changesTo(passenger.line, passenger.train),
      ].reduce((a, b) => a + b);
      expect(apart, game.fewestChanges, reason: 'level ${game.level}');
    }
  });

  test('levels get harder', () {
    LogoGame level(int number) => games[number - 1];
    int free(LogoGame game) =>
        game.map.seats.expand((seats) => seats).length - game.passengers.length;

    for (final (easier, harder) in [(1, 5), (5, 15), (15, 30), (30, 60)]) {
      expect(
        level(harder).fewestChanges,
        greaterThan(level(easier).fewestChanges),
      );
      expect(free(level(harder)), lessThanOrEqualTo(free(level(easier))));
    }
  });

  test('everyone has a seat of their own that nothing covers', () {
    for (final game in games) {
      final seats = game.map.seats.expand((seats) => seats).toList();
      expect(seats.toSet(), hasLength(seats.length));
      final taken = {for (final p in game.passengers) (p.train, p.seat)};
      expect(taken, hasLength(game.passengers.length));
    }
  });

  test('trains on one track leave the same way', () {
    for (final game in games) {
      final ways = <(bool, int), bool>{};
      for (final train in game.map.trains) {
        final lane = train.isVertical ? train.start.x : train.start.y;
        final way = ways.putIfAbsent((
          train.isVertical,
          lane,
        ), () => train.leavesForwards);
        expect(train.leavesForwards, way, reason: 'level ${game.level}');
      }
    }
  });

  test('a change takes a free seat and one of the changes left', () {
    final game = LogoGame(1);
    final left = game.changesLeft;
    final passenger = game.passengers.firstWhere((p) => !game.isHome(p));
    final way = game.waysFor(passenger).single;

    game.change(passenger, way);

    expect(passenger.train, way.to);
    expect(game.inSeat(passenger.train, passenger.seat), passenger);
    expect(game.isHome(passenger), isTrue);
    expect(game.changesLeft, left - 1);
  });

  test('nobody can change to a full train', () {
    for (final game in games) {
      for (final passenger in game.passengers) {
        for (final way in game.waysFor(passenger)) {
          final riding = game.passengers.where((p) => p.train == way.to).length;
          expect(riding, lessThan(game.map.seats[way.to].length));
        }
      }
    }
  });

  test('without changes left, a level is lost unless it is solved', () {
    final game = LogoGame(1);
    final passenger = game.passengers.firstWhere(game.isHome);
    while (game.changesLeft > 0) {
      game.change(passenger, game.waysFor(passenger).single);
    }
    expect(game.isLost, isTrue);
  });
}
