import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import '../lib/thermal_raster.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Android raw bridge transmits typed frames without extra LF or altered bytes', () async {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final received = <Uint8List>[];
    messenger.setMockMethodCallHandler(thermalRawChannel, (call) async {
      expect(call.method, 'writebytesRaw');
      expect(call.arguments, isA<Uint8List>());
      received.add(Uint8List.fromList(call.arguments as Uint8List));
      return true;
    });
    try {
      final im = img.Image(width: thermalPrintableDots, height: 19, numChannels: 3);
      img.fill(im, color: img.ColorRgb8(255,255,255));
      im.setPixelRgb(0, 18, 0, 0, 0);
      final frames = thermalRasterBands(im);
      await sendThermalRasterJob(frames, write: writeThermalRawBytes, pause: (_) async {});
      expect(received, [[0x1b,0x40], [0x1b,0x61,0], ...frames, [0x1b,0x64,2]]);
      expect(received.expand((f) => f).toList(), [0x1b,0x40,0x1b,0x61,0,...frames.expand((f)=>f),0x1b,0x64,2]);
    } finally {
      messenger.setMockMethodCallHandler(thermalRawChannel, null);
    }
  });

  img.Image white(int h) {
    final im = img.Image(width: thermalPrintableDots, height: h, numChannels: 3);
    img.fill(im, color: img.ColorRgb8(255,255,255));
    return im;
  }

  test('each frame is <=512 bytes with exact unbroken ESC/POS raster rows', () {
    final im = white(23);
    for (var y=0; y<im.height; y++) {
      im.setPixelRgb(y, y, 0, 0, 0);
      im.setPixelRgb(575, y, 0, 0, 0);
    }
    final bands = thermalRasterBands(im);
    expect(bands.length, 4);
    final decoded = <int>[];
    for (final b in bands) {
      expect(b.sublist(0,4), [0x1d,0x76,0x30,0]);
      expect(b[4] + b[5]*256, 72);
      final rows = b[6] + b[7]*256;
      expect(rows, inInclusiveRange(1,6));
      expect(b.length, 8+rows*72);
      expect(b.length, lessThanOrEqualTo(512));
      decoded.addAll(b.sublist(8));
    }
    expect(decoded.length, 23*72);
    for (var y=0; y<23; y++) {
      expect(decoded[y*72+(y>>3)] & (0x80>>(y&7)), isNot(0));
      expect(decoded[y*72+71]&1,1);
    }
  });

  test('last isolated mark is kept and only extra blank paper is trimmed', () {
    final im = white(200);
    im.setPixelRgb(7, 50, 0, 0, 0);
    final bands = thermalRasterBands(im);
    final decoded = bands.expand((b)=>b.sublist(8)).toList();
    expect(decoded.length, 67*72);
    expect(decoded[50*72],1);
    expect(thermalRasterBands(white(200)),isEmpty);
  });

  test('print commands are sent in order, with a pause between every band', () async {
    final im = white(13);
    im.setPixelRgb(1,12,0,0,0);
    final bands = thermalRasterBands(im);
    final writes = <List<int>>[];
    final waits = <Duration>[];
    await sendThermalRasterJob(bands, write:(b) async { writes.add(List.of(b)); return true; },
      pause:(d) async { waits.add(d); });
    expect(writes, [[0x1b,0x40], [0x1b,0x61,0], ...bands, [0x1b,0x64,2]]);
    expect(waits.where((d)=>d==thermalBandPause).length,bands.length+1);
  });

  test('failed Bluetooth write aborts without sending another band or feed', () async {
    final bands = <Uint8List>[Uint8List(12), Uint8List(12)];
    var writes = 0;
    await expectLater(sendThermalRasterJob(bands, write:(_)async=>++writes<3,
      pause:(_)async{}), throwsStateError);
    expect(writes,3);
  });
}
