#!/bin/bash
# Checks of the published macOS files of nes-lean (a headless NES emulator for the terminal).
# Keeps going after a failure. Network is used for the gpg key and, at the end, for the
# freely redistributable test ROMs that the project's own fetch script pins.
OUT=${OUT:-$PWD/out}; DL=${DL:-$PWD}; JOBDIR=${JOBDIR:-$(cd "$(dirname "$0")" && pwd)}
W=$(mktemp -d /tmp/nes-check.XXXXXX); W=$(cd "$W" && pwd -P)
T="$W/t"; mkdir -p "$OUT/frames" "$T/pal/zip" "$T/pal/dmg" "$W/zip" "$W/dmg" "$W/mnt"
ZIP=nes-lean-macos-arm64.zip; DMG=nes-lean-macos-arm64.dmg
FPR=D53A2B2E95089C5D4633AE7BB409C3B5D0144D7D
COMMIT=25cfeb2b1717c59529e4f1766b10eee03d0c1a00
FETCH_SHA=5246946c59bb1bf8672bba60cf8cd5dafb2e5363cd3520b3b20eef9a2b8bd360
LIMIT=1020
MARK="$W/mark"; touch "$MARK"; sleep 1

lim() { perl -e 'alarm shift @ARGV; exec @ARGV or exit 127' "$@"; }
run() { echo "\$ $*"; lim 120 "$@" </dev/null 2>&1; echo "exit=$?"; }
late() { if [ $SECONDS -gt $LIMIT ]; then echo "skipped: time ($SECONDS s)"; return 0; fi; return 1; }
shot() { sleep 1; screencapture -x "$OUT/$1.png" 2>&1; echo "picture $1.png exit=$?"; }
py() { python3 -I "$W/an.py" "$@" 2>&1; echo "exit=$?"; }
# nes zip|dmg ARGS...: run the emulator from the zip or the disk image in the current folder
nes() {
  local which=$1 bin; shift
  if [ "$which" = dmg ]; then bin=$DB; else bin=$ZB; fi
  echo "[$which] \$ nes $*"
  if [ -z "$bin" ] || [ ! -x "$bin" ]; then echo "  no $which binary"; return 127; fi
  local t0=$SECONDS
  lim "${TMAX:-120}" "$bin" "$@" </dev/null >"$W/o.txt" 2>"$W/e.txt"; local c=$?
  sed 's/^/  out: /' "$W/o.txt" | head -"${NLINES:-40}"; sed 's/^/  err: /' "$W/e.txt" | head -"${ELINES:-20}"
  echo "  exit=$c ($((SECONDS - t0)) s)"; return $c
}
# put FILE OFFSET "HH HH ...": write bytes into a file
put() {
  local f=$1 off=$2 b s=""
  for b in $3; do s="$s\\$(printf %03o $((0x$b)))"; done
  printf "$s" | dd of="$f" bs=1 seek="$off" conv=notrunc 2>/dev/null
}
# mkrom FILE INDEX: 24592-byte NROM file (16 KiB PRG, 8 KiB empty CHR). The program waits two
# vblanks, writes INDEX to palette entry $3F00, resets the scroll, turns on the background
# ($2001 = $0A) and loops; every pixel then shows palette entry $3F00.
BASE="$W/base.nes"
dd if=/dev/zero of="$BASE" bs=24592 count=1 2>/dev/null
put "$BASE" 0 "4E 45 53 1A 01 01 00 00"
put "$BASE" 16 "78 D8 A2 FF 9A A9 00 8D 00 20 8D 01 20 2C 02 20 2C 02 20 10 FB 2C 02 20 10 FB AD 02 20 A9 3F 8D 06 20 A9 00 8D 06 20 A9 00 8D 07 20 A9 00 8D 05 20 8D 05 20 8D 00 20 A9 0A 8D 01 20 4C 3C C0 40"
put "$BASE" 16394 "3F C0 00 C0 3F C0"
mkrom() { cp "$BASE" "$1"; put "$1" 56 "$2"; }

cat > "$W/an.py" <<'PYEOF'
import sys, struct, zlib, wave, array, hashlib, colorsys, os

def ppm(path):
    d = open(path, 'rb').read()
    p = d.split(b'\n', 3)
    if p[0] != b'P6':
        raise ValueError('not a P6 file')
    w, h = map(int, p[1].split())
    return w, h, int(p[2]), p[3]

