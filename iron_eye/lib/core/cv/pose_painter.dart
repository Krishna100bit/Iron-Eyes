import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'package:camera/camera.dart';

class PosePainter extends CustomPainter {
  final List<Pose> poses;
  final Size absoluteImageSize;
  final InputImageRotation rotation;
  final CameraLensDirection lensDirection;
  final Map<PoseLandmarkType, Offset>? smoothedLandmarks;
  final Map<PoseLandmarkType, double>? smoothedLikelihoods;
  final String? exerciseName;
  final double? activeAngle;

  PosePainter(
    this.poses,
    this.absoluteImageSize,
    this.rotation,
    this.lensDirection, {
    this.smoothedLandmarks,
    this.smoothedLikelihoods,
    this.exerciseName,
    this.activeAngle,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (poses.isEmpty) return;

    final glowPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5.5
      ..strokeCap = StrokeCap.round;

    final linePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;

    final jointAuraPaint = Paint()..style = PaintingStyle.fill;
    final jointHaloPaint = Paint()..style = PaintingStyle.fill;
    final jointDotPaint = Paint()..style = PaintingStyle.fill;

    final pose = poses.first;

    Offset? getLandmarkPos(PoseLandmarkType type) {
      if (smoothedLandmarks != null && smoothedLandmarks!.containsKey(type)) {
        return smoothedLandmarks![type];
      }
      final lm = pose.landmarks[type];
      return lm != null ? Offset(lm.x, lm.y) : null;
    }

    double getLandmarkConf(PoseLandmarkType type) {
      if (smoothedLikelihoods != null && smoothedLikelihoods!.containsKey(type)) {
        return smoothedLikelihoods![type]!;
      }
      return pose.landmarks[type]?.likelihood ?? 0.0;
    }

    void paintLineByTypes(PoseLandmarkType type1, PoseLandmarkType type2, {Color? colorOverride, double thickness = 1.0}) {
      final pos1 = getLandmarkPos(type1);
      final pos2 = getLandmarkPos(type2);
      final conf1 = getLandmarkConf(type1);
      final conf2 = getLandmarkConf(type2);

      if (pos1 != null && pos2 != null && conf1 >= 0.15 && conf2 >= 0.15) {
        final x1 = _translateX(pos1.dx, rotation, size, absoluteImageSize);
        final y1 = _translateY(pos1.dy, rotation, size, absoluteImageSize);
        final x2 = _translateX(pos2.dx, rotation, size, absoluteImageSize);
        final y2 = _translateY(pos2.dy, rotation, size, absoluteImageSize);

        final avgConf = (conf1 + conf2) / 2.0;
        final alpha = (avgConf * 0.85 + 0.15).clamp(0.3, 1.0);
        final color = colorOverride ?? const Color(0xFF00E5FF);

        glowPaint.color = color.withOpacity(alpha * 0.35);
        glowPaint.strokeWidth = 5.5 * thickness;
        canvas.drawLine(Offset(x1, y1), Offset(x2, y2), glowPaint);

        linePaint.color = color.withOpacity(alpha);
        linePaint.strokeWidth = 2.6 * thickness;
        canvas.drawLine(Offset(x1, y1), Offset(x2, y2), linePaint);
      }
    }

    void paintLineDirect(Offset p1, Offset p2, double conf1, double conf2, {Color? colorOverride}) {
      if (conf1 >= 0.15 && conf2 >= 0.15) {
        final x1 = _translateX(p1.dx, rotation, size, absoluteImageSize);
        final y1 = _translateY(p1.dy, rotation, size, absoluteImageSize);
        final x2 = _translateX(p2.dx, rotation, size, absoluteImageSize);
        final y2 = _translateY(p2.dy, rotation, size, absoluteImageSize);

        final avgConf = (conf1 + conf2) / 2.0;
        final alpha = (avgConf * 0.85 + 0.15).clamp(0.3, 1.0);
        final color = colorOverride ?? const Color(0xFF00E5FF);

        glowPaint.color = color.withOpacity(alpha * 0.35);
        glowPaint.strokeWidth = 5.0;
        canvas.drawLine(Offset(x1, y1), Offset(x2, y2), glowPaint);

        linePaint.color = color.withOpacity(alpha);
        linePaint.strokeWidth = 2.4;
        canvas.drawLine(Offset(x1, y1), Offset(x2, y2), linePaint);
      }
    }

    // 1. Upper body & arms
    paintLineByTypes(PoseLandmarkType.leftShoulder, PoseLandmarkType.leftElbow);
    paintLineByTypes(PoseLandmarkType.leftElbow, PoseLandmarkType.leftWrist);
    paintLineByTypes(PoseLandmarkType.rightShoulder, PoseLandmarkType.rightElbow);
    paintLineByTypes(PoseLandmarkType.rightElbow, PoseLandmarkType.rightWrist);

    // 2. Hand & Finger anatomical lines
    paintLineByTypes(PoseLandmarkType.leftWrist, PoseLandmarkType.leftIndex, thickness: 0.85);
    paintLineByTypes(PoseLandmarkType.leftWrist, PoseLandmarkType.leftThumb, thickness: 0.85);
    paintLineByTypes(PoseLandmarkType.leftWrist, PoseLandmarkType.leftPinky, thickness: 0.85);
    paintLineByTypes(PoseLandmarkType.leftIndex, PoseLandmarkType.leftPinky, thickness: 0.75);

    paintLineByTypes(PoseLandmarkType.rightWrist, PoseLandmarkType.rightIndex, thickness: 0.85);
    paintLineByTypes(PoseLandmarkType.rightWrist, PoseLandmarkType.rightThumb, thickness: 0.85);
    paintLineByTypes(PoseLandmarkType.rightWrist, PoseLandmarkType.rightPinky, thickness: 0.85);
    paintLineByTypes(PoseLandmarkType.rightIndex, PoseLandmarkType.rightPinky, thickness: 0.75);

    // 3. Facial features
    paintLineByTypes(PoseLandmarkType.nose, PoseLandmarkType.leftEye, thickness: 0.7);
    paintLineByTypes(PoseLandmarkType.nose, PoseLandmarkType.rightEye, thickness: 0.7);
    paintLineByTypes(PoseLandmarkType.leftEye, PoseLandmarkType.rightEye, thickness: 0.7);
    paintLineByTypes(PoseLandmarkType.leftEye, PoseLandmarkType.leftEar, thickness: 0.7);
    paintLineByTypes(PoseLandmarkType.rightEye, PoseLandmarkType.rightEar, thickness: 0.7);

    // 4. Torso & Chest Box
    paintLineByTypes(PoseLandmarkType.leftShoulder, PoseLandmarkType.rightShoulder);
    
    final ls = getLandmarkPos(PoseLandmarkType.leftShoulder);
    final rs = getLandmarkPos(PoseLandmarkType.rightShoulder);
    final lh = getLandmarkPos(PoseLandmarkType.leftHip);
    final rh = getLandmarkPos(PoseLandmarkType.rightHip);

    final confLS = getLandmarkConf(PoseLandmarkType.leftShoulder);
    final confRS = getLandmarkConf(PoseLandmarkType.rightShoulder);
    final confLH = getLandmarkConf(PoseLandmarkType.leftHip);
    final confRH = getLandmarkConf(PoseLandmarkType.rightHip);

    final hipsDetected = (lh != null && confLH >= 0.15) || (rh != null && confRH >= 0.15);

    if (hipsDetected) {
      paintLineByTypes(PoseLandmarkType.leftShoulder, PoseLandmarkType.leftHip);
      paintLineByTypes(PoseLandmarkType.rightShoulder, PoseLandmarkType.rightHip);
      paintLineByTypes(PoseLandmarkType.leftHip, PoseLandmarkType.rightHip);

      // Lower body / legs
      paintLineByTypes(PoseLandmarkType.leftHip, PoseLandmarkType.leftKnee);
      paintLineByTypes(PoseLandmarkType.leftKnee, PoseLandmarkType.leftAnkle);
      paintLineByTypes(PoseLandmarkType.rightHip, PoseLandmarkType.rightKnee);
      paintLineByTypes(PoseLandmarkType.rightKnee, PoseLandmarkType.rightAnkle);
    } else if (ls != null && rs != null && confLS >= 0.15 && confRS >= 0.15) {
      // Hips are cropped out (e.g. close-up Bench Press framing).
      // Draw virtual sternum & chest skeleton axis so upper body is complete!
      final shoulderMid = Offset((ls.dx + rs.dx) / 2.0, (ls.dy + rs.dy) / 2.0);
      final shoulderWidth = (ls - rs).distance;
      final sternumPt = Offset(shoulderMid.dx, shoulderMid.dy + math.max(25.0, shoulderWidth * 0.65));

      final avgConf = (confLS + confRS) / 2.0;
      paintLineDirect(ls, sternumPt, confLS, avgConf, colorOverride: const Color(0xFF00E5FF));
      paintLineDirect(rs, sternumPt, confRS, avgConf, colorOverride: const Color(0xFF00E5FF));
      paintLineDirect(shoulderMid, sternumPt, avgConf, avgConf, colorOverride: const Color(0xFF00E5FF));
    }

    // 5. Draw Primary Structural Joint Nodes
    const keyJoints = [
      PoseLandmarkType.leftShoulder,
      PoseLandmarkType.rightShoulder,
      PoseLandmarkType.leftElbow,
      PoseLandmarkType.rightElbow,
      PoseLandmarkType.leftWrist,
      PoseLandmarkType.rightWrist,
      PoseLandmarkType.leftIndex,
      PoseLandmarkType.rightIndex,
      PoseLandmarkType.leftHip,
      PoseLandmarkType.rightHip,
      PoseLandmarkType.leftKnee,
      PoseLandmarkType.rightKnee,
      PoseLandmarkType.leftAnkle,
      PoseLandmarkType.rightAnkle,
      PoseLandmarkType.nose,
    ];

    for (final jointType in keyJoints) {
      final pos = getLandmarkPos(jointType);
      final conf = getLandmarkConf(jointType);

      if (pos != null && conf >= 0.15) {
        final x = _translateX(pos.dx, rotation, size, absoluteImageSize);
        final y = _translateY(pos.dy, rotation, size, absoluteImageSize);
        final alpha = (conf * 0.85 + 0.15).clamp(0.3, 1.0);

        // 1. Outer cyber cyan glow aura
        jointAuraPaint.color = const Color(0xFF00E5FF).withOpacity(alpha * 0.30);
        canvas.drawCircle(Offset(x, y), 7.5, jointAuraPaint);

        // 2. Middle vibrant cyan ring
        jointHaloPaint.color = const Color(0xFF00E5FF).withOpacity(alpha * 0.85);
        canvas.drawCircle(Offset(x, y), 4.2, jointHaloPaint);

        // 3. Crisp white core dot
        jointDotPaint.color = Colors.white.withOpacity(alpha);
        canvas.drawCircle(Offset(x, y), 2.2, jointDotPaint);
      }
    }

    // 6. Optional Joint Angle HUD Overlay
    if (activeAngle != null && activeAngle! > 0) {
      final targetJoint = (exerciseName != null && (exerciseName!.contains('bench') || exerciseName!.contains('push')))
          ? PoseLandmarkType.leftElbow
          : PoseLandmarkType.leftKnee;

      final elbowPos = getLandmarkPos(targetJoint) ?? getLandmarkPos(PoseLandmarkType.rightElbow);
      if (elbowPos != null) {
        final x = _translateX(elbowPos.dx, rotation, size, absoluteImageSize);
        final y = _translateY(elbowPos.dy, rotation, size, absoluteImageSize);

        final angleStr = '${activeAngle!.toStringAsFixed(0)}°';
        final textSpan = TextSpan(
          text: angleStr,
          style: const TextStyle(
            color: Color(0xFF00FFCC),
            fontSize: 12,
            fontWeight: FontWeight.bold,
            letterSpacing: 0.5,
          ),
        );
        final tp = TextPainter(text: textSpan, textDirection: TextDirection.ltr);
        tp.layout();

        final bgRect = RRect.fromRectAndRadius(
          Rect.fromLTWH(x + 10, y - 22, tp.width + 12, tp.height + 6),
          const Radius.circular(6),
        );
        final bgPaint = Paint()..color = const Color(0xCC0A0E1A);
        final borderPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0
          ..color = const Color(0xFF00E5FF);

        canvas.drawRRect(bgRect, bgPaint);
        canvas.drawRRect(bgRect, borderPaint);
        tp.paint(canvas, Offset(x + 16, y - 19));
      }
    }
  }

  @override
  bool shouldRepaint(covariant PosePainter oldDelegate) {
    return true;
  }

  double _translateX(double x, InputImageRotation rotation, Size size, Size absoluteImageSize) {
    if (absoluteImageSize.width == 0 || absoluteImageSize.height == 0) return x;
    double scaledX = 0;
    switch (rotation) {
      case InputImageRotation.rotation90deg:
      case InputImageRotation.rotation270deg:
        scaledX = x * size.width / absoluteImageSize.height;
        break;
      default:
        scaledX = x * size.width / absoluteImageSize.width;
    }
    return lensDirection == CameraLensDirection.front ? size.width - scaledX : scaledX;
  }

  double _translateY(double y, InputImageRotation rotation, Size size, Size absoluteImageSize) {
    if (absoluteImageSize.width == 0 || absoluteImageSize.height == 0) return y;
    switch (rotation) {
      case InputImageRotation.rotation90deg:
      case InputImageRotation.rotation270deg:
        return y * size.height / absoluteImageSize.width;
      default:
        return y * size.height / absoluteImageSize.height;
    }
  }
}