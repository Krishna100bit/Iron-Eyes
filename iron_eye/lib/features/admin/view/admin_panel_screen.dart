import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:sqflite/sqflite.dart';
import '../../../core/database/db_helper.dart';
import '../../../core/personalization/personalization_service.dart';
import '../../../core/theme/app_theme.dart';

class AdminPanelScreen extends ConsumerStatefulWidget {
  const AdminPanelScreen({super.key});

  @override
  ConsumerState<AdminPanelScreen> createState() => _AdminPanelScreenState();
}

class _AdminPanelScreenState extends ConsumerState<AdminPanelScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  bool _isLoading = false;

  // DB Table counts & actual user data rows
  Map<String, int> _tableCounts = {};
  List<Map<String, dynamic>> _athleteRows = [];
  List<Map<String, dynamic>> _sessionRows = [];
  List<Map<String, dynamic>> _workoutSetRows = [];
  List<Map<String, dynamic>> _repRows = [];
  List<Map<String, dynamic>> _baselineRows = [];
  List<Map<String, dynamic>> _flagsRows = [];
  List<Map<String, dynamic>> _planLogRows = [];
  List<Map<String, dynamic>> _deviceRows = [];
  List<EscalationStatus> _escalationStatuses = [];

  // Interactive Simulator State
  String _simExercise = 'Bench Press';
  String _simFlag = 'asym';
  int _simDaysOffset = 0;
  bool _simMarkPlanDone = true;
  String _simLogMessage = '';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _refreshData();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _refreshData() async {
    setState(() => _isLoading = true);
    try {
      final db = await DbHelper.instance.db;

      final tables = [
        'ATHLETE',
        'SESSION',
        'WORKOUT_SET',
        'REP',
        'BASELINE',
        'FORM_FLAG',
        'PLAN_LOG',
        'E1RM_ESTIMATE',
        'DEVICE'
      ];
      final counts = <String, int>{};
      for (final t in tables) {
        try {
          final res = await db.rawQuery('SELECT COUNT(*) c FROM $t');
          counts[t] = Sqflite.firstIntValue(res) ?? 0;
        } catch (_) {
          counts[t] = 0;
        }
      }

      final athletes = await db.query('ATHLETE', orderBy: 'id DESC', limit: 5);
      final sessions = await db.query('SESSION', orderBy: 'id DESC', limit: 5);
      final sets = await db.query('WORKOUT_SET', orderBy: 'id DESC', limit: 5);
      final reps = await db.query('REP', orderBy: 'id DESC', limit: 5);
      final baselines = await db.query('BASELINE', orderBy: 'updated_at DESC');
      final flags = await db.query('FORM_FLAG', orderBy: 'ts DESC', limit: 40);
      final plans = await db.query('PLAN_LOG', orderBy: 'id DESC', limit: 20);
      final devices = await db.query('DEVICE', orderBy: 'id DESC', limit: 5);
      final escalations = await PersonalizationService.instance.analyze();

      setState(() {
        _tableCounts = counts;
        _athleteRows = athletes;
        _sessionRows = sessions;
        _workoutSetRows = sets;
        _repRows = reps;
        _baselineRows = baselines;
        _flagsRows = flags;
        _planLogRows = plans;
        _deviceRows = devices;
        _escalationStatuses = escalations;
        _isLoading = false;
      });
    } catch (_) {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _seedSimulationRep({required bool isFlagged}) async {
    setState(() => _isLoading = true);
    final ex = _simExercise;
    final flag = _simFlag;
    final now = DateTime.now().add(Duration(days: _simDaysOffset));
    final dayStr =
        '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';

    final db = await DbHelper.instance.db;
    final repCountToAdd = isFlagged ? 3 : 1;
    for (int i = 0; i < repCountToAdd; i++) {
      if (isFlagged) {
        await db.insert('FORM_FLAG', {
          'exercise': ex,
          'flag': flag,
          'day': dayStr,
          'ts': now.add(Duration(seconds: i * 5)).toIso8601String(),
        });
      }
      await db.insert('FORM_FLAG', {
        'exercise': ex,
        'flag': '_rep',
        'day': dayStr,
        'ts': now.add(Duration(seconds: i * 5 + 1)).toIso8601String(),
      });
    }

    if (isFlagged && _simMarkPlanDone) {
      await db.insert('PLAN_LOG', {
        'exercise': ex,
        'flag': flag,
        'day': dayStr,
      });
    }

    setState(() {
      _simLogMessage = isFlagged
          ? 'Added 3 persistent flag reps for "$flag" on Day ($dayStr)'
          : 'Added 1 clean rep without flags on Day ($dayStr)';
    });

    await _refreshData();
  }

  Future<void> _clearSimulationFlags() async {
    final db = await DbHelper.instance.db;
    await db.delete('FORM_FLAG');
    await db.delete('PLAN_LOG');
    setState(() {
      _simLogMessage = 'Form flags and plan logs reset!';
    });
    await _refreshData();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0D0F12),
      appBar: AppBar(
        backgroundColor: const Color(0xFF14171D),
        elevation: 0,
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: AppTheme.primary.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: AppTheme.primary, width: 1),
              ),
              child: Text(
                'ADMIN CONSOLE',
                style: GoogleFonts.outfit(
                  color: AppTheme.primary,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.5,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Local Data & Node Pipeline',
                style: GoogleFonts.outfit(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: _isLoading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.primary),
                  )
                : const Icon(Icons.refresh_rounded, color: AppTheme.primary),
            onPressed: _isLoading ? null : _refreshData,
            tooltip: 'Refresh DB Snapshot',
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: AppTheme.primary,
          indicatorWeight: 3,
          labelColor: AppTheme.primary,
          unselectedLabelColor: Colors.white54,
          isScrollable: true,
          labelStyle: GoogleFonts.outfit(fontWeight: FontWeight.bold, fontSize: 13),
          tabs: const [
            Tab(icon: Icon(Icons.account_tree_rounded, size: 18), text: 'User Data'),
            Tab(icon: Icon(Icons.tune_rounded, size: 18), text: 'Personal Baseline'),
            Tab(icon: Icon(Icons.trending_up_rounded, size: 18), text: 'Adaptive Escalation'),
            Tab(icon: Icon(Icons.play_circle_fill_rounded, size: 18), text: 'Live Tester & Seed'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildUserDataNodeGraphTab(),
          _buildBaselineTab(),
          _buildEscalationTab(),
          _buildSimulatorTab(),
        ],
      ),
    );
  }

  // -------------------------------------------------------------
  // TAB 1: USER DATA - VISUAL NODE WORKFLOW CANVAS
  // -------------------------------------------------------------
  Widget _buildUserDataNodeGraphTab() {
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildInfoBanner(
            title: '100% On-Device Relational Database Canvas',
            desc:
                'All user activity, Bluetooth IMU samples, personal baselines, and form logs are saved directly in your local SQLite database tables. Below is the connected node workflow of your stored data.',
          ),
          const SizedBox(height: 20),

          // NODE 1: ATHLETE & PROFILE
          _buildDataNodeCard(
            tableName: 'ATHLETE',
            rowCount: _tableCounts['ATHLETE'] ?? 0,
            title: 'User Profile & Identity',
            icon: Icons.person_rounded,
            color: const Color(0xFF00E5FF),
            rows: _athleteRows,
            fieldBuilder: (r) => [
              'ID: ${r['id']} · Name: ${r['name']}',
              'Weight: ${r['bodyweight']}kg · Height: ${r['height_cm']}cm · Age: ${r['age']}',
              'Goal: ${r['goal']} · Level: ${r['training_level']}',
              'Created: ${r['created_at']}',
            ],
          ),
          _buildNodeConnectorCable('1:N Foreign Key Link (athlete_id -> session)'),

          // NODE 2: DEVICE HARDWARE
          _buildDataNodeCard(
            tableName: 'DEVICE',
            rowCount: _tableCounts['DEVICE'] ?? 0,
            title: 'Hardware & BLE Sensor',
            icon: Icons.bluetooth_searching_rounded,
            color: const Color(0xFF3EA6FF),
            rows: _deviceRows,
            fieldBuilder: (r) => [
              'ID: ${r['id']} · MAC: ${r['mac_address'] ?? 'Not paired'}',
              'Firmware: ${r['firmware_version'] ?? 'v1.0.4'}',
              'Last Seen: ${r['last_seen'] ?? 'Active'}',
            ],
          ),
          _buildNodeConnectorCable('BLE ~100Hz Sample Stream -> IMU Signal Pipeline'),

          // NODE 3: SESSION TABLE
          _buildDataNodeCard(
            tableName: 'SESSION',
            rowCount: _tableCounts['SESSION'] ?? 0,
            title: 'Workout Sessions',
            icon: Icons.fitness_center_rounded,
            color: const Color(0xFF7C4DFF),
            rows: _sessionRows,
            fieldBuilder: (r) => [
              'ID: ${r['id']} · Exercise: ${r['exercise']}',
              'Date: ${r['date']}',
              'Athlete ID: ${r['athlete_id']} · Notes: ${r['notes'] ?? 'None'}',
            ],
          ),
          _buildNodeConnectorCable('1:N Foreign Key Link (session_id -> workout_set)'),

          // NODE 4: WORKOUT_SET TABLE
          _buildDataNodeCard(
            tableName: 'WORKOUT_SET',
            rowCount: _tableCounts['WORKOUT_SET'] ?? 0,
            title: 'Workout Sets & Load',
            icon: Icons.numbers_rounded,
            color: const Color(0xFFE040FB),
            rows: _workoutSetRows,
            fieldBuilder: (r) => [
              'ID: ${r['id']} · Set Index: ${r['set_index']}',
              'Exercise: ${r['exercise']}',
              'Load: ${r['load_kg']} kg · Target RPE: ${r['target_rpe']}',
              'Session ID: ${r['session_id']}',
            ],
          ),
          _buildNodeConnectorCable('State Machine Gate -> Completed Concentric Rep'),

          // NODE 5: REP TABLE
          _buildDataNodeCard(
            tableName: 'REP',
            rowCount: _tableCounts['REP'] ?? 0,
            title: 'Rep VBT Metrics & Form',
            icon: Icons.speed_rounded,
            color: const Color(0xFF00E676),
            rows: _repRows,
            fieldBuilder: (r) => [
              'ID: ${r['id']} · Rep #${r['rep_index']} · Set ID: ${r['set_id']}',
              'Concentric Velocity: ${r['mean_concentric_velocity']} m/s',
              'Peak Velocity: ${r['peak_velocity']} m/s · Displacement: ${r['displacement_m']} m',
              'Form Score: ${r['form_score']} · Duration: ${r['duration_ms']} ms',
              'Timestamp: ${r['timestamp']}',
            ],
          ),
          _buildNodeConnectorCable('First 5 Reps -> Welford Algorithm Accumulator'),

          // NODE 6: BASELINE TABLE
          _buildDataNodeCard(
            tableName: 'BASELINE',
            rowCount: _tableCounts['BASELINE'] ?? 0,
            title: 'Personal Baseline Models',
            icon: Icons.tune_rounded,
            color: const Color(0xFFFFB300),
            rows: _baselineRows,
            fieldBuilder: (r) => [
              'Exercise: ${r['exercise']} · Metric: ${r['metric']}',
              'Calibration Reps (N): ${r['n']}/5',
              'Personal Mean (μ): ${(r['mean'] as num).toStringAsFixed(1)}°',
              'Variance: ${(r['variance'] as num).toStringAsFixed(2)}',
              'Updated: ${r['updated_at']}',
            ],
          ),
          _buildNodeConnectorCable('Deviation > 2.0σ or Safety Cap -> Form Flag Persistent Logger'),

          // NODE 7: FORM_FLAG TABLE
          _buildDataNodeCard(
            tableName: 'FORM_FLAG',
            rowCount: _tableCounts['FORM_FLAG'] ?? 0,
            title: 'Form Flags & Deviations',
            icon: Icons.flag_rounded,
            color: const Color(0xFFFF5252),
            rows: _flagsRows,
            fieldBuilder: (r) => [
              'ID: ${r['id']} · Exercise: ${r['exercise']}',
              'Flag: ${r['flag']} · Day: ${r['day']}',
              'Timestamp: ${r['ts']}',
            ],
          ),
          _buildNodeConnectorCable('Flag Repeats 3+ Times Across 14-28 Days -> Tier Escalation'),

          // NODE 8: PLAN_LOG TABLE
          _buildDataNodeCard(
            tableName: 'PLAN_LOG',
            rowCount: _tableCounts['PLAN_LOG'] ?? 0,
            title: 'Corrective Plan Check-ins',
            icon: Icons.task_alt_rounded,
            color: const Color(0xFF69F0AE),
            rows: _planLogRows,
            fieldBuilder: (r) => [
              'ID: ${r['id']} · Exercise: ${r['exercise']}',
              'Flag Done: ${r['flag']} · Day: ${r['day']}',
            ],
          ),

          const SizedBox(height: 30),
        ],
      ),
    );
  }

  Widget _buildDataNodeCard({
    required String tableName,
    required int rowCount,
    required String title,
    required IconData icon,
    required Color color,
    required List<Map<String, dynamic>> rows,
    required List<String> Function(Map<String, dynamic>) fieldBuilder,
  }) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: const Color(0xFF14171F),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.4), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.08),
            blurRadius: 16,
            spreadRadius: 2,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Node Header Bar (Visual Node Editor Sockets)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
              border: Border(bottom: BorderSide(color: color.withValues(alpha: 0.2))),
            ),
            child: Row(
              children: [
                // Input Socket Pin
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: color,
                    boxShadow: [
                      BoxShadow(color: color, blurRadius: 6, spreadRadius: 1),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  title,
                  style: GoogleFonts.outfit(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.black45,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: color.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: 12, color: color),
                      const SizedBox(width: 4),
                      Text(
                        '$tableName ($rowCount)',
                        style: GoogleFonts.robotoMono(
                          color: color,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                // Output Socket Pin
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: color,
                    boxShadow: [
                      BoxShadow(color: color, blurRadius: 6, spreadRadius: 1),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Node Content: Actual User Data Records
          Padding(
            padding: const EdgeInsets.all(14),
            child: rows.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        '0 rows stored in $tableName table (Ready for session data)',
                        style: GoogleFonts.outfit(color: Colors.white38, fontSize: 12),
                      ),
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: rows.map((r) {
                      final lines = fieldBuilder(r);
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0D0F14),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: lines.map((line) {
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 1),
                              child: Text(
                                line,
                                style: GoogleFonts.robotoMono(
                                  color: Colors.white70,
                                  fontSize: 11,
                                  height: 1.3,
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      );
                    }).toList(),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildNodeConnectorCable(String label) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Center(
        child: Column(
          children: [
            Container(width: 2, height: 14, color: AppTheme.primary.withValues(alpha: 0.4)),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFF1C2029),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.primary.withValues(alpha: 0.3)),
                boxShadow: [
                  BoxShadow(
                    color: AppTheme.primary.withValues(alpha: 0.1),
                    blurRadius: 8,
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.cable_rounded, color: AppTheme.primary, size: 14),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: GoogleFonts.outfit(
                      color: Colors.white70,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            Container(width: 2, height: 14, color: AppTheme.primary.withValues(alpha: 0.4)),
            const Icon(Icons.keyboard_arrow_down_rounded, color: AppTheme.primary, size: 18),
          ],
        ),
      ),
    );
  }

  // -------------------------------------------------------------
  // TAB 2: PERSONAL BASELINE DATA & VERIFICATION
  // -------------------------------------------------------------
  Widget _buildBaselineTab() {
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildInfoBanner(
            title: 'Statistical Profile (Mean + Std Dev)',
            desc:
                'Instead of a fixed universal threshold, the app learns the individual’s natural symmetry and ROM over their first 5 reps. Flags only trigger when a rep deviates by > 2.0 Sigma from their baseline.',
          ),
          const SizedBox(height: 18),
          Text(
            'ACTIVE BASELINES IN SQLITE',
            style: GoogleFonts.outfit(
              color: Colors.white70,
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.5,
            ),
          ),
          const SizedBox(height: 10),
          if (_baselineRows.isEmpty)
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: const Color(0xFF14171F),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white10),
              ),
              child: Center(
                child: Text(
                  'No baselines created yet.\nDo 5 reps of Bench Press/Squat or use the "Live Tester" tab to auto-generate calibration data!',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.outfit(color: Colors.white54, fontSize: 13, height: 1.4),
                ),
              ),
            )
          else
            ..._baselineRows.map((b) {
              final ex = b['exercise'] as String;
              final metric = b['metric'] as String;
              final n = b['n'] as int;
              final mean = (b['mean'] as num).toDouble();
              final variance = (b['variance'] as num).toDouble();
              final std = variance > 0 ? (variance >= 0 ? (variance) : 0).abs() : 0.0;
              final isCalibrated = n >= PersonalizationService.calibrationReps;

              return Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFF14171F),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isCalibrated ? AppTheme.primary.withValues(alpha: 0.4) : const Color(0xFFFFB300),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          '$ex  ·  ${metric.toUpperCase()}',
                          style: GoogleFonts.outfit(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: isCalibrated
                                ? AppTheme.primary.withValues(alpha: 0.15)
                                : const Color(0xFFFFB300).withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            isCalibrated ? 'CALIBRATED ($n reps)' : 'CALIBRATING ($n/5)',
                            style: GoogleFonts.outfit(
                              color: isCalibrated ? AppTheme.primary : const Color(0xFFFFB300),
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        _buildMetricMini('Personal Mean', '${mean.toStringAsFixed(1)}°'),
                        _buildMetricMini('Sample Count (N)', '$n'),
                        _buildMetricMini('Std Dev (σ)', '${std.toStringAsFixed(1)}°'),
                        _buildMetricMini('2σ Cutoff', '${(mean + 2 * std).toStringAsFixed(1)}°'),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Last calibrated: ${b['updated_at']}',
                      style: GoogleFonts.outfit(color: Colors.white30, fontSize: 10),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildMetricMini(String label, String val) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: GoogleFonts.outfit(color: Colors.white54, fontSize: 10)),
        const SizedBox(height: 2),
        Text(
          val,
          style: GoogleFonts.robotoMono(
            color: AppTheme.primary,
            fontSize: 13,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }

  // -------------------------------------------------------------
  // TAB 3: ADAPTIVE ESCALATION AUDIT & PROOF
  // -------------------------------------------------------------
  Widget _buildEscalationTab() {
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildInfoBanner(
            title: 'Adaptive Escalation Status',
            desc:
                'Tracks chronic form errors. If the user repeats corrective mobility exercises and the pattern persists for 14-28 days, guidance elevates from Tier 1 to Tier 2 to Tier 3 (Physio Consultation).',
          ),
          const SizedBox(height: 18),
          Text(
            'ACTIVE FORM PATTERNS & ESCALATION TIERS',
            style: GoogleFonts.outfit(
              color: Colors.white70,
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.5,
            ),
          ),
          const SizedBox(height: 10),
          if (_escalationStatuses.isEmpty)
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: const Color(0xFF14171F),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white10),
              ),
              child: Center(
                child: Text(
                  'No chronic issues detected. All movement patterns are either clean or within acceptable individual baseline variances.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.outfit(color: Colors.white54, fontSize: 13, height: 1.4),
                ),
              ),
            )
          else
            ..._escalationStatuses.map((s) {
              Color c;
              switch (s.tier) {
                case EscalationTier.tier3:
                  c = const Color(0xFFFF5252);
                  break;
                case EscalationTier.tier2:
                  c = const Color(0xFFFFAB40);
                  break;
                default:
                  c = AppTheme.primary;
              }

              return Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: c.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: c.withValues(alpha: 0.5), width: 1.5),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: c.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            s.tier.name.toUpperCase(),
                            style: GoogleFonts.outfit(
                              color: c,
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${s.exercise} · ${s.flagLabel}',
                            style: GoogleFonts.outfit(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      s.title,
                      style: GoogleFonts.outfit(color: c, fontSize: 13, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      s.message,
                      style: GoogleFonts.outfit(color: Colors.white70, fontSize: 12, height: 1.35),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.black26,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: [
                          _buildMiniStat('Active Span', '${s.daysActive} days'),
                          _buildMiniStat('Persistent Sets', '${s.persistentSessions} days'),
                          _buildMiniStat('Plan Logged', '${s.planCompletions} times'),
                          _buildMiniStat('Needs Nudge', s.needsNudge ? 'YES' : 'NO'),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }),
          const SizedBox(height: 20),
          Text(
            'LATEST FORM FLAGS IN DATABASE (RAW AUDIT)',
            style: GoogleFonts.outfit(
              color: Colors.white70,
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.5,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF14171F),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white10),
            ),
            child: _flagsRows.isEmpty
                ? Center(
                    child: Text('No flags recorded in FORM_FLAG table',
                        style: GoogleFonts.outfit(color: Colors.white38, fontSize: 12)))
                : Column(
                    children: _flagsRows.take(8).map((f) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '${f['exercise']} - ${f['flag']}',
                              style: GoogleFonts.robotoMono(color: Colors.white70, fontSize: 11),
                            ),
                            Text(
                              f['day'] ?? '',
                              style: GoogleFonts.robotoMono(color: Colors.white38, fontSize: 11),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
          ),
          const SizedBox(height: 16),
          Text(
            'LATEST CORRECTIVE PLAN CHECK-INS (PLAN_LOG)',
            style: GoogleFonts.outfit(
              color: Colors.white70,
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.5,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF14171F),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white10),
            ),
            child: _planLogRows.isEmpty
                ? Center(
                    child: Text('No plan logs recorded yet',
                        style: GoogleFonts.outfit(color: Colors.white38, fontSize: 12)))
                : Column(
                    children: _planLogRows.take(6).map((p) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Plan Done: ${p['exercise']} (${p['flag']})',
                              style: GoogleFonts.robotoMono(color: const Color(0xFF00E676), fontSize: 11),
                            ),
                            Text(
                              p['day'] ?? '',
                              style: GoogleFonts.robotoMono(color: Colors.white38, fontSize: 11),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildMiniStat(String label, String val) {
    return Column(
      children: [
        Text(label, style: GoogleFonts.outfit(color: Colors.white38, fontSize: 10)),
        const SizedBox(height: 2),
        Text(val,
            style: GoogleFonts.outfit(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
      ],
    );
  }

  // -------------------------------------------------------------
  // TAB 4: INTERACTIVE CLIENT TESTER & DATA SEEDER
  // -------------------------------------------------------------
  Widget _buildSimulatorTab() {
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildInfoBanner(
            title: 'Interactive Live Simulation Tool',
            desc:
                'Use this sandbox in front of your client to instantly prove the algorithms. Seed flags, simulate sessions 14 or 28 days apart, and watch the system automatically trigger escalation tiers live.',
          ),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFF14171F),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppTheme.primary.withValues(alpha: 0.3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'SIMULATION PARAMETERS',
                  style: GoogleFonts.outfit(
                    color: AppTheme.primary,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.5,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _simExercise,
                        decoration: InputDecoration(
                          labelText: 'Exercise',
                          labelStyle: GoogleFonts.outfit(color: Colors.white70, fontSize: 12),
                          filled: true,
                          fillColor: Colors.black26,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        dropdownColor: const Color(0xFF1E222B),
                        style: GoogleFonts.outfit(color: Colors.white, fontSize: 13),
                        items: ['Bench Press', 'Squat', 'Deadlift'].map((e) {
                          return DropdownMenuItem(value: e, child: Text(e));
                        }).toList(),
                        onChanged: (v) => setState(() => _simExercise = v!),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _simFlag,
                        decoration: InputDecoration(
                          labelText: 'Flag Key',
                          labelStyle: GoogleFonts.outfit(color: Colors.white70, fontSize: 12),
                          filled: true,
                          fillColor: Colors.black26,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        dropdownColor: const Color(0xFF1E222B),
                        style: GoogleFonts.outfit(color: Colors.white, fontSize: 13),
                        items: [
                          const DropdownMenuItem(value: 'asym', child: Text('Asymmetry (asym)')),
                          const DropdownMenuItem(value: 'depth', child: Text('Depth (depth)')),
                        ],
                        onChanged: (v) => setState(() => _simFlag = v!),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Session Day Offset: +$_simDaysOffset days',
                        style: GoogleFonts.outfit(color: Colors.white, fontSize: 13),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.remove_circle_outline, color: Colors.white70),
                      onPressed: () {
                        if (_simDaysOffset > 0) setState(() => _simDaysOffset -= 7);
                      },
                    ),
                    IconButton(
                      icon: const Icon(Icons.add_circle_outline, color: AppTheme.primary),
                      onPressed: () {
                        setState(() => _simDaysOffset += 7);
                      },
                    ),
                  ],
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('Also simulate plan completed',
                      style: GoogleFonts.outfit(color: Colors.white, fontSize: 13)),
                  subtitle: Text('Required to unlock Tier 2 & Tier 3 without nudging',
                      style: GoogleFonts.outfit(color: Colors.white54, fontSize: 11)),
                  value: _simMarkPlanDone,
                  activeThumbColor: AppTheme.primary,
                  onChanged: (v) => setState(() => _simMarkPlanDone = v),
                ),
                const Divider(color: Colors.white12, height: 20),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFFF5252),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        onPressed: () => _seedSimulationRep(isFlagged: true),
                        icon: const Icon(Icons.warning_rounded, color: Colors.white, size: 18),
                        label: Text('Simulate Flagged Session',
                            style: GoogleFonts.outfit(fontWeight: FontWeight.bold, fontSize: 12)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF00E676),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        onPressed: () => _seedSimulationRep(isFlagged: false),
                        icon: const Icon(Icons.check_circle_rounded, color: Colors.black, size: 18),
                        label: Text('Simulate Clean Rep',
                            style: GoogleFonts.outfit(
                                color: Colors.black, fontWeight: FontWeight.bold, fontSize: 12)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white60,
                    side: const BorderSide(color: Colors.white24),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    minimumSize: const Size(double.infinity, 40),
                  ),
                  onPressed: _clearSimulationFlags,
                  icon: const Icon(Icons.delete_sweep_rounded, size: 18),
                  label: Text('Clear Simulated Flags & Reset',
                      style: GoogleFonts.outfit(fontSize: 12)),
                ),
              ],
            ),
          ),
          if (_simLogMessage.isNotEmpty) ...[
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.black45,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.white12),
              ),
              child: Row(
                children: [
                  const Icon(Icons.info_outline_rounded, color: AppTheme.primary, size: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _simLogMessage,
                      style: GoogleFonts.robotoMono(color: Colors.white70, fontSize: 11),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildInfoBanner({required String title, required String desc}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF14171F),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.primary.withValues(alpha: 0.2)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.verified_user_rounded, color: AppTheme.primary, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.outfit(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  desc,
                  style: GoogleFonts.outfit(
                    color: Colors.white60,
                    fontSize: 12,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}