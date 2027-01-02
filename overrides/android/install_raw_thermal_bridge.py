#!/usr/bin/env python3
"""Use the pinned Android plugin connection, but add a byte-exact raster method.
Copy the pub dependency locally so shared caches and legacy writebytes remain untouched.
"""
import json
from pathlib import Path
import re
import shutil
from urllib.parse import urlparse, unquote

config = Path(".dart_tool/package_config.json").resolve()
entries = json.loads(config.read_text())["packages"]
pkg = next(p for p in entries if p["name"] == "print_bluetooth_thermal")
uri = urlparse(pkg["rootUri"])
src = Path(unquote(uri.path))
if not src.is_absolute():
    src = (config.parent / src).resolve()
if not re.search(r"(?m)^version:\s*1\.2\.1\s*$", (src / "pubspec.yaml").read_text()):
    raise SystemExit("Expected pinned print_bluetooth_thermal 1.2.1")
dest = Path("vib_overrides/print_bluetooth_thermal_raw").resolve()
if src == dest or dest.exists():
    raise SystemExit("Unexpected already-patched package")
shutil.copytree(src, dest)
target = dest / "android/src/main/kotlin/app/web/groons/print_bluetooth_thermal/PrintBluetoothThermalPlugin.kt"
source = target.read_text()
marker = '}else if (call.method == "writebytes") {'
if source.count(marker) != 1 or 'call.arguments as List<Int>' not in source:
    raise SystemExit("Expected the pinned plugin legacy byte handler")
new = '''}else if (call.method == "writebytesRaw") {
      // Uint8List uses StandardMessageCodec's byte[] representation.
      // Do not use the legacy handler: it expects List<Int> and prepends LF.
      val frame = call.arguments as? ByteArray
      val stream = outputStream
      if (frame == null || frame.isEmpty() || frame.size > 512 || stream == null) {
        result.success(false)
        return
      }
      GlobalScope.launch(Dispatchers.Main) {
        try {
          withContext(Dispatchers.IO) {
            stream.write(frame)
            stream.flush()
          }
          result.success(true)
        } catch (e: Exception) {
          try { stream.close() } catch (_: Exception) {}
          outputStream = null
          Log.e(TAG, "Thermal raw write failed", e)
          result.success(false)
        }
      }
    }else if (call.method == "writebytes") {'''
source = source.replace(marker, new, 1)
target.write_text(source)
pubspec = Path("pubspec.yaml")
yaml = pubspec.read_text()
marker_yaml = "dependency_overrides:\n"
if yaml.count(marker_yaml) != 1:
    raise SystemExit("Expected one existing dependency_overrides section")
pubspec.write_text(yaml.replace(marker_yaml, marker_yaml +
    "  print_bluetooth_thermal:\n    path: vib_overrides/print_bluetooth_thermal_raw\n", 1))
print("Installed byte-exact native raw print bridge; original dependency cache untouched.")
