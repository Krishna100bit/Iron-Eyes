import 'dart:math' as math;
import 'package:sqflite/sqflite.dart';
import '../database/db_helper.dart';

/// Running statistics of one metric for one user + exercise.
class MetricStats {
  int n;
  double mean;
  double variance;
  MetricStats({this.n = 0, this.mean = 0, this.variance = 0});
  double get std => math.sqrt(variance);
}

enum BaselineVerdict { calibrating, withinNormal, deviation, safetyLimit }

class BaselineResult {
  final BaselineVerdict verdict;
  final double value;
  final double mean;
  final double std;
  final int calibrationCount;
  const BaselineResult(this.verdict, this.value, this.mean, this.std, this.calibrationCount);
  bool get isFlag =>
      verdict == BaselineVerdict.deviation || verdict == BaselineVerdict.safetyLimit;
}

/// Definition of a metric tracked against the user's own baseline.
/// Higher value = worse for every metric used here.
class MetricSpec {
  final String key;
  final String flagLabel;
  final double safetyLimit; // fixed, never overridden
  final double calibrationMax; // reps beyond this are not allowed in baseline
  final double minStd; // floor so a very consistent user is not over-flagged
  const MetricSpec(this.key, this.flagLabel, this.safetyLimit, this.calibrationMax, this.minStd);
}

const kBenchDepth = MetricSpec('depth', 'Shallow Depth vs Your Baseline', 110, 95, 4.0);
const kBenchAsym = MetricSpec('asym', 'Uneven Lockout vs Your Baseline', 30, 22, 3.0);

enum EscalationTier { none, tier1, tier2, tier3 }

class EscalationStatus {
  final String exercise;
  final String flagKey;
  final String flagLabel;
  final EscalationTier tier;
  final int persistentSessions;
  final int daysActive;
  final int planCompletions;
  final bool needsNudge;
  final String title;
  final String message;
  const EscalationStatus({
    required this.exercise,
    required this.flagKey,
    required this.flagLabel,
    required this.tier,
    required this.persistentSessions,
    required this.daysActive,
    required this.planCompletions,
    required this.needsNudge,
    required this.title,
    required this.message,
  });
}

class PersonalizationService {
  PersonalizationService._();
  static final PersonalizationService instance = PersonalizationService._();

  static const int calibrationReps = 5;
  static const double sigmaLimit = 2.0;
  static const double slowAlpha = 0.05;

  // Escalation constants.
  static const int repeatRepsPerSession = 3; // flag must repeat 3+ reps to count
  static const int tier2Days = 14, tier2Sessions = 3;
  static const int tier3Days = 28, tier3Sessions = 5;
  static const int minPlanCompletions = 2;

  final Map<String, MetricStats> _cache = {};
  String _k(String ex, String metric) => '$ex|$metric';

