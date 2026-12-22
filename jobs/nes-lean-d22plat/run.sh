#!/bin/bash
# Checks of the published macOS files of LeanNES 1.0.0 (an app with a window, and the command-line program nes).
# Keeps going after a failure. Network is used only for the gpg key. test-program.nes, beside this script, is the test
# program of the project's own release build (SRC/packaging/package.py: one colour and a tone, not a game). A few more
# steps run only if a folder "own" with further small test programs is put beside this script.
OUT=${OUT:-$PWD/out}; DL=${DL:-$PWD}; JOBDIR=${JOBDIR:-$(cd "$(dirname "$0")" && pwd)}
W=$(mktemp -d /tmp/nes-check.XXXXXX); W=$(cd "$W" && pwd -P)
T="$W/t"; mkdir -p "$OUT/frames" "$T/pal/zip" "$T/pal/dmg" "$W/zip" "$W/dmg" "$W/mnt"
ZIP=LeanNES-macos-arm64.zip; DMG=LeanNES-macos-arm64.dmg
FPR=D53A2B2E95089C5D4633AE7BB409C3B5D0144D7D
COMMIT=bb6507c4690bae4a7c99877f315911c15b8c786f
LIMIT=1000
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
OWN="$JOBDIR/own"
mkrom() { cp "$OWN/palette-base.nes" "$1"; put "$1" 56 "$2"; }   # the colour INDEX in palette entry $3F00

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
(cd "$DL" && grep -E "  ($ZIP|$DMG|LeanNES-macos-arm64-unsigned\.zip|release\.json)\$" SHA256SUMS | while read -r h f; do
  if [ -f "$f" ]; then echo "$h  $f" | shasum -a 256 -c -; else echo "$f: not in the download folder"; fi; done)