def png(path):
    d = open(path, 'rb').read()
    if d[:8] != b'\x89PNG\r\n\x1a\n':
        raise ValueError('no PNG signature')
    pos, idat, ihdr, chunks = 8, b'', None, []
    while pos + 12 <= len(d):
        n = struct.unpack('>I', d[pos:pos + 4])[0]
        typ, body = d[pos + 4:pos + 8], d[pos + 8:pos + 8 + n]
        crc = struct.unpack('>I', d[pos + 8 + n:pos + 12 + n])[0]
        chunks.append('%s:%d:%s' % (typ.decode('latin-1'), n, 'crc-ok' if zlib.crc32(typ + body) & 0xffffffff == crc else 'crc-bad'))
        if typ == b'IHDR':
            ihdr = struct.unpack('>IIBBBBB', body)
        if typ == b'IDAT':
            idat += body
        pos += 12 + n
    w, h, depth, ctype = ihdr[:4]
    bpp = {2: 3, 6: 4, 0: 1}[ctype]
    raw = zlib.decompress(idat)
    stride = w * bpp
    out, prev = bytearray(), bytearray(stride)
    for y in range(h):
        f = raw[y * (stride + 1)]
        line = bytearray(raw[y * (stride + 1) + 1:(y + 1) * (stride + 1)])
        if f:
            for i in range(stride):
                a = line[i - bpp] if i >= bpp else 0
                b = prev[i]
                c = prev[i - bpp] if i >= bpp else 0
                if f == 1: line[i] = (line[i] + a) & 255
                elif f == 2: line[i] = (line[i] + b) & 255
                elif f == 3: line[i] = (line[i] + (a + b) // 2) & 255
                elif f == 4:
                    p = a + b - c
                    pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                    line[i] = (line[i] + (a if pa <= pb and pa <= pc else (b if pb <= pc else c))) & 255
        out += line
        prev = line
    return ihdr, chunks, bytes(out)

def colours(px):
    return len(set(px[i:i + 3] for i in range(0, len(px), 3)))

def centre(px, w, h):
    i = ((h // 2) * w + w // 2) * 3
    return tuple(px[i:i + 3])

def hue(rgb):
    hh, s, v = colorsys.rgb_to_hsv(*[c / 255 for c in rgb])
    return '-' if s < 0.15 else '%d' % round(hh * 360)

cmd, args = sys.argv[1], sys.argv[2:]
if cmd == 'info':
    for f in args:
        try:
            if open(f, 'rb').read(2) == b'P6':
                w, h, mx, px = ppm(f)
                print('%s: PPM %dx%d max %d, centre %s, %d colours, pixels sha256 %s' % (os.path.basename(f), w, h, mx, centre(px, w, h), colours(px), hashlib.sha256(px).hexdigest()[:16]))
            else:
                ihdr, chunks, px = png(f)
                w, h = ihdr[0], ihdr[1]
                print('%s: PNG %dx%d depth %d colour type %d, chunks %s, centre %s, %d colours, pixels sha256 %s' % (os.path.basename(f), w, h, ihdr[2], ihdr[3], ' '.join(chunks), centre(px, w, h), colours(px), hashlib.sha256(px).hexdigest()[:16]))
        except Exception as e:
            print('%s: cannot read: %s' % (f, e))
elif cmd == 'same':
    a = png(args[0])[2]
    b = ppm(args[1])[3]
    print('PNG pixels equal PPM pixels:', a == b, len(a), len(b))
elif cmd == 'palette':
    za, db = args
    print('index  rgb (zip)        hue  rgb (dmg)        all pixels alike')
    for i in range(64):
        row = []
        for d in (za, db):
            f = os.path.join(d, 'p%02X.ppm' % i)
            try:
                w, h, mx, px = ppm(f)
                row.append((centre(px, w, h), colours(px)))
            except Exception as e:
                row.append((None, 0))
        (ra, ca), (rb, cb) = row
        print('$%02X    %-16s %4s  %-16s %s' % (i, ra, hue(ra) if ra else '?', rb, 'yes' if ca == 1 and cb == 1 else 'no (%d, %d colours)' % (ca, cb)))
    print('hue by column, rows $1x and $2x:')
    for r in (1, 2):
        vals = []
        for c in range(1, 13):
            try:
                w, h, mx, px = ppm(os.path.join(za, 'p%X%X.ppm' % (r, c)))
                vals.append('$%X%X=%s' % (r, c, hue(centre(px, w, h))))
            except Exception:
                vals.append('$%X%X=?' % (r, c))
        print('  ' + ' '.join(vals))
elif cmd == 'tables':
    T6181798 = [98, 98, 98, 0, 44, 123, 18, 22, 155, 54, 4, 155, 85, 0, 123, 102, 0, 68, 102, 8, 4, 84, 27, 0, 53, 49, 0, 17, 67, 0, 0, 77, 0, 0, 75, 4, 0, 63, 68, 0, 0, 0, 0, 0, 0, 0, 0, 0, 171, 171, 171, 20, 97, 204, 62, 67, 248, 110, 43, 248, 152, 29, 204, 176, 31, 129, 176, 48, 42, 151, 74, 0, 109, 104, 0, 61, 128, 0, 19, 141, 0, 0, 140, 42, 0, 123, 129, 0, 0, 0, 0, 0, 0, 0, 0, 0, 255, 255, 255, 98, 178, 255, 142, 147, 255, 192, 122, 255, 235, 108, 255, 255, 110, 212, 255, 127, 121, 235, 155, 43, 191, 185, 0, 141, 211, 0, 97, 224, 43, 72, 223, 121, 73, 206, 211, 78, 78, 78, 0, 0, 0, 0, 0, 0, 255, 255, 255, 192, 224, 255, 210, 212, 255, 230, 202, 255, 247, 196, 255, 255, 197, 238, 255, 204, 201, 247, 215, 170, 229, 227, 152, 209, 237, 152, 192, 243, 170, 182, 242, 201, 182, 235, 237, 184, 184, 184, 0, 0, 0, 0, 0, 0]
    TDC27D18 = [98, 98, 98, 18, 22, 155, 54, 4, 155, 85, 0, 123, 102, 0, 68, 102, 8, 4, 84, 27, 0, 53, 49, 0, 17, 67, 0, 0, 77, 0, 0, 75, 4, 0, 63, 68, 0, 44, 123, 0, 0, 0, 0, 0, 0, 0, 0, 0, 171, 171, 171, 62, 67, 248, 110, 43, 248, 152, 29, 204, 176, 31, 129, 176, 48, 42, 151, 74, 0, 109, 104, 0, 61, 128, 0, 19, 141, 0, 0, 140, 42, 0, 123, 129, 20, 97, 204, 0, 0, 0, 0, 0, 0, 0, 0, 0, 255, 255, 255, 142, 147, 255, 192, 122, 255, 235, 108, 255, 255, 110, 212, 255, 127, 121, 235, 155, 43, 191, 185, 0, 141, 211, 0, 97, 224, 43, 72, 223, 121, 73, 206, 211, 98, 178, 255, 78, 78, 78, 0, 0, 0, 0, 0, 0, 255, 255, 255, 210, 212, 255, 230, 202, 255, 247, 196, 255, 255, 197, 238, 255, 204, 201, 247, 215, 170, 229, 227, 152, 209, 237, 152, 192, 243, 170, 182, 242, 201, 182, 235, 237, 192, 224, 255, 184, 184, 184, 0, 0, 0, 0, 0, 0]
    REF = {0x00:(84,84,84),0x01:(0,30,116),0x02:(8,16,144),0x03:(48,0,136),0x04:(68,0,100),0x05:(92,0,48),
     0x06:(84,4,0),0x07:(60,24,0),0x08:(32,42,0),0x09:(8,58,0),0x0A:(0,64,0),0x0B:(0,60,0),0x0C:(0,50,60),
     0x10:(152,150,152),0x11:(8,76,196),0x12:(48,50,236),0x13:(92,30,228),0x14:(136,20,176),0x15:(160,20,100),
     0x16:(152,34,32),0x17:(120,60,0),0x18:(84,90,0),0x19:(40,114,0),0x1A:(8,124,0),0x1B:(0,118,40),0x1C:(0,102,120),
     0x20:(236,238,236),0x21:(76,154,236),0x22:(120,124,236),0x23:(176,98,236),0x24:(228,84,236),0x25:(236,88,180),
     0x26:(236,106,100),0x27:(212,136,32),0x28:(160,170,0),0x29:(116,196,0),0x2A:(76,208,32),0x2B:(56,204,108),0x2C:(56,180,204)}
    def h(rgb):
        return colorsys.rgb_to_hls(*[c / 255 for c in rgb])[0] * 360
    def dh(a, b):
        x = (a - b) % 360
        return x - 360 if x > 180 else x
    for d in args:
        got = {}
        for i in range(64):
            try:
                w, hh, mx, px = ppm(os.path.join(d, 'p%02X.ppm' % i))
                got[i] = centre(px, w, hh)
            except Exception:
                pass
        for name, t in (('table at commit 6181798', T6181798), ('table at commit dc27d18', TDC27D18)):
            n = sum(1 for i in got if list(got[i]) == t[3 * i:3 * i + 3])
            print('%s: %d of %d drawn colours equal its entry' % (os.path.basename(d), n, len(got)) + ' (' + name + ')')
        for row in (0x10, 0x20):
            offs, near = [], []
            for k in range(1, 13):
                c = row + k
                if c in got:
                    offs.append(dh(h(got[c]), h(REF[c])))
                    best = min(range(1, 13), key=lambda j: abs(dh(h(got[c]), h(REF[row + j]))))
                    near.append('$%02X->$%02X' % (c, row + best))
            if offs:
                print('%s row $%02X: hue minus 2C02 reference hue (NESdev wiki) per index %s, mean %.1f degrees; nearest reference hue: %s' % (os.path.basename(d), row, [round(o) for o in offs], sum(offs) / len(offs), ' '.join(near)))
elif cmd == 'wav':
    for f in args:
        try:
            wv = wave.open(f, 'rb')
            n = wv.getnframes()
            data = array.array('h', wv.readframes(n))
            if sys.byteorder == 'big':
                data.byteswap()
            rms = (sum(x * x for x in data) / max(1, len(data))) ** 0.5
            print('%s: %d channel(s), %d-bit, %d Hz, %d samples = %.3f s, min %d, max %d, rms %.1f, nonzero %d' % (os.path.basename(f), wv.getnchannels(), 8 * wv.getsampwidth(), wv.getframerate(), n, n / wv.getframerate(), min(data) if data else 0, max(data) if data else 0, rms, sum(1 for x in data if x)))
        except Exception as e:
            print('%s: cannot read: %s' % (f, e))
elif cmd == 'head':
    for f in args:
        try:
            b = open(f, 'rb').read(16)
            print('%s: %d bytes, starts %s %r' % (os.path.basename(f), os.path.getsize(f), b.hex(' '), b[:8]))
        except Exception as e:
            print('%s: %s' % (f, e))
PYEOF

{
echo "=== SETUP system"
sw_vers 2>&1; uname -m; sysctl -n machdep.cpu.brand_string hw.memsize 2>/dev/null
echo "bash $BASH_VERSION"; python3 --version 2>&1; gpg --version 2>&1 | head -1; git --version 2>&1
ls -l "$DL"

echo "=== NEW-1 checksums"
cat "$DL/SHA256SUMS"
(cd "$DL" && grep -E "  ($ZIP|$DMG|nes-lean-macos-arm64-unsigned\.zip|release\.json)\$" SHA256SUMS | while read -r h f; do
  if [ -f "$f" ]; then echo "$h  $f" | shasum -a 256 -c -; else echo "$f: not in the download folder"; fi; done)
if [ -f "$DL/release.json" ]; then grep -E '"(sha256|size|file|identity|notarized|stapled|commit|version)"' "$DL/release.json"; fi
echo "published SHA-256 values (release of commit 25cfeb2):"
for pair in "$ZIP 8852cad1aa59fa13ffe79b1d94325f33c38960aad3c7cc4b221ba34a8fd57bf3" "$DMG 61be8310f6d91b8908dc360905d0f4eaa1094a6b267d8c43850194796cc2c9e3" "nes-lean-macos-arm64-unsigned.zip 4087106e32639d4cc2ce2143d411751880a5af3e36772e7bb8dfe1e0e5914802"; do
  set -- $pair
  if [ -f "$DL/$1" ]; then g=$(shasum -a 256 "$DL/$1" | cut -d' ' -f1); if [ "$g" = "$2" ]; then echo "$1: same as published"; else echo "$1: DIFFERENT ($g)"; fi; else echo "$1: not in the download folder"; fi
done

echo "=== NEW-2 signature of the checksum file"
export GNUPGHOME="$W/gpg"; mkdir -p -m 700 "$GNUPGHOME"
if command -v gpg >/dev/null; then
  if [ -f "$JOBDIR/release-key.asc" ]; then run gpg --batch --import "$JOBDIR/release-key.asc"; fi
  for ks in hkps://keyserver.ubuntu.com hkps://keys.openpgp.org; do
    gpg --batch --list-keys "$FPR" >/dev/null 2>&1 && break
    echo "\$ gpg --keyserver $ks --recv-keys $FPR"; lim 60 gpg --batch --keyserver "$ks" --recv-keys "$FPR" 2>&1; echo "exit=$?"
  done
  lim 30 gpg --batch --list-packets "$DL/SHA256SUMS.asc" 2>&1 | grep -E 'keyid|issuer|sig created'
  echo "\$ gpg --verify SHA256SUMS.asc SHA256SUMS"; lim 30 gpg --batch --verify "$DL/SHA256SUMS.asc" "$DL/SHA256SUMS" 2>&1; echo "exit=$?"
else echo "gpg not present"; fi

echo "=== NEW-3 contents of the zip and the disk image"
run ditto -x -k "$DL/$ZIP" "$W/zip"
run hdiutil attach -nobrowse -readonly -mountpoint "$W/mnt" "$DL/$DMG"
ls -la "$W/mnt"; find "$W/mnt" -maxdepth 4 | sed "s|^$W/mnt|dmg:|"
run ditto "$W/mnt" "$W/dmg"
run hdiutil detach "$W/mnt"
ZB="$W/zip/nes-lean/bin/nes"
DB=$(find "$W/dmg" -type f -name nes 2>/dev/null | head -1)
if [ -n "$NES_BIN" ]; then ZB=$NES_BIN; DB=$NES_BIN; fi
echo "zip binary: ${ZB#$W/}"; echo "dmg binary: ${DB#$W/}"
echo "files in the zip:"; (cd "$W/zip" && find . -type f -exec shasum -a 256 {} \; | sort -k2)
echo "files in the disk image:"; (cd "$W/dmg" && find . -type f -exec shasum -a 256 {} \; | sort -k2)
ls -la "$W/zip/nes-lean" "$W/zip/nes-lean/bin"
if [ -f "$DL/nes-lean-macos-arm64-unsigned.zip" ]; then
  mkdir -p "$W/unsigned"; run ditto -x -k "$DL/nes-lean-macos-arm64-unsigned.zip" "$W/unsigned"
  (cd "$W/unsigned" && find . -type f -exec shasum -a 256 {} \; | sort -k2)
fi
echo "README.txt (zip):"; cat "$W/zip/nes-lean/README.txt"
echo "LICENSE first lines (zip):"; head -3 "$W/zip/nes-lean/LICENSE"

echo "=== NEW-4 code signature and notarization"
for b in "$ZB" "$DB"; do
  echo "-- ${b#$W/}"
  run file "$b"
  run lipo -archs "$b"
  otool -l "$b" 2>/dev/null | grep -A4 LC_BUILD_VERSION | grep -E 'platform|minos|sdk'
  run otool -L "$b"
  run codesign --verify --strict --verbose=2 "$b"
  codesign -dvvv "$b" 2>&1 | grep -E 'Identifier|Format|Authority|TeamIdentifier|Timestamp|flags|Runtime|Notarization'
  run spctl -a -t install -vv "$b"
  run spctl -a -t exec -vv "$b"
done
run codesign -d --entitlements - "$ZB"
echo "-- disk image"
run codesign -dvv "$DL/$DMG"
run spctl -a -t open --context context:primary-signature -vv "$DL/$DMG"
run xcrun stapler validate "$DL/$DMG"
hdiutil imageinfo "$DL/$DMG" 2>&1 | grep -E -i 'format|checksum type|partition-name|Volume|Total Bytes|encrypted' | head -12

echo "=== NEW-5 first start of downloaded copies (quarantine set)"
mkdir -p "$W/q1"; cp "$DL/$ZIP" "$W/q1/"; xattr -w com.apple.quarantine "0081;00000000;Safari;" "$W/q1/$ZIP"; xattr -l "$W/q1/$ZIP"
echo "\$ open $ZIP   (Archive Utility)"; open "$W/q1/$ZIP"; echo "exit=$?"
for i in $(seq 1 30); do [ -f "$W/q1/nes-lean/bin/nes" ] && break; sleep 1; done
sleep 2; ls -la "$W/q1" "$W/q1/nes-lean/bin" 2>&1
if [ ! -f "$W/q1/nes-lean/bin/nes" ]; then
  echo "not unpacked by Archive Utility within 30 s; unpacking with ditto and setting the quarantine attribute"
  ditto -x -k "$W/q1/$ZIP" "$W/q1"; xattr -w com.apple.quarantine "0081;00000000;Safari;" "$W/q1/nes-lean/bin/nes"
fi
echo "quarantine of the unpacked program:"; xattr -p com.apple.quarantine "$W/q1/nes-lean/bin/nes" 2>&1
cd "$W/q1"
echo "\$ nes-lean/bin/nes --help   (first start)"; lim 60 ./nes-lean/bin/nes --help </dev/null 2>&1 | head -5; echo "exit=${PIPESTATUS[0]}"
shot 01-first-start-from-zip
lim 30 osascript -e 'tell application "System Events" to get name of every window of process "CoreServicesUIAgent"' 2>&1
echo "\$ nes-lean/bin/nes   (second start, no arguments)"; lim 60 ./nes-lean/bin/nes </dev/null 2>&1 | head -3; echo "exit=${PIPESTATUS[0]}"
run spctl -a -t install -vv "$W/q1/nes-lean/bin/nes"
run syspolicy_check distribution "$W/q1/nes-lean/bin/nes"
lim 30 osascript -e 'tell application "Finder" to close every window' >/dev/null 2>&1; pkill -x "Archive Utility" 2>/dev/null
mkdir -p "$W/q2"; cp "$DL/$DMG" "$W/q2/"; xattr -w com.apple.quarantine "0081;00000000;Safari;" "$W/q2/$DMG"
ls /Volumes > "$W/vol-before"
echo "\$ open $DMG   (Finder)"; open "$W/q2/$DMG"; echo "exit=$?"
for i in $(seq 1 30); do ls /Volumes > "$W/vol-after"; diff -q "$W/vol-before" "$W/vol-after" >/dev/null || break; sleep 1; done
sleep 4; shot 02-disk-image-opened
VOL=$(diff "$W/vol-before" "$W/vol-after" | sed -n 's/^> //p' | head -1); echo "new volume: $VOL"
if [ -n "$VOL" ]; then
  ls -la "/Volumes/$VOL"
  QB=$(find "/Volumes/$VOL" -type f -name nes 2>/dev/null | head -1)
  echo "quarantine of the program on the volume:"; xattr -p com.apple.quarantine "$QB" 2>&1
  echo "\$ ${QB#/Volumes/} --help   (from the opened disk image)"; lim 60 "$QB" --help </dev/null 2>&1 | head -3; echo "exit=${PIPESTATUS[0]}"
  shot 03-start-from-disk-image
  mkdir -p "$W/apps"; run ditto "$(dirname "$(dirname "$QB")")" "$W/apps/nes-lean"
  echo "\$ copied folder: bin/nes --help"; lim 60 "$W/apps/nes-lean/bin/nes" --help </dev/null 2>&1 | head -2; echo "exit=${PIPESTATUS[0]}"
  lim 30 osascript -e 'tell application "Finder" to close every window' >/dev/null 2>&1
  run hdiutil detach "/Volumes/$VOL"
fi
cd "$T"

echo "=== MAC-5 version"
for w in zip dmg; do
  NLINES=3 ELINES=3 nes $w --version; NLINES=3 ELINES=3 nes $w version; NLINES=3 ELINES=3 nes $w -V
done
echo "\$ grep -n -i version README.txt"; grep -n -i version "$W/zip/nes-lean/README.txt"; echo "grep exit=$?"
echo "\$ strings nes | grep -E '0\.1\.0|poc\.|${COMMIT:0:7}'"; strings -a "$ZB" 2>/dev/null | grep -E "0\.1\.0|poc\.|${COMMIT:0:7}" | head -5; echo "grep exit=${PIPESTATUS[1]}"

echo "=== MAC-7 help text"
NLINES=60 nes zip --help
NLINES=3 nes dmg -h
echo "\$ nes --help | grep -n -i hash"; lim 30 "$ZB" --help </dev/null 2>&1 | grep -n -i hash

echo "=== SETUP test files"
for i in $(seq 0 63); do mkrom "$T/pal/p$(printf %02X $i).nes" "$(printf %02X $i)"; done
cp "$T/pal/p16.nes" "$T/b16.nes"
shasum -a 256 "$BASE" "$T/b16.nes" | sed "s|$W/||"
od -A d -t x1 "$T/b16.nes" | head -6
: > "$T/empty.nes"
printf 'hello, this is text\n' > "$T/text.nes"
{ printf 'PK\003\004'; head -c 200 /dev/zero; } > "$T/zip-header.nes"
head -c 100 "$T/b16.nes" > "$T/trunc.nes"
cp "$T/b16.nes" "$T/mapper255.nes"; put "$T/mapper255.nes" 6 "F0 F0"
cp "$T/b16.nes" "$T/no-prg.nes"; put "$T/no-prg.nes" 4 "00"
printf '0 -\n30 S\n32 -\n' > "$T/start.txt"
printf '0 -\nhello\n' > "$T/bad-line.txt"
printf '0 Q\n' > "$T/bad-button.txt"
mkdir -p "$T/ro"; chmod 555 "$T/ro"
ls -l "$T" | sed 1d

echo "=== MAC-1 colour of every palette index (backdrop \$3F00, 8 frames)"
for w in zip dmg; do
  for i in $(seq 0 63); do
    x=$(printf %02X $i)
    if [ $w = zip ]; then b=$ZB; else b=$DB; fi
    lim 60 "$b" run "$T/pal/p$x.nes" --frames 8 --ppm "$T/pal/$w/p$x.ppm" </dev/null > "$T/pal/$w/p$x.txt" 2>&1 || echo "index $x ($w): exit $?"
  done
done
echo "outputs of index 16:"; cat "$T/pal/zip/p16.txt" "$T/pal/dmg/p16.txt"
py palette "$T/pal/zip" "$T/pal/dmg"
py tables "$T/pal/zip" "$T/pal/dmg"
nes zip run pal/p16.nes --frames 10 --png "$OUT/frames/index-16-zip.png"
nes dmg run pal/p16.nes --frames 10 --png "$OUT/frames/index-16-dmg.png"
nes zip run pal/p2A.nes --frames 10 --png "$OUT/frames/index-2A-zip.png"
py info "$OUT/frames/index-16-zip.png" "$OUT/frames/index-16-dmg.png" "$OUT/frames/index-2A-zip.png"

echo "=== MAC-8 zero frames"
nes zip run b16.nes --frames 0
nes dmg run b16.nes --frames 0 --png zero.png
ls -l zero.png 2>&1

echo "=== MAC-2 messages for files that cannot be read or written"
for w in zip dmg; do
  echo "-- $w"
  nes $w run nonexist.nes
  nes $w run .
  nes $w run b16.nes --frames 2 --input nonexist.txt
  nes $w run b16.nes --frames 2 --png /nonexistent/x.png
  nes $w run b16.nes --frames 2 --png ro/x.png
  nes $w run b16.nes --frames 2 --wav ro/x.wav
done
printf '\200\201 text\n' > nonutf8.txt
nes zip run b16.nes --frames 2 --input nonutf8.txt
nes zip run b16.nes --frames 2 --input ro
nes zip run b16.nes --frames 2 --png ro
nes dmg run b16.nes --frames 2 --ppm ro/x.ppm
echo "lines with 'uncaught exception' over the cases above, zip binary:"
for a in "run nonexist.nes" "run ." "run b16.nes --frames 2 --input nonexist.txt" "run b16.nes --frames 2 --png /nonexistent/x.png" "run b16.nes --frames 2 --png ro/x.png" "run b16.nes --frames 2 --wav ro/x.wav" "run b16.nes --frames 2 --input nonutf8.txt" "run b16.nes --frames 2 --input ro" "run b16.nes --frames 2 --png ro"; do lim 60 "$ZB" $a </dev/null 2>&1; done | grep -c 'uncaught exception'
ls -la ro

echo "=== MAC-3 output path equal to the ROM, and an existing file"
cp b16.nes self-png.nes; cp b16.nes self-ppm.nes; cp b16.nes self-wav.nes; cp b16.nes self-dmg.nes
py head self-png.nes
nes zip run self-png.nes --frames 2 --png self-png.nes
nes zip run self-ppm.nes --frames 2 --ppm self-ppm.nes
nes zip run self-wav.nes --frames 2 --wav self-wav.nes
nes dmg run self-dmg.nes --frames 2 --png self-dmg.nes
py head self-png.nes self-ppm.nes self-wav.nes self-dmg.nes
nes zip run self-png.nes --frames 2
echo "-- the same file under other names"
cp b16.nes self-alt.nes; shasum -a 256 self-alt.nes | sed "s|$W/||"
nes zip run self-alt.nes --frames 2 --png SELF-ALT.NES
py head self-alt.nes; ls -1 | grep -i "^self-alt"; cp b16.nes self-alt.nes
nes zip run self-alt.nes --frames 2 --png ./self-alt.nes
mkdir -p sub; nes zip run self-alt.nes --frames 2 --png sub/../self-alt.nes
nes zip run self-alt.nes --frames 2 --png "$T/self-alt.nes"
ln -sf self-alt.nes link-alt.png; nes zip run self-alt.nes --frames 2 --png link-alt.png
ln -f self-alt.nes hard-alt.png; nes zip run self-alt.nes --frames 2 --png hard-alt.png
nes dmg run self-alt.nes --frames 2 --wav hard-alt.png
cp b16.nes e-000002.nes; nes zip run e-000002.nes --frames 4 --every 2 --png e.nes
printf '0 -\n' > s.txt; nes zip run b16.nes --frames 2 --input s.txt --png s.txt; nes zip run b16.nes --frames 2 --input s.txt --png S.TXT
echo "s.txt now:"; od -c s.txt | head -2; ls -1 | grep -i "^s\.txt"
shasum -a 256 b16.nes self-alt.nes e-000002.nes s.txt | sed "s|$W/||"; py head self-alt.nes e-000002.nes
ls -l e-* 2>&1
for w in zip dmg; do
  printf 'existing text, keep\n' > "existing-$w.png"; py head "existing-$w.png"
  nes $w run b16.nes --frames 2 --png "existing-$w.png"
  py head "existing-$w.png"
done
printf 'existing text, keep\n' > existing.wav; nes zip run b16.nes --frames 2 --wav existing.wav; py head existing.wav
echo "-- two outputs naming one file, and an option given twice"
rm -f same.png same.ppm one.png two.png
nes zip run b16.nes --frames 2 --png same.png --ppm same.png
nes dmg run b16.nes --frames 2 --png same.png --wav ./same.png
nes zip run b16.nes --frames 2 --png one.png --png two.png
ls -l same.png same.ppm one.png two.png 2>&1

echo "=== MAC-6 when output paths are checked (600 frames)"
nes zip run b16.nes --frames 600 --wav ro/x.wav
nes dmg run b16.nes --frames 600 --png ro/x.png
nes zip run b16.nes --frames 6 --wav ro/x.wav
nes zip run b16.nes --frames 600 --png ok6.png --wav ro/y.wav
ls -l ok6.png 2>&1
echo "\$ nes run b16.nes --frames 30 --wav >(wc -c)"; lim 60 "$ZB" run b16.nes --frames 30 --wav >(wc -c > "$W/pipe-bytes") </dev/null 2>&1; echo "exit=$?"; sleep 2; echo "bytes through the pipe: $(cat "$W/pipe-bytes" 2>&1)"
nes zip run b16.nes --frames 2 --wav /dev/null

echo "=== NEW-6 other bad input"
NLINES=3 ELINES=3 nes zip
NLINES=3 ELINES=3 nes zip run
nes zip run b16.nes --frames
nes zip run b16.nes --frames -1
nes zip run b16.nes --frames abc
nes zip run b16.nes --every 0
nes zip run b16.nes --bogus
NLINES=3 ELINES=3 nes zip frobnicate
NLINES=3 ELINES=3 nes zip --bench abc
for f in empty text zip-header trunc mapper255 no-prg; do nes zip run $f.nes --frames 2; done
nes dmg run trunc.nes; nes dmg run mapper255.nes
nes zip run b16.nes --frames 2 --input bad-line.txt
nes zip run b16.nes --frames 2 --input bad-button.txt
nes zip run b16.nes --frames 2 --input .

echo "=== NEW-7 folder and file names with spaces and non-ASCII letters"
mkdir -p "dír 图"; cp b16.nes "dír 图/ròm 🎮.nes"
nes zip run "dír 图/ròm 🎮.nes" --frames 4 --png "dír 图/bild ü.png" --ppm "dír 图/bild ü.ppm" --wav "dír 图/ton ü.wav"
ls -l "dír 图"
py info "dír 图/bild ü.png" "dír 图/bild ü.ppm"
nes dmg run "dír 图/fehlt ü.nes"

echo "=== NEW-8 outputs: PNG, PPM, WAV, --every, --hash; reopen the files"
mkdir -p "$T/empty"; cd "$T/empty"
nes zip run ../b16.nes --frames 3; echo "folder after a run without output options:"; ls -A; cd "$T"
nes zip run b16.nes --frames 6 --png f.png --ppm f.ppm --wav f.wav --hash
py same f.png f.ppm
py info f.png f.ppm
py wav f.wav
run sips -g pixelWidth -g pixelHeight -g format f.png
nes zip run b16.nes --frames 6 --every 2 --png e.png --ppm e.ppm
ls e-0*; py info e-000006.png
nes dmg run b16.nes --frames 6 --every 3 --hash

echo "=== NEW-9 --bench, and a whole-console run on the same Mac"
nes zip --bench 5000000
nes dmg --bench 5000000
nes zip run b16.nes --frames 1200
nes dmg run b16.nes --frames 1200
echo "\$ nes --help | grep -A2 -- '--bench \[N\]:'"; lim 30 "$ZB" --help </dev/null 2>&1 | grep -A2 -- '--bench \[N\]:'

echo "=== SETUP test ROMs pinned by the project (network)"
R=""; export GIT_TERMINAL_PROMPT=0
mkdir -p "$W/repo/SRC/scripts" "$W/repo/SRC/LEAN"
if [ -n "$TEST_ROMS" ]; then R=$TEST_ROMS; echo "test ROMs from $R"; else
lim 90 curl -fsSL --retry 3 -o "$W/repo/SRC/scripts/fetch-testdata.sh" "https://raw.githubusercontent.com/Beneficial-AI-Foundation/nes-lean/$COMMIT/SRC/scripts/fetch-testdata.sh"; echo "curl exit=$?"
GOT=$(shasum -a 256 "$W/repo/SRC/scripts/fetch-testdata.sh" 2>/dev/null | cut -d' ' -f1); echo "fetch-testdata.sh sha256 $GOT"
if [ "$GOT" = "$FETCH_SHA" ]; then
  echo "\$ fetch-testdata.sh --cpu-only"; lim 400 bash "$W/repo/SRC/scripts/fetch-testdata.sh" --cpu-only </dev/null 2>&1 | tail -8; echo "exit=${PIPESTATUS[0]}"
  [ -f "$W/repo/SRC/LEAN/testdata/nes-test-roms/other/nestest.nes" ] && R="$W/repo/SRC/LEAN/testdata/nes-test-roms"
fi
fi
if [ -n "$R" ]; then
  echo "test ROMs at commit $(git -C "$R" rev-parse HEAD 2>&1)"
  mkdir -p "$T/roms"
  for f in other/nestest.nes instr_test-v5/all_instrs.nes instr_test-v5/official_only.nes spritecans-2011/spritecans.nes 240pee/240pee.nes nes15-1.0.0/nes15-NTSC.nes nes15-1.0.0/LICENSE; do
    cp "$R/$f" "$T/roms/" 2>&1
  done
  ls -l "$T/roms"; (cd "$T/roms" && shasum -a 256 *)
else
  echo "test ROMs not available: the sections that need them are skipped"
fi

echo "=== NEW-10 nestest menus with a controller script"
if [ -n "$R" ] && ! late; then
  printf '0 -\n30 S\n36 -\n' > official.txt
  printf '0 -\n30 s\n36 -\n60 S\n66 -\n' > unofficial.txt
  nes zip run roms/nestest.nes --frames 240 --every 60 --input official.txt --png nt-official.png
  cp nt-official-0*.png "$OUT/frames/" 2>&1
  nes dmg run roms/nestest.nes --frames 240 --every 60 --input official.txt
  nes zip run roms/nestest.nes --frames 300 --every 60 --input unofficial.txt --png nt-unofficial.png
  cp nt-unofficial-0*.png "$OUT/frames/" 2>&1
  nes dmg run roms/nestest.nes --frames 300 --every 60 --input unofficial.txt
  nes zip run roms/nestest.nes --frames 240 --every 60
fi

echo "=== MAC-4 instr_test-v5 all_instrs and the README"
echo "\$ grep -n -i -E 'all_instrs|\\\$AB|ATX|LXA|SingleStepTests|unofficial|unstable' README.txt"
grep -n -i -E 'all_instrs|\$AB|ATX|LXA|SingleStepTests|unofficial|unstable' "$W/zip/nes-lean/README.txt"; echo "grep exit=$?"
if [ -n "$R" ] && ! late; then
  TMAX=300 nes zip run roms/all_instrs.nes --frames 2400 --png "$OUT/frames/all_instrs-zip.png"
  late || TMAX=300 nes dmg run roms/all_instrs.nes --frames 2400 --png "$OUT/frames/all_instrs-dmg.png"
  late || TMAX=300 nes zip run roms/official_only.nes --frames 3600 --png "$OUT/frames/official_only-zip.png"
fi

echo "=== NEW-11 frame hashes recorded in the repository (Test/Golden.lean)"
echo "recorded: spritecans 60 07e982a570087379, 120 6e207aa1ad58d617, 600 77a4e4e325a92630; 240pee 240 6ec74fe5a87bb7d5"
if [ -n "$R" ] && ! late; then
  nes zip run roms/spritecans.nes --frames 600 --every 60 --png sc.png
  cp sc-000060.png sc-000600.png "$OUT/frames/" 2>&1; py info sc-000600.png
  nes dmg run roms/spritecans.nes --frames 600 --every 60
  nes zip run roms/240pee.nes --frames 240 --png "$OUT/frames/240pee-240.png"
  nes dmg run roms/240pee.nes --frames 240
fi

echo "=== NEW-12 a game with a controller script and sound (nes15)"
if [ -n "$R" ] && ! late; then
  printf '0 -\n90 S\n94 -\n150 L\n154 -\n180 U\n184 -\n210 R\n214 -\n240 D\n244 -\n270 L\n274 -\n' > play.txt
  nes zip run roms/nes15-NTSC.nes --frames 400 --every 100 --input play.txt --png nes15.png --wav nes15.wav
  cp nes15-000100.png nes15-000400.png "$OUT/frames/" 2>&1
  py wav nes15.wav; py info nes15-000400.png
  nes zip run roms/nes15-NTSC.nes --frames 400 --every 100 --input play.txt
  nes dmg run roms/nes15-NTSC.nes --frames 400 --every 100 --input play.txt
  echo "\$ /usr/bin/time -l nes run nes15-NTSC.nes --frames 1200 --input play.txt"
  /usr/bin/time -l "$ZB" run roms/nes15-NTSC.nes --frames 1200 --input play.txt </dev/null 2>&1 | grep -E 'frames/s|maximum resident|real'
fi

echo "=== NEW-9b --bench with its default count (stopped after 150 s)"
if ! late; then TMAX=150 nes zip --bench; fi

echo "=== NEW-13 reports and removal"
ls "$HOME/Library/Logs/DiagnosticReports" 2>/dev/null | grep -i -E '^nes[-_.]' ; echo "crash reports listed above (if any)"
cp "$HOME/Library/Logs/DiagnosticReports"/nes[-_.]* "$OUT/" 2>/dev/null
chmod 755 "$T/ro"
run rm -rf "$W/zip" "$W/dmg" "$W/q1" "$W/apps"
echo "files changed since the start whose name contains nes-lean, outside the test folder:"
lim 120 find "$HOME/Library" "$HOME/Desktop" "$HOME/Downloads" "$HOME/Documents" /private/tmp -newer "$MARK" \( -iname '*nes-lean*' -o -iname 'nes' -o -iname 'nes.*' \) -not -path "$W/*" 2>/dev/null | head -20
echo "=== END after $SECONDS s"
} 2>&1
cd /; chmod -R u+w "$W" 2>/dev/null; rm -rf "$W"
exit 0