  // ───────────────────────── Schema ─────────────────────────
  static Future<void> createTables(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS BASELINE (
        exercise TEXT NOT NULL,
        metric   TEXT NOT NULL,
        n        INTEGER NOT NULL,
        mean     REAL NOT NULL,
        variance REAL NOT NULL,
        updated_at TEXT NOT NULL,
        PRIMARY KEY (exercise, metric)
      )''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS FORM_FLAG (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        exercise TEXT NOT NULL,
        flag     TEXT NOT NULL,
        day      TEXT NOT NULL,
        ts       TEXT NOT NULL
      )''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS PLAN_LOG (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        exercise TEXT NOT NULL,
        flag     TEXT NOT NULL,
        day      TEXT NOT NULL
      )''');
  }

  // ───────────────────────── Baseline ─────────────────────────
  Future<void> load(String exercise) async {
    try {
      final db = await DbHelper.instance.db;
      final rows = await db.query('BASELINE', where: 'exercise = ?', whereArgs: [exercise]);
      for (final r in rows) {
        _cache[_k(exercise, r['metric'] as String)] = MetricStats(
          n: r['n'] as int,
          mean: (r['mean'] as num).toDouble(),
          variance: (r['variance'] as num).toDouble(),
        );
      }
    } catch (_) {}
  }

  int calibrationCount(String exercise, MetricSpec spec) =>
      _cache[_k(exercise, spec.key)]?.n ?? 0;

  bool isCalibrated(String exercise, MetricSpec spec) =>
      calibrationCount(exercise, spec) >= calibrationReps;

  /// Evaluate a rep metric against the personal baseline, then learn from it.
  BaselineResult evaluate(String exercise, MetricSpec spec, double value) {
    final key = _k(exercise, spec.key);
    final st = _cache.putIfAbsent(key, () => MetricStats());

    // Fixed safety limit is never overridden by a baseline.
    if (value > spec.safetyLimit) {
      return BaselineResult(BaselineVerdict.safetyLimit, value, st.mean, st.std, st.n);
    }

    if (st.n < calibrationReps) {
      // Calibration: keep only in-limit reps (Welford running stats).
      if (value <= spec.calibrationMax) {
        st.n += 1;
        final delta = value - st.mean;
        final oldMean = st.mean;
        st.mean += delta / st.n;
        // population variance via incremental formula
        st.variance = st.n == 1
            ? 0
            : ((st.n - 2) * st.variance + (value - oldMean) * (value - st.mean)) /
                (st.n - 1);
        _persist(exercise, spec.key, st);
      }
      return BaselineResult(BaselineVerdict.calibrating, value, st.mean, st.std, st.n);
    }

    final std = math.max(st.std, spec.minStd);
    final dev = (value - st.mean) / std; // one-sided: higher is worse
    if (dev > sigmaLimit) {
      return BaselineResult(BaselineVerdict.deviation, value, st.mean, std, st.n);
    }

    // Within normal -> slow update (good reps only).
    final d = value - st.mean;
    st.mean += slowAlpha * d;
    st.variance = (1 - slowAlpha) * (st.variance + slowAlpha * d * d);
    _persist(exercise, spec.key, st);
    return BaselineResult(BaselineVerdict.withinNormal, value, st.mean, std, st.n);
  }

  void _persist(String exercise, String metric, MetricStats st) {
    () async {
      try {
        final db = await DbHelper.instance.db;
        await db.insert(
          'BASELINE',
          {
            'exercise': exercise,
            'metric': metric,
            'n': st.n,
            'mean': st.mean,
            'variance': st.variance,
            'updated_at': DateTime.now().toIso8601String(),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      } catch (_) {}
    }();
  }

  Future<void> resetBaseline(String exercise) async {
    _cache.removeWhere((k, _) => k.startsWith('$exercise|'));
    final db = await DbHelper.instance.db;
    await db.delete('BASELINE', where: 'exercise = ?', whereArgs: [exercise]);
  }

  // ───────────────────────── Flags & escalation ─────────────────────────
  static String _day(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// Records an occurrence of [flagKey]; use '_rep' for every counted rep.
  void recordFlag(String exercise, String flagKey) {
    () async {
      try {
        final db = await DbHelper.instance.db;
        final now = DateTime.now();
        await db.insert('FORM_FLAG', {
          'exercise': exercise,
          'flag': flagKey,
          'day': _day(now),
          'ts': now.toIso8601String(),
        });
      } catch (_) {}
    }();
  }

  Future<void> markPlanDone(String exercise, String flagKey) async {
    final db = await DbHelper.instance.db;
    await db.insert('PLAN_LOG',
        {'exercise': exercise, 'flag': flagKey, 'day': _day(DateTime.now())});
  }

  /// Pure tier logic (rule based) – exposed for testing.
  static EscalationTier computeTier({
    required int persistentSessions,
    required int daysActive,
  }) {
    if (persistentSessions <= 0) return EscalationTier.none;
    if (persistentSessions >= tier3Sessions && daysActive >= tier3Days) {
      return EscalationTier.tier3;
    }
    if (persistentSessions >= tier2Sessions && daysActive >= tier2Days) {
      return EscalationTier.tier2;
    }
    return EscalationTier.tier1;
  }

  Future<List<EscalationStatus>> analyze() async {
    final db = await DbHelper.instance.db;
    final out = <EscalationStatus>[];
    final combos = await db.rawQuery(
        "SELECT DISTINCT exercise, flag FROM FORM_FLAG WHERE flag != '_rep'");
    for (final c in combos) {
      final ex = c['exercise'] as String;
      final flag = c['flag'] as String;

      // Days where the flag repeated (3+ reps) = persistent sessions.
      final persistentRows = await db.rawQuery(
          'SELECT day, COUNT(*) c FROM FORM_FLAG WHERE exercise=? AND flag=? '
          'GROUP BY day HAVING c >= ? ORDER BY day',
          [ex, flag, repeatRepsPerSession]);
      if (persistentRows.isEmpty) continue; // noise: ignore, keep tracking

      final persistentDays = persistentRows.map((r) => r['day'] as String).toList();
      final lastPersistent = persistentDays.last;

      // Resolved: 2+ later training days without the flag repeating.
      final laterClean = await db.rawQuery(
          "SELECT COUNT(DISTINCT day) c FROM FORM_FLAG WHERE exercise=? AND flag='_rep' AND day > ?",
          [ex, lastPersistent]);
      if ((laterClean.first['c'] as int) >= 2) continue;

      // Only count the current streak (from first persistent day after last clean gap).
      final first = DateTime.parse(persistentDays.first);
      final last = DateTime.parse(lastPersistent);
      final daysActive = last.difference(first).inDays;
      final sessions = persistentDays.length;

      final done = await db.rawQuery(
          'SELECT COUNT(*) c FROM PLAN_LOG WHERE exercise=? AND flag=?', [ex, flag]);
      final completions = done.first['c'] as int;

      var tier = computeTier(persistentSessions: sessions, daysActive: daysActive);
      var nudge = false;
      // Did they actually do the plan? If not, nudge – don't escalate yet.
      if (tier != EscalationTier.tier1 && completions < minPlanCompletions) {
        tier = EscalationTier.tier1;
        nudge = true;
      }

      final label = _flagLabel(flag);
      final text = _messageFor(flag, tier, daysActive, nudge);
      out.add(EscalationStatus(
        exercise: ex,
        flagKey: flag,
        flagLabel: label,
        tier: tier,
        persistentSessions: sessions,
        daysActive: daysActive,
        planCompletions: completions,
        needsNudge: nudge,
        title: text.$1,
        message: text.$2,
      ));
    }
    out.sort((a, b) => b.tier.index.compareTo(a.tier.index));
    return out;
  }

  static String _flagLabel(String key) {
    switch (key) {
      case 'asym':
        return 'Uneven lockout (left vs right)';
      case 'depth':
        return 'Shallow depth';
      default:
        return key;
    }
  }

  static (String, String) _messageFor(String key, EscalationTier tier, int days, bool nudge) {
    final isAsym = key == 'asym';
    switch (tier) {
      case EscalationTier.tier1:
        return (
          nudge ? 'Tier 1 · Do your plan' : 'Tier 1 · Mobility plan',
          nudge
              ? 'This pattern keeps showing up. Tick off your corrective plan in the app so we can track whether it helps.'
              : isAsym
                  ? 'Try: doorway pec stretch (2×30s each side) and single-arm dumbbell press with lighter load to even out both sides.'
                  : 'Try: thoracic spine extension over a foam roller and a 2-sec pause at the chest on light sets to build depth.'
        );
      case EscalationTier.tier2:
        return (
          'Tier 2 · Adjusted plan',
          'No improvement after $days days. Reduce load ~10–15%, swap to tempo reps (3s down) and add band pull-aparts + unilateral work.'
        );
      case EscalationTier.tier3:
        return (
          'Tier 3 · See a physio',
          'This pattern has not improved after $days days of working on it. Please consider seeing a physiotherapist rather than repeating the same plan. This is guidance, not a medical diagnosis.'
        );
      case EscalationTier.none:
        return ('', '');
    }
  }
}