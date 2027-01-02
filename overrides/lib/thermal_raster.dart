import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;

/// 80 mm roll, 72 mm printable head (576 dots at 203 DPI).
/// Each GS v 0 command is self-contained and <= 512 bytes, so no large
/// raster packet can leave the printer interpreting the next band as text.
const int thermalPrintableDots = 576;
const int thermalBandRows = 6;
const Duration thermalBandPause = Duration(milliseconds: 55);

/// The Android plugin's legacy writebytes casts a typed byte buffer to List<Int>
/// and inserts a newline. Use the byte-exact method installed in the pinned
/// Android dependency instead; Flutter's StandardMessageCodec sends a byte[].
const MethodChannel thermalRawChannel = MethodChannel('groons.web.app/print');

Future<bool> writeThermalRawBytes(List<int> bytes) async {
  if (bytes.isEmpty || bytes.length > 512) {
    throw ArgumentError('Invalid raw thermal frame size');
  }
  return (await thermalRawChannel.invokeMethod<bool>(
    'writebytesRaw', Uint8List.fromList(bytes),
  )) == true;
}

List<Uint8List> thermalRasterBands(img.Image source) {
  final resized = img.copyResize(source, width: thermalPrintableDots,
      interpolation: img.Interpolation.linear);
  final bitmap = img.Image(width: resized.width, height: resized.height, numChannels: 3);
  img.fill(bitmap, color: img.ColorRgb8(255, 255, 255));
  img.compositeImage(bitmap, resized);
  const rowBytes = thermalPrintableDots ~/ 8;
  final dots = Uint8List(rowBytes * bitmap.height);
  var lastInk = -1;
  for (var y = 0; y < bitmap.height; y++) {
    for (var x = 0; x < bitmap.width; x++) {
      final p = bitmap.getPixel(x, y);
      final luminance = (p.r * 299 + p.g * 587 + p.b * 114) / 1000;
      if (luminance < 220) {
        dots[y * rowBytes + (x >> 3)] |= 0x80 >> (x & 7);
        lastInk = y;
      }
    }
  }
  // Preserve even a single dark pixel in the final row; trim only trailing
  // empty paper (the old rolling-ink heuristic could delete small text).
  if (lastInk < 0) return [];
  final height = (lastInk + 17).clamp(1, bitmap.height).toInt();
  final result = <Uint8List>[];
  for (var y = 0; y < height; y += thermalBandRows) {
    final rows = (height - y).clamp(1, thermalBandRows).toInt();
    final frame = Uint8List(8 + rowBytes * rows);
    frame.setAll(0, [0x1d, 0x76, 0x30, 0, rowBytes & 255, rowBytes >> 8, rows & 255, rows >> 8]);
    frame.setRange(8, frame.length, dots, y * rowBytes);
    result.add(frame);
  }
  return result;
}

/// Send complete commands serially with enough time for a small portable
/// printer to drain its receive buffer. Never retry a partially written job:
/// doing so could duplicate rows or cause a second copy.
Future<void> sendThermalRasterJob(
  Iterable<Uint8List> bands, {
  required Future<bool> Function(List<int>) write,
  required Future<void> Function(Duration) pause,
}) async {
  var framesSent = 0;
  Future<void> send(List<int> bytes) async {
    if (!await write(bytes)) {
      throw StateError('توقف إرسال الطباعة عند الدفعة ${framesSent + 1}. افحص الاتصال والطابعة قبل إعادة الطباعة.');
    }
    framesSent++;
  }
  await send([0x1b, 0x40]); // Initialize once; no resets inside image data.
  await pause(const Duration(milliseconds: 300));
  await send([0x1b, 0x61, 0]); // Left align full-width raster.
  await pause(thermalBandPause);
  for (final band in bands) {
    if (band.length > 512) throw StateError('حجم دفعة الطباعة غير آمن.');
    await send(band);
    await pause(thermalBandPause);
  }
  await send([0x1b, 0x64, 2]); // Short tear-off feed, no extra page.
  await pause(const Duration(seconds: 2));
}
