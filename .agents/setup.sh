#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

if ! command -v python3 >/dev/null 2>&1; then
    echo "Error: 'python3' is required to validate NasdaqTicker resources." >&2
    exit 1
fi

echo "==> Validating build_app.sh syntax..."
bash -n build_app.sh
echo "build_app.sh syntax: OK"

echo "==> Validating package manifest, resources, and symbol sync..."
python3 - <<'EOF'
import json
import plistlib
import re
import struct
from pathlib import Path

package_swift = Path("Package.swift")
if not package_swift.is_file():
    raise SystemExit("Error: Package.swift not found.")

swift_files = sorted(Path("Sources/NasdaqTicker").rglob("*.swift"))
if not swift_files:
    raise SystemExit("Error: No Swift source files found under Sources/NasdaqTicker.")

plist_path = Path("Resources/Info.plist")
with plist_path.open("rb") as f:
    plist = plistlib.load(f)

if plist.get("CFBundleExecutable") != "NasdaqTicker":
    raise SystemExit("Error: Info.plist CFBundleExecutable must be 'NasdaqTicker'.")
if plist.get("CFBundleIconFile") != "AppIcon":
    raise SystemExit("Error: Info.plist CFBundleIconFile must be 'AppIcon'.")
bundle_id = plist.get("CFBundleIdentifier")
if not isinstance(bundle_id, str) or not bundle_id.strip():
    raise SystemExit("Error: Info.plist CFBundleIdentifier must be a non-empty string.")
min_macos = plist.get("LSMinimumSystemVersion")
if not isinstance(min_macos, str) or not min_macos.strip():
    raise SystemExit("Error: Info.plist LSMinimumSystemVersion must be a non-empty string.")
print(f"Info.plist: OK ({bundle_id} v{plist.get('CFBundleShortVersionString', 'unknown')}, min macOS {min_macos})")

json_path = Path("Resources/nasdaq100.json")
with json_path.open("r", encoding="utf-8") as f:
    data = json.load(f)

if not isinstance(data, list) or not data:
    raise SystemExit("Error: nasdaq100.json must be a non-empty list.")

for idx, item in enumerate(data):
    if not isinstance(item, dict):
        raise SystemExit(f"Error: nasdaq100.json entry {idx} must be an object.")
    sym = item.get("symbol")
    name = item.get("name")
    weight = item.get("weight")
    if not isinstance(sym, str) or not sym.strip():
        raise SystemExit(f"Error: nasdaq100.json entry {idx} has invalid 'symbol'.")
    if not isinstance(name, str) or not name.strip():
        raise SystemExit(f"Error: nasdaq100.json entry {idx} has invalid 'name'.")
    if not isinstance(weight, (int, float)) or isinstance(weight, bool):
        raise SystemExit(f"Error: nasdaq100.json entry {idx} has invalid numeric 'weight'.")

json_symbols = [item["symbol"] for item in data]
print(f"nasdaq100.json: OK ({len(json_symbols)} symbols)")

swift_path = Path("Sources/NasdaqTicker/Data/DefaultNasdaq100.swift")
swift_text = swift_path.read_text(encoding="utf-8")
match = re.search(r'constituents:\s*\[StockConstituent\]\s*=\s*\[(.*?)\]', swift_text, re.S)
if not match:
    raise SystemExit("Error: Could not find constituents array in DefaultNasdaq100.swift.")

swift_symbols = re.findall(r'symbol:\s*"([^"]+)"', match.group(1))
if swift_symbols != json_symbols:
    raise SystemExit(
        f"Error: DefaultNasdaq100.swift ({len(swift_symbols)} symbols) does not match "
        f"nasdaq100.json ({len(json_symbols)} symbols)."
    )
print(f"DefaultNasdaq100.swift sync: OK ({len(swift_symbols)}/{len(json_symbols)} symbols)")

icon_path = Path("Resources/AppIcon.png")
with icon_path.open("rb") as f:
    header = f.read(26)

if len(header) < 26 or header[:8] != b"\x89PNG\r\n\x1a\n" or header[12:16] != b"IHDR":
    raise SystemExit("Error: Resources/AppIcon.png is not a valid PNG file.")

width, height, bit_depth, color_type = struct.unpack(">IIBB", header[16:26])
if width != 1024 or height != 1024 or color_type != 6:
    raise SystemExit(
        f"Error: Resources/AppIcon.png must be 1024x1024 RGBA (got {width}x{height}, color_type={color_type}, bit_depth={bit_depth})."
    )
print(f"AppIcon.png: OK ({width}x{height} RGBA)")
print(f"Swift sources: {len(swift_files)} files")
EOF

if [[ "$(uname -s)" == "Darwin" ]]; then
    if ! command -v swift >/dev/null 2>&1; then
        echo "Error: 'swift' compiler not found. Install Xcode Command Line Tools with: xcode-select --install" >&2
        exit 1
    fi

    echo "==> Swift toolchain:"
    swift --version

    for tool in codesign sips iconutil; do
        if ! command -v "$tool" >/dev/null 2>&1; then
            echo "Warning: '$tool' not found on PATH; build_app.sh packaging/signing requires it." >&2
        fi
    done

    echo "==> Building NasdaqTicker with SwiftPM..."
    swift build
else
    echo "Info: NasdaqTicker is a macOS 13+ SwiftUI/AppKit application (AppKit, SwiftUI, Combine, Security, Network, ServiceManagement)."
    echo "Info: 'swift build' and './build_app.sh' require macOS 13+ with Xcode Command Line Tools."
    echo "Info: Cross-platform repository validation completed successfully."
fi
