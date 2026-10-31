import 'dart:math';
import 'dart:typed_data';
import '../models/imu_sample.dart';

/// Parsed result from one BLE notification
class ParsedPacket {
  final int sequenceNumber;
  final List<ImuSample> samples;
  final int batteryMv;
  final bool calibrated;
  final bool isCalibrating;
  final bool sessionActive;
  final bool lowBattery;
  final int? commandAck;

  const ParsedPacket({
    required this.sequenceNumber,
    required this.samples,
    this.batteryMv = 0,
    this.calibrated = false,
    this.isCalibrating = false,
    this.sessionActive = false,
    this.lowBattery = false,
    this.commandAck,
  });
}

// Decodes IronLoop 78-byte stream and 4-byte status packets
class BlePacketParser {
  static const int _headerSize = 12;
  static const int _sampleSize = 13;

  int? _lastSeq;
  int _lostPackets = 0;
  int _totalPackets = 0;

  /// Parse raw BLE notification bytes. Returns null if the packet is malformed.
  ParsedPacket? parsePacket(List<int> rawBytes) {
    // Check if it's a 4-byte Status Packet (sent while idle or on status ACK)
    if (rawBytes.length == 4) {
      final data = Uint8List.fromList(rawBytes);
      final bd = ByteData.sublistView(data);
      final status = data[0];
      final batteryMv = bd.getUint16(1, Endian.little);
      final ackCmd = data[3];
      
      return ParsedPacket(
        sequenceNumber: 0,
        samples: [],
        batteryMv: batteryMv,
        calibrated: (status & 0x01) != 0,
        lowBattery: (status & 0x02) != 0,
        sessionActive: (status & 0x04) != 0,
        isCalibrating: (status & 0x08) != 0 || ackCmd == 0x03,
        commandAck: ackCmd,
      );
    }

    if (rawBytes.length < _headerSize + _sampleSize) return null;

    final data = Uint8List.fromList(rawBytes);
    final bd = ByteData.sublistView(data);

    final packetType = data[1];
    if (packetType != 0x01) return null; // only IMU batch supported

    final seq = bd.getUint16(2, Endian.little);
    final baseTs = bd.getUint32(4, Endian.little);
    final sampleCount = data[8];
    final status = data[9];
    final batteryMv = bd.getUint16(10, Endian.little);

    // Sequence gap detection
    _totalPackets++;
    if (_lastSeq != null) {
      final expected = (_lastSeq! + 1) & 0xFFFF;
      if (seq != expected) {
        final lost = (seq - expected) & 0xFFFF;
        _lostPackets += lost;
      }
    }
    _lastSeq = seq;

    // Packet length validation against expected sample count
    final expectedLen = _headerSize + sampleCount * _sampleSize + 1;
    if (data.length < expectedLen) return null; // truncated

    // Decode samples
    final samples = <ImuSample>[];
    int offset = _headerSize;
    int cumulativeDt = 0;

    for (int i = 0; i < sampleCount; i++) {
      if (offset + _sampleSize > data.length - 1) break;

      // Firmware sends Accel pre-scaled by 1000 (m/s^2 * 1000)
      final ax = bd.getInt16(offset + 0, Endian.little) / 1000.0;
      final ay = bd.getInt16(offset + 2, Endian.little) / 1000.0;
      final az = bd.getInt16(offset + 4, Endian.little) / 1000.0;
      
      // Firmware sends Gyro pre-scaled by 100 (deg/s * 100). Convert to rad/s.
      final gx = (bd.getInt16(offset + 6, Endian.little) / 100.0) * (pi / 180.0);
      final gy = (bd.getInt16(offset + 8, Endian.little) / 100.0) * (pi / 180.0);
      final gz = (bd.getInt16(offset + 10, Endian.little) / 100.0) * (pi / 180.0);
      final dtMs = data[offset + 12];

      cumulativeDt += dtMs;
      samples.add(ImuSample(
        timestampMs: baseTs + cumulativeDt,
        ax: ax, ay: ay, az: az,
        gx: gx, gy: gy, gz: gz,
        sequenceNumber: seq,
      ));
      offset += _sampleSize;
    }

    return ParsedPacket(
      sequenceNumber: seq,
      samples: samples,
      batteryMv: batteryMv,
      calibrated: (status & 0x01) != 0,
      lowBattery: (status & 0x02) != 0,
      sessionActive: (status & 0x04) != 0,
      isCalibrating: (status & 0x08) != 0,
    );
  }

  double get packetLossPercent =>
      _totalPackets > 0 ? (_lostPackets / _totalPackets) * 100.0 : 0.0;

  void reset() {
    _lastSeq = null;
    _lostPackets = 0;
    _totalPackets = 0;
  }
}