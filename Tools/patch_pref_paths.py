from pathlib import Path
import sys


REPLACEMENTS = [
    (
        b"/var/jb/var/mobile/Library/Preferences/%@pref.plist\0",
        b"/var/mobile/Library/Preferences/%@pref.plist\0",
    ),
    (
        b"/var/jb/var/mobile/Library/Preferences/%@.plist\0",
        b"/var/mobile/Library/Preferences/%@.plist\0",
    ),
    (
        b"/var/jb/usr/bin/killall\0",
        b"/usr/bin/killall\0",
    ),
]

if len(sys.argv) != 2:
    raise SystemExit("Usage: patch_pref_paths.py /path/to/AutoVPNPref")
path = Path(sys.argv[1])
blob = path.read_bytes()
if blob[:4] != b"\xca\xfe\xba\xbe":
    raise SystemExit("Expected the original two-architecture fat binary")

for old, new in REPLACEMENTS:
    if len(new) > len(old):
        raise SystemExit("Replacement must fit in the original string slot")
    count = blob.count(old)
    if count != 2:
        raise SystemExit(f"Expected two slices for {old!r}, found {count}")
    replacement = new + b"\0" * (len(old) - len(new))
    blob = blob.replace(old, replacement)
    if old in blob:
        raise SystemExit(f"Old path remains: {old!r}")
    if new not in blob:
        raise SystemExit(f"New path missing: {new!r}")
    print(f"PATCHED {count} slices: {old[:-1].decode()} -> {new[:-1].decode()}")

path.write_bytes(blob)
print(f"PASS: preference persistence and fallback respring paths patched in {path.name}")
