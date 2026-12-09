import 'package:flutter_test/flutter_test.dart';
import 'package:nudge_tasks/logic.dart';

void main() {
  // Wednesday, Dec 9 2026, 11:00 AM
  final now = DateTime(2026, 12, 9, 11, 0);

  group('quick add', () {
    test('tomorrow at 10am', () {
      final p = parseQuick('Call dentist tomorrow at 10am', now: now);
      expect(p.title, 'Call dentist');
      expect(p.due, '2026-12-10');
      expect(p.remindAt, DateTime(2026, 12, 10, 10).millisecondsSinceEpoch);
    });

    test('every monday', () {
      final p = parseQuick('Take out trash every monday', now: now);
      expect(p.title, 'Take out trash');
      expect(p.repeat, 'weekly');
      expect(p.due, '2026-12-14');
    });

    test('the 1st every month', () {
      final p = parseQuick('Pay rent on the 1st every month', now: now);
      expect(p.title, 'Pay rent');
      expect(p.repeat, 'monthly');
      expect(p.due, '2027-01-01');
    });

    test('plain text stays plain', () {
      final p = parseQuick('Buy 2 apples', now: now);
      expect(p.title, 'Buy 2 apples');
      expect(p.due, isNull);
      expect(p.remindAt, isNull);
    });

    test('weekday, time and important', () {
      final p = parseQuick('Email Sam friday at 3:30pm !', now: now);
      expect(p.title, 'Email Sam');
      expect(p.due, '2026-12-11');
      expect(p.star, isTrue);
      expect(p.remindAt, DateTime(2026, 12, 11, 15, 30).millisecondsSinceEpoch);
    });

    test('a time already past today rolls to tomorrow', () {
      final p = parseQuick('Meds every day at 8am', now: now);
      expect(p.repeat, 'daily');
      expect(p.due, '2026-12-10');
    });

    test('month/day date', () {
      expect(parseQuick('Renew badge 12/31', now: now).due, '2026-12-31');
      expect(parseQuick('Taxes 4/15', now: now).due, '2027-04-15');
    });
  });

  group('repeats', () {
    test('month end clamps and returns', () {
      expect(stepDate('2027-01-31', 'monthly', 31), '2027-02-28');
      expect(stepDate('2027-02-28', 'monthly', 31), '2027-03-31');
    });

    test('weekdays skip the weekend', () {
      expect(stepDate('2026-12-11', 'weekdays'), '2026-12-14');
    });

    test('overdue weekly jumps past today', () {
      final a = nextOccurrence(due: '2026-12-01', repeat: 'weekly', now: now);
      expect(a.due, '2026-12-15');
    });

    test('reminder moves with the due date', () {
      final r = DateTime(2026, 12, 9, 8).millisecondsSinceEpoch;
      final a = nextOccurrence(
          due: '2026-12-09', remindAt: r, repeat: 'daily', now: now);
      expect(a.due, '2026-12-10');
      expect(a.remindAt, DateTime(2026, 12, 10, 8).millisecondsSinceEpoch);
    });
  });
}