if [ -f "$DL/release.json" ]; then grep -E '"(sha256|size|file|identity|notarized|stapled|commit|version)"' "$DL/release.json"; fi
echo "published SHA-256 values (release of commit bb6507c):"
for pair in "$ZIP c86050153d7fa75c167e09c52234074ca19c4b8bf64a8d7c3cdfb4e7e59442a4" "$DMG 8f60d8574bee074910e6bd95bed23761b79a075594740978acab640c351546b4" "LeanNES-macos-arm64-unsigned.zip 28da6796c6db32c43597aba526e4e73a8e8c943868210018fd21aac33b2188da"; do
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
ls -la "$W/mnt"; ls -la "$W/mnt"/*.app/Contents 2>&1
run ditto "$W/mnt" "$W/dmg"
run hdiutil detach "$W/mnt"
APPNAME=LeanNES.app
ZA="$W/zip/$APPNAME"; DA="$W/dmg/$APPNAME"
ZB="$ZA/Contents/MacOS/nes"; DB="$DA/Contents/MacOS/nes"
if [ -n "$NES_BIN" ]; then ZB=$NES_BIN; DB=$NES_BIN; fi
echo "zip program: ${ZB#$W/}"; echo "dmg program: ${DB#$W/}"
echo "files of the app without the Tcl/Tk scripts (zip):"; (cd "$W/zip" && find . -type f -not -path '*/tcl9*' -not -path '*/tk9.0/*' -exec shasum -a 256 {} \; | sort -k2)
echo "the app in the disk image against the one in the zip:"; run diff -r "$ZA" "$DA"
if [ -f "$DL/LeanNES-macos-arm64-unsigned.zip" ]; then
  mkdir -p "$W/unsigned"; run ditto -x -k "$DL/LeanNES-macos-arm64-unsigned.zip" "$W/unsigned"; ls "$W/unsigned"
fi
echo "README.txt:"; cat "$ZA/Contents/Resources/README.txt"
for k in CFBundleName CFBundleShortVersionString CFBundleVersion CFBundleIdentifier LSMinimumSystemVersion; do echo "$k: $(plutil -extract $k raw "$ZA/Contents/Info.plist" 2>&1)"; done

echo "=== NEW-4 code signature and notarization"
for a in "$ZA" "$DA"; do
  echo "-- ${a#$W/}"
  run codesign --verify --deep --strict --verbose=2 "$a"
  codesign -dvvv "$a" 2>&1 | grep -E 'Identifier|Format|Authority|TeamIdentifier|Timestamp|flags|Runtime|Notarization'
  run spctl -a -t exec -vv "$a"
  run xcrun stapler validate "$a"
  for b in "$a/Contents/MacOS/LeanNES" "$a/Contents/MacOS/nes"; do
    run lipo -archs "$b"
    otool -l "$b" 2>/dev/null | grep -A4 LC_BUILD_VERSION | grep -E 'platform|minos|sdk'
    run otool -L "$b"
  done
done
run codesign -d --entitlements - "$ZA"
echo "-- disk image"
run codesign -dvv "$DL/$DMG"
run spctl -a -t open --context context:primary-signature -vv "$DL/$DMG"
run xcrun stapler validate "$DL/$DMG"

cd "$T"

echo "=== MAC-5 version"
for w in zip dmg; do
  NLINES=3 ELINES=3 nes $w --version; NLINES=3 ELINES=3 nes $w version; NLINES=3 ELINES=3 nes $w -V
done
for a in "$ZA" "$DA"; do for o in --version --help --nonsense; do echo "\$ LeanNES $o"; lim 30 "$a/Contents/MacOS/LeanNES" $o </dev/null 2>&1 | head -8; echo "exit=${PIPESTATUS[0]}"; done; done

echo "=== MAC-7 help text"
NLINES=60 nes zip --help
NLINES=3 nes dmg -h
echo "\$ nes --help | grep -n -i hash"; lim 30 "$ZB" --help </dev/null 2>&1 | grep -n -i hash

echo "=== SETUP test files"
cp "$JOBDIR/test-program.nes" "$T/test-program.nes"; cp "$T/test-program.nes" "$T/b16.nes"
if [ -d "$OWN" ]; then
  echo "further test programs: yes"; cp "$OWN/pad8.nes" "$OWN/cycle64.nes" "$T/"
  for i in $(seq 0 63); do mkrom "$T/pal/p$(printf %02X $i).nes" "$(printf %02X $i)"; done
else echo "further test programs: no; only test-program.nes is used"; fi
shasum -a 256 "$T"/*.nes | sed "s|$W/||"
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

echo "=== MAC-1 colour of palette index 16 (test-program.nes, 10 frames)"
for w in zip dmg; do nes $w run test-program.nes --frames 10 --png "$OUT/frames/index-16-$w.png" --ppm "index-16-$w.ppm"; done
py info "$OUT/frames/index-16-zip.png" "$OUT/frames/index-16-dmg.png" index-16-zip.ppm index-16-dmg.ppm
if [ -d "$OWN" ]; then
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
fi

echo "-- the project's test program (backdrop index 16, tone): nes and the app"
nes zip run test-program.nes --frames 120 --png "$OUT/frames/test-program.png" --ppm tp.ppm --wav tp.wav
py info tp.ppm; py wav tp.wav
for w in "$ZA" "$DA"; do run "$w/Contents/MacOS/LeanNES" --selftest test-program.nes 120 app.ppm; run cmp app.ppm tp.ppm; done
if [ -d "$OWN" ]; then
  for x in 01 0C 2A; do lim 30 "$ZA/Contents/MacOS/LeanNES" --selftest pal/p$x.nes 8 app$x.ppm </dev/null 2>&1; cmp app$x.ppm pal/zip/p$x.ppm && echo "index $x: the app and nes draw the same picture"; done
  printf '0 -\n10 A\n20 B\n30 s\n40 S\n50 U\n60 D\n70 L\n80 R\n90 -\n' > pad8.txt
  nes zip run pad8.nes --frames 95 --every 5 --input pad8.txt --ppm pad.ppm
  py info pad-000015.ppm pad-000025.ppm pad-000035.ppm pad-000045.ppm pad-000055.ppm pad-000065.ppm pad-000075.ppm pad-000085.ppm pad-000095.ppm
fi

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

echo "=== MAC-4 the README about instr_test-v5 all_instrs"
echo "\$ grep -n -i -E 'all_instrs|\\\$AB|ATX|LXA|SingleStepTests|unofficial' README.txt"
for a in "$ZA" "$DA"; do grep -n -i -E 'all_instrs|\$AB|ATX|LXA|SingleStepTests|unofficial' "$a/Contents/Resources/README.txt"; echo "grep exit=$?"; done

echo "=== NEW-20 the app with its window"
if [ -z "$NO_WINDOW" ]; then
  mkdir -p "$W/bin"; clang -O1 -Wno-deprecated-declarations -framework ApplicationServices -o "$W/bin/helper" "$JOBDIR/helper.c"; echo "helper: exit=$?"
  caffeinate -dims -t 1200 >/dev/null 2>&1 &
  CAFF=$!
  W="$W" T="$T" OUT="$OUT" DL="$DL" JOBDIR="$JOBDIR" WINDOW_LIMIT="${WINDOW_LIMIT:-560}" PYTHONUNBUFFERED=1 lim 620 python3 "$JOBDIR/window.py" </dev/null 2>&1; echo "window steps exit=$?"
  # stop only what these steps started: window.py writes the process number of every app it starts to started-pids
  if [ -f "$W/started-pids" ]; then
    while read -r p; do case "$(ps -o comm= -p "$p" 2>/dev/null)" in */LeanNES.app/Contents/MacOS/LeanNES) kill "$p"; echo "stopped process $p";; esac; done < "$W/started-pids"
  fi
  kill $CAFF 2>/dev/null
fi

echo "=== NEW-9b --bench with its default count (stopped after 120 s)"
if ! late; then TMAX=120 nes zip --bench; fi

echo "=== NEW-13 reports and removal"
ls "$HOME/Library/Logs/DiagnosticReports" 2>/dev/null | grep -i -E '^(nes|leannes)[-_.]' ; echo "reports listed above (if any)"
cp "$HOME/Library/Logs/DiagnosticReports"/[Nn]es[-_.]* "$HOME/Library/Logs/DiagnosticReports"/LeanNES[-_.]* "$OUT/" 2>/dev/null
chmod 755 "$T/ro"
if [ -f "$W/copied-to-applications" ]; then run rm -rf "/Applications/$APPNAME"; else echo "no copy was made in /Applications"; fi
echo "files changed since the start whose name contains leannes, outside the test folder:"
lim 120 find "$HOME/Library" "$HOME/Desktop" "$HOME/Downloads" "$HOME/Documents" /private/tmp -newer "$MARK" \( -iname '*nes-lean*' -o -iname '*leannes*' -o -iname 'nes' -o -iname 'nes.*' \) -not -path "$W/*" 2>/dev/null | head -20
echo "=== END after $SECONDS s"
} 2>&1
cd /; chmod -R u+w "$W" 2>/dev/null; rm -rf "$W"
exit 0
