#!/bin/sh
# Compiles the Recorder code that needs no watch, runs the checks, then decodes a Swift-compressed file with Python.
set -e
cd "$(dirname "$0")/.."
OUT="${TMPDIR:-/tmp}/recorder-checks-bin"
PY="${PYTHON:-python3}"
swiftc -o "$OUT" Tests/main.swift Shared/RecorderKeys.swift Shared/SampleCompressor.swift Shared/ActivityFormat.swift Shared/HeadphoneFormat.swift \
  Watch/DiagnosticLog.swift Watch/SessionStore.swift
"$OUT" "${TMPDIR:-/tmp}/recorder-checks-py"
"$PY" -I - "${TMPDIR:-/tmp}/recorder-checks-py" <<'PYEOF'
import sys, zlib
d = sys.argv[1]
plain = open(d + "/plain.csv", "rb").read()
back = zlib.decompress(open(d + "/packed.z", "rb").read(), -15)
print(("PASS  " if back == plain else "FAIL  ") + "Python zlib.decompress(-15) reads the file the Swift code compressed")
sys.exit(0 if back == plain else 1)
PYEOF
