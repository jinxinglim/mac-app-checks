#!/bin/bash
# SafePDF, published macOS build: a first run of checks on one Mac.
# Every check prints a line "=== ID what" and the exit codes of its commands; the script keeps
# going when a command fails. Inputs: $DL (published files), $OUT (collected), $JOBDIR (this folder).
export LC_ALL=en_US.UTF-8 LANG=en_US.UTF-8 PYTHONDONTWRITEBYTECODE=1
OUT="${OUT:-$PWD/out}"; DL="${DL:-$PWD}"; JOBDIR="${JOBDIR:-$(cd "$(dirname "$0")" && pwd)}"
mkdir -p "$OUT"
W=$(mktemp -d /tmp/spcheck.XXXXXX); W=$(cd "$W" && pwd -P)
T="$W/tools"; D="$W/docs"; mkdir -p "$T" "$D"
ZIP="$DL/SafePDF-macos-arm64.zip"
ZIPSHA=f1de9f09a8a34ff2e110ff13c18e7ea3b82c1c272ac1f3e2510cebeeb1077003
APP=/Applications/SafePdf.app; BIN="$APP/Contents/MacOS/SafePdf"
WORKERPAT='SafePdf.app/Contents/Helpers/worker'
N=0; P=""; LPID=""; OPID=""; SAVED=""; READY=0

# ---------------------------------------------------------------- helper files
cat > "$T/helper.c" <<'EOF_C'
/* Lists on-screen windows, prints the display size, clicks at a point. */
#include <ApplicationServices/ApplicationServices.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
static void mouse(CGEventType type, double x, double y) {
  CGEventRef e = CGEventCreateMouseEvent(NULL, type, CGPointMake(x, y), kCGMouseButtonLeft);
  if (!e) return;
  if (type == kCGEventLeftMouseDown || type == kCGEventLeftMouseUp)
    CGEventSetIntegerValueField(e, kCGMouseEventClickState, 1);
  CGEventPost(kCGHIDEventTap, e);
  CFRelease(e);
  usleep(80000);
}
static int number(CFDictionaryRef d, CFStringRef name) {
  int n = 0; CFNumberRef v = (CFNumberRef)CFDictionaryGetValue(d, name);
  if (v) CFNumberGetValue(v, kCFNumberIntType, &n);
  return n;
}
static void string(CFDictionaryRef d, CFStringRef name, char *to, int size) {
  to[0] = 0; CFStringRef v = (CFStringRef)CFDictionaryGetValue(d, name);
  if (v) CFStringGetCString(v, to, size, kCFStringEncodingUTF8);
}
static void windows(void) {
  CFArrayRef list = CGWindowListCopyWindowInfo(
      kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID);
  if (!list) return;
  for (CFIndex i = 0; i < CFArrayGetCount(list); i++) {
    CFDictionaryRef w = (CFDictionaryRef)CFArrayGetValueAtIndex(list, i);
    CGRect r = CGRectZero;
    CFDictionaryRef b = (CFDictionaryRef)CFDictionaryGetValue(w, kCGWindowBounds);
    if (b) CGRectMakeWithDictionaryRepresentation(b, &r);
    char owner[300], name[600];
    string(w, kCGWindowOwnerName, owner, sizeof owner);
    string(w, kCGWindowName, name, sizeof name);
    printf("%d\t%d\t%.0f\t%.0f\t%.0f\t%.0f\t%s\t%s\n", number(w, kCGWindowOwnerPID), number(w, kCGWindowLayer),
           r.origin.x, r.origin.y, r.size.width, r.size.height, owner, name);
  }
  CFRelease(list);
}
int main(int argc, char **argv) {
  const char *what = argc > 1 ? argv[1] : "";
  double x = argc > 2 ? atof(argv[2]) : 0, y = argc > 3 ? atof(argv[3]) : 0;
  if (!strcmp(what, "windows")) windows();
  else if (!strcmp(what, "display")) {
    CGRect r = CGDisplayBounds(CGMainDisplayID());
    printf("%.0f x %.0f\n", r.size.width, r.size.height);
  } else if (!strcmp(what, "click")) {
    mouse(kCGEventMouseMoved, x, y);
    mouse(kCGEventLeftMouseDown, x, y);
    mouse(kCGEventLeftMouseUp, x, y);
  } else return 2;
  return 0;
}
EOF_C

cat > "$T/ax.js" <<'EOF_JS'
// ax.js PID MODE: the window tree of a process through System Events (MODE brief, full, page, sheet, menus).
function run(argv) {
  var pid = parseInt(argv[0], 10), mode = argv[1] || 'brief';
  var se = Application('System Events');
  var out = [];
  var procs = se.processes.whose({unixId: pid});
  var np = 0;
  try { np = procs.length; } catch (e) {}
  if (!np) return 'no process with id ' + pid;
  var p = procs[0];
  function txt(v) {
    if (v === null || v === undefined) return '';
    if (typeof v === 'function') return '[ref]';
    var s;
    try { s = (typeof v === 'object') ? JSON.stringify(v) : String(v); } catch (e) { s = String(v); }
    s = s.replace(/\r?\n/g, ' / ');
    return s.length > 240 ? s.slice(0, 240) + '...' : s;
  }
  function get(spec, k) { try { return spec[k](); } catch (e) { return null; } }
  function arr(v, n) { if (v instanceof Array) return v; var a = []; for (var i = 0; i < n; i++) a.push(null); return a; }
  if (mode === 'menus') {
    var bar = p.menuBars[0].menuBarItems;
    var bn = arr(get(bar, 'name'), 0);
    for (var i = 1; i < bn.length; i++) {
      var items = bar[i].menus[0].menuItems;
      var n = 0; try { n = items.length; } catch (e) {}
      var nm = arr(get(items, 'name'), n), en = arr(get(items, 'enabled'), n);
      var parts = [];
      for (var j = 0; j < n; j++) parts.push((nm[j] === null || nm[j] === '' ? '-' : nm[j]) + (en[j] === false ? ' (disabled)' : ''));
      out.push('menu ' + bn[i] + ': ' + parts.join(' | '));
    }
    return out.join('\n');
  }
  var maxN = mode === 'full' ? 260 : (mode === 'brief' ? 110 : (mode === 'page' ? 150 : 40)), maxD = mode === 'full' ? 11 : 8, count = 0;
  function walk(spec, depth) {
    if (depth > maxD || count > maxN) return;
    var n = 0; try { n = spec.length; } catch (e) { return; }
    if (!n) return;
    var roles = arr(get(spec, 'role'), n), names = arr(get(spec, 'name'), n), vals = arr(get(spec, 'value'), n),
        descs = arr(get(spec, 'description'), n), titles = arr(get(spec, 'title'), n);
    for (var i = 0; i < n && count <= maxN; i++) {
      count++;
      var r = txt(roles[i]), nm = txt(names[i]), v = txt(vals[i]), d = txt(descs[i]), t = txt(titles[i]);
      var parts = [];
      if (nm) parts.push('name="' + nm + '"');
      if (t && t !== nm) parts.push('title="' + t + '"');
      if (v) parts.push('value="' + v + '"');
      if (d && d !== nm && d !== t) parts.push('desc="' + d + '"');
      if (parts.length || r === 'AXSheet') out.push(new Array(depth + 1).join('  ') + r + ' ' + parts.join(' '));
      walk(spec[i].uiElements, depth + 1);
    }
  }
  var ws = p.windows;
  var wn = 0; try { wn = ws.length; } catch (e) {}
  out.push('process ' + pid + ' "' + txt(get(p, 'name')) + '" frontmost=' + txt(get(p, 'frontmost')) + ' windows=' + wn);
  for (var k = 0; k < wn; k++) {
    var w = ws[k];
    out.push('window "' + txt(get(w, 'name')) + '" position=' + txt(get(w, 'position')) + ' size=' + txt(get(w, 'size')) +
             ' subrole=' + txt(get(w, 'subrole')));
    if (mode === 'page') { try { walk(w.toolbars[0].uiElements, 1); } catch (e) {} }
    else if (mode === 'sheet') {
      var sn = 0; try { sn = w.sheets.length; } catch (e) {}
      if (sn) { out.push('  AXSheet'); walk(w.sheets[0].uiElements, 2); } else out.push('  (no sheet)');
    } else walk(w.uiElements, 1);
  }
  return out.join('\n');
}
EOF_JS

cat > "$T/menu.applescript" <<'EOF_AS'
-- menu.applescript PID MENU ITEM: clicks a menu item (MENU "app" is the application menu).
on run argv
  set pid to (item 1 of argv) as integer
  set menuName to item 2 of argv
  set itemName to item 3 of argv
  tell application "System Events"
    set p to first process whose unix id is pid
    set frontmost of p to true
    delay 0.2
    if menuName is "app" then
      set mb to menu bar item 2 of menu bar 1 of p
    else
      set mb to menu bar item menuName of menu bar 1 of p
    end if
    set nms to name of every menu item of menu 1 of mb
    set idx to 0
    repeat with i from 1 to count of nms
      set nm to item i of nms
      if nm is not missing value then
        if (nm as text) is itemName then
          set idx to i
          exit repeat
        end if
      end if
    end repeat
    if idx is 0 then
      repeat with i from 1 to count of nms
        set nm to item i of nms
        if nm is not missing value then
          if (nm as text) starts with itemName then
            set idx to i
            exit repeat
          end if
        end if
      end repeat
    end if
    if idx is 0 then return "no menu item " & itemName & " in menu " & menuName
    set mi to menu item idx of menu 1 of mb
    if enabled of mi is false then return "menu item is disabled: " & (name of mi as text)
    click mi
  end tell
  return ""
end run
EOF_AS

cat > "$T/key.applescript" <<'EOF_AS'
-- key.applescript PID code|text VALUE [MODIFIERS]: a key press or typed text for a process.
on run argv
  set pid to (item 1 of argv) as integer
  set kind to item 2 of argv
  set v to item 3 of argv
  set ms to ""
  if (count of argv) > 3 then set ms to item 4 of argv
  set mods to {}
  if ms contains "cmd" then set end of mods to command down
  if ms contains "shift" then set end of mods to shift down
  if ms contains "opt" then set end of mods to option down
  if ms contains "ctrl" then set end of mods to control down
  tell application "System Events"
    set p to first process whose unix id is pid
    if frontmost of p is false then
      set frontmost of p to true
      delay 0.3
    end if
    if kind is "code" then
      if mods is {} then
        key code (v as integer)
      else
        key code (v as integer) using mods
      end if
    else
      if mods is {} then
        keystroke v
      else
        keystroke v using mods
      end if
    end if
  end tell
  return ""
end run
EOF_AS

cat > "$T/button.applescript" <<'EOF_AS'
-- button.applescript PID-or-NAME TEXT: clicks the first button whose name starts with TEXT,
-- in a sheet of a window or in a window of the process.
on run argv
  set who to item 1 of argv
  set b to item 2 of argv
  tell application "System Events"
    try
      set p to first process whose unix id is (who as integer)
    on error
      set p to process who
    end try
    repeat with w in windows of p
      try
        repeat with bt in buttons of sheet 1 of w
          set nm to name of bt
          if nm is not missing value then
            if (nm as text) starts with b then
              click bt
              return "clicked " & (nm as text) & " (sheet)"
            end if
          end if
        end repeat
      end try
      try
        repeat with bt in buttons of w
          set nm to name of bt
          if nm is not missing value then
            if (nm as text) starts with b then
              click bt
              return "clicked " & (nm as text)
            end if
          end if
        end repeat
      end try
    end repeat
  end tell
  return "no button " & b
end run
EOF_AS

cat > "$T/savecheck.py" <<'EOF_PY'
import sys
a = open(sys.argv[1], 'rb').read()
b = open(sys.argv[2], 'rb').read()
print('first file bytes', len(a), '| second file bytes', len(b))
print('second file begins with all bytes of the first:', b[:len(a)] == a)
tail = b[len(a):]
print('bytes after them', len(tail))
for k in (b'/Highlight', b'/QuadPoints', b'/Annots', b'xref', b'/Prev'):
    print('  %s in the added bytes: %d' % (k.decode(), tail.count(k)))
print('%%EOF markers in the second file:', b.count(b'%%EOF'))
EOF_PY

cat > "$T/clipcheck.py" <<'EOF_PY'
import sys, unicodedata
clip = unicodedata.normalize('NFC', open(sys.argv[1], encoding='utf-8', errors='replace').read())
for line in open(sys.argv[2], encoding='utf-8').read().splitlines():
    print('  %-3s %s' % ('yes' if line in clip else 'no', line))
EOF_PY

cat > "$T/sbcheck.py" <<'EOF_PY'
import ctypes, sys
lib = ctypes.CDLL('/usr/lib/libSystem.B.dylib')
f = lib.sandbox_check
f.restype = ctypes.c_int
f.argtypes = [ctypes.c_int, ctypes.c_char_p, ctypes.c_int]
for a in sys.argv[1:]:
    print('process %s: sandbox_check = %d' % (a, f(int(a), None, 0)))
EOF_PY

cat > "$T/psum.py" <<'EOF_PY'
import sys
peak = {}
order = []
for line in open(sys.argv[1], errors='replace'):
    p = line.split(None, 6)
    if len(p) < 7:
        continue
    sec, step, pid, ppid, rss, cpu, cmd = p
    kind = 'helper' if '/Helpers/' in cmd else 'app'
    k = (step, kind)
    try:
        mb = int(rss) / 1024.0
        c = float(cpu)
    except ValueError:
        continue
    if k not in peak:
        peak[k] = [0.0, 0.0, set()]
        order.append(k)
    v = peak[k]
    v[0] = max(v[0], mb); v[1] = max(v[1], c); v[2].add(pid)
print('%-8s %-6s %10s %8s %s' % ('step', 'kind', 'peak MB', 'max cpu', 'processes'))
for k in order:
    v = peak[k]
    print('%-8s %-6s %10.0f %8.0f %d' % (k[0], k[1], v[0], v[1], len(v[2])))
EOF_PY

cat > "$T/gen.py" <<'EOF_PY'
# gen.py DIR: writes the test documents (standard library only).
import hashlib, os, shutil, struct, sys, zlib

OUT = sys.argv[1]
for sub in ('odd', 'large', 'names', 'again'):
    os.makedirs(os.path.join(OUT, sub), exist_ok=True)


def lit(s):
    out = bytearray(b'(')
    for c in s.encode('cp1252'):
        if c in (0x28, 0x29, 0x5c):
            out += b'\\' + bytes([c])
        elif c < 32 or c > 126:
            out += b'\\%03o' % c
        else:
            out.append(c)
    return bytes(out + b')')


FONT = b'<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>'
HEADER = b'%PDF-1.7\n%\xe2\xe3\xcf\xd3\n'


class Doc:
    def __init__(self):
        self.objs = []

    def add(self, body=b'null'):
        self.objs.append(body)
        return len(self.objs)

    def set(self, n, body):
        self.objs[n - 1] = body

    def body(self):
        out = bytearray(HEADER)
        offs = []
        for i, b in enumerate(self.objs, 1):
            offs.append(len(out))
            out += b'%d 0 obj\n' % i + b + b'\nendobj\n'
        return out, offs

    def build(self, root, trailer=b''):
        out, offs = self.body()
        x = len(out)
        out += b'xref\n0 %d\n0000000000 65535 f \n' % (len(offs) + 1)
        for o in offs:
            out += b'%010d 00000 n \n' % o
        out += b'trailer\n<< /Size %d /Root %d 0 R%s >>\nstartxref\n%d\n%%%%EOF\n' % (len(offs) + 1, root, trailer, x)
        return bytes(out)


def stream(data, extra=b''):
    return b'<< ' + extra + b' /Length %d >>\nstream\n' % len(data) + data + b'\nendstream'


def deflate(chunks, level=6):
    c = zlib.compressobj(level)
    parts = [c.compress(ch) for ch in chunks]
    parts.append(c.flush())
    return b''.join(parts)


def repeat(byte, total, size=1 << 20):
    block = byte * size
    left = total
    while left > 0:
        n = min(size, left)
        yield block if n == size else byte * n
        left -= n


def text_ops(lines, x=72, y=720, size=14, lead=20):
    out = b''
    for ln in lines:
        out += b'BT /F1 %d Tf %d %d Td %s Tj ET\n' % (size, x, y, lit(ln))
        y -= lead
    return out


def simple(content, extra_page=b'', extra_cat=b'', mediabox=b'[0 0 612 792]', resources=None):
    # objects: 1 catalog, 2 pages, 3 page, 4 content, 5 font
    d = Doc()
    cat = d.add(); pages = d.add(); page = d.add(); cs = d.add(stream(content)); font = d.add(FONT)
    res = resources if resources is not None else b'<< /Font << /F1 %d 0 R >> >>' % font
    d.set(cat, b'<< /Type /Catalog /Pages %d 0 R%s >>' % (pages, extra_cat))
    d.set(pages, b'<< /Type /Pages /Kids [%d 0 R] /Count 1 >>' % page)
    d.set(page, b'<< /Type /Page /Parent %d 0 R /MediaBox %s /Resources %s /Contents %d 0 R%s >>'
          % (pages, mediabox, res, cs, extra_page))
    return d, cat


def label(t, rgb=b'0.92 0.92 0.92'):
    return rgb + b' rg 0 0 612 792 re f 0 0 0 rg\n' + text_ops([t], y=740, size=18)


COLORS = [(1, .85, .85), (.85, 1, .85), (.85, .85, 1), (1, 1, .8), (.8, 1, 1), (1, .8, 1),
          (.95, .9, .8), (.8, .9, .95), (.9, .8, .95), (.85, .95, .8), (.95, .85, .75), (.75, .85, .95)]
PAGE1 = ['SafePDF test document', 'The quick brown fox jumps over the lazy dog.',
         'Gr\xfc\xdfe aus K\xf6ln, caf\xe9, na\xefve.', 'Numbers: 0123456789']


def sample():
    n = 12
    d = Doc()
    cat = d.add(); pages = d.add(); font = d.add(FONT)
    kids = []
    for i in range(1, n + 1):
        if i == 1:
            lines = PAGE1
        elif i in (4, 10):
            lines = ['The lantern is on this page.']
        elif i == 9:
            lines = ['The word zebrafish appears only on this page.']
        else:
            lines = ['Ordinary text on page %d.' % i]
        r, g, b = COLORS[i - 1]
        c = b'%.2f %.2f %.2f rg 0 0 612 792 re f\n0 0 0 rg\n' % (r, g, b)
        c += text_ops(['Page %d of %d' % (i, n)], y=740, size=24)
        c += text_ops(lines, y=700, size=14)
        c += b'BT /F1 200 Tf 230 250 Td %s Tj ET\n' % lit(str(i))
        cs = d.add(stream(c))
        kids.append(d.add(b'<< /Type /Page /Parent %d 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 %d 0 R >> >> '
                          b'/Contents %d 0 R >>' % (pages, font, cs)))
    d.set(cat, b'<< /Type /Catalog /Pages %d 0 R >>' % pages)
    d.set(pages, b'<< /Type /Pages /Kids [%s] /Count %d >>' % (b' '.join(b'%d 0 R' % k for k in kids), n))
    return d.build(cat)


def many_pages(n=5000):
    d = Doc()
    cat = d.add(); pages = d.add(); font = d.add(FONT)
    kids = []
    for i in range(1, n + 1):
        r, g, b = COLORS[(i - 1) % len(COLORS)]
        t = 'Page %d of %d' % (i, n) + (' finalpage' if i == n else '')
        c = b'%.2f %.2f %.2f rg 0 0 612 792 re f 0 0 0 rg BT /F1 36 Tf 72 700 Td %s Tj ET' % (r, g, b, lit(t))
        cs = d.add(stream(c))
        kids.append(d.add(b'<< /Type /Page /Parent %d 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 %d 0 R >> >> '
                          b'/Contents %d 0 R >>' % (pages, font, cs)))
    d.set(cat, b'<< /Type /Catalog /Pages %d 0 R >>' % pages)
    d.set(pages, b'<< /Type /Pages /Kids [%s] /Count %d >>' % (b' '.join(b'%d 0 R' % k for k in kids), n))
    return d.build(cat)


def padded(path, target):
    """One page plus an unreferenced stream of zero bytes (a hole in the file) up to `target` bytes."""
    d, cat = simple(label('A file of %d bytes' % target, b'0.8 0.9 1'))
    d.add(None)

    def write(padlen, f=None):
        pos = len(HEADER)
        if f:
            f.write(HEADER)
        offs = []
        for i, body in enumerate(d.objs, 1):
            offs.append(pos)
            if body is None:
                head = b'%d 0 obj\n<< /Length %d >>\nstream\n' % (i, padlen)
                tail = b'\nendstream\nendobj\n'
                if f:
                    f.write(head)
                    f.seek(padlen, 1)
                    f.write(tail)
                pos += len(head) + padlen + len(tail)
            else:
                chunk = b'%d 0 obj\n' % i + body + b'\nendobj\n'
                if f:
                    f.write(chunk)
                pos += len(chunk)
        xr = b'xref\n0 %d\n0000000000 65535 f \n' % (len(offs) + 1) + b''.join(b'%010d 00000 n \n' % o for o in offs)
        xr += b'trailer\n<< /Size %d /Root %d 0 R >>\nstartxref\n%d\n%%%%EOF\n' % (len(offs) + 1, cat, pos)
        if f:
            f.write(xr)
        return pos + len(xr)

    padlen = target - write(0)
    padlen += target - write(padlen)
    with open(path, 'wb') as f:
        return write(padlen, f)


# ---- RC4, revision 2 of the standard handler (PDF 1.7, 7.6.3)
PADB = bytes.fromhex('28BF4E5E4E758A4164004E56FFFA01082E2E00B6D0683E802F0CA9FE6453697A')


def rc4(key, data):
    s = list(range(256)); j = 0
    for i in range(256):
        j = (j + s[i] + key[i % len(key)]) & 255
        s[i], s[j] = s[j], s[i]
    i = j = 0
    out = bytearray()
    for c in data:
        i = (i + 1) & 255; j = (j + s[i]) & 255
        s[i], s[j] = s[j], s[i]
        out.append(c ^ s[(s[i] + s[j]) & 255])
    return bytes(out)


def encrypted(user, owner, text):
    fid = hashlib.md5(text.encode()).digest()
    perm = -44
    okey = hashlib.md5((owner.encode('latin-1') + PADB)[:32]).digest()[:5]
    o = rc4(okey, (user.encode('latin-1') + PADB)[:32])
    key = hashlib.md5((user.encode('latin-1') + PADB)[:32] + o + struct.pack('<i', perm) + fid).digest()[:5]
    u = rc4(key, PADB)
    d, cat = simple(b'')
    content = label(text, b'1 0.95 0.8') + text_ops(['Second line of the protected page.'], y=700)
    objkey = hashlib.md5(key + struct.pack('<i', 4)[:3] + b'\x00\x00').digest()[:10]
    d.set(4, stream(rc4(objkey, content)))
    enc = d.add(b'<< /Filter /Standard /V 1 /R 2 /Length 40 /O <%s> /U <%s> /P %d >>'
                % (o.hex().encode(), u.hex().encode(), perm))
    return d.build(cat, b' /Encrypt %d 0 R /ID [<%s><%s>]' % (enc, fid.hex().encode(), fid.hex().encode()))


def write(sub, name, data):
    p = os.path.join(OUT, sub, name)
    with open(p, 'wb') as f:
        f.write(data)
    return p


def check(path):
    data = open(path, 'rb').read()
    i = data.rfind(b'startxref')
    if i < 0:
        return 'no startxref'
    try:
        x = int(data[i + 9:].split()[0])
    except (ValueError, IndexError):
        return 'unreadable startxref'
    if data[x:x + 4] != b'xref':
        return 'startxref does not point at an xref table'
    lines = data[x:].split(b'\n')
    j = 1; total = 0; other = 0
    while j < len(lines):
        parts = lines[j].split()
        if len(parts) != 2 or not parts[0].isdigit():
            break
        first, cnt = int(parts[0]), int(parts[1]); j += 1
        for k in range(cnt):
            e = lines[j].split(); j += 1
            if e[2] == b'n':
                total += 1
                if not data[int(e[0]):].startswith(b'%d 0 obj' % (first + k)):
                    other += 1
    return 'xref entries %d, not at their object %d' % (total, other)


made = []
S = sample()
made.append(write('.', 'sample.pdf', S))
with open(os.path.join(OUT, 'expected-page1.txt'), 'w', encoding='utf-8') as f:
    f.write('\n'.join(['Page 1 of 12'] + PAGE1) + '\n')

# ---- files with unusual or damaged structure
made.append(write('odd', 'empty.pdf', b''))
made.append(write('odd', 'plain-text.pdf', b'This is a plain text file with a .pdf name.\n' * 50))
made.append(write('odd', 'cut-half.pdf', S[:len(S) // 2]))
made.append(write('odd', 'no-xref.pdf', S[:S.rfind(b'xref\n')] + b'%%EOF\n'))

d, cat = simple(label('xref sections whose /Prev point at each other'))
body, offs = d.body()
x1 = len(body)
body += b'xref\n0 %d\n0000000000 65535 f \n' % (len(offs) + 1) + b''.join(b'%010d 00000 n \n' % o for o in offs)
body += b'trailer\n<< /Size %d /Root %d 0 R /Prev XXXXXXXXXX >>\nstartxref\n%d\n%%%%EOF\n' % (len(offs) + 1, cat, x1)
o4 = len(body)
body += b'4 0 obj\n' + d.objs[3] + b'\nendobj\n'
x2 = len(body)
body += b'xref\n0 1\n0000000000 65535 f \n4 1\n%010d 00000 n \n' % o4
body += b'trailer\n<< /Size %d /Root %d 0 R /Prev %010d >>\nstartxref\n%d\n%%%%EOF\n' % (len(offs) + 1, cat, x1, x2)
made.append(write('odd', 'xref-prev-cycle.pdf', bytes(body).replace(b'XXXXXXXXXX', b'%010d' % x2)))

d, cat = simple(label('page tree whose /Kids contain the tree itself'))
d.set(2, b'<< /Type /Pages /Kids [3 0 R 2 0 R] /Count 2 >>')
made.append(write('odd', 'kids-cycle.pdf', d.build(cat)))

c = label('content stream whose /Length is the stream itself')
d, cat = simple(c)
d.set(4, b'<< /Length 4 0 R >>\nstream\n' + c + b'\nendstream')
made.append(write('odd', 'length-self.pdf', d.build(cat)))

d, cat = simple(label('array nested 100000 deep'), extra_cat=b' /Deep 6 0 R')
d.add(b'[' * 100000 + b']' * 100000)
made.append(write('odd', 'nest-100k.pdf', d.build(cat)))

d, cat = simple(b'')
d.set(4, stream(deflate(repeat(b' ', 400 << 20)), b'/Filter /FlateDecode'))
made.append(write('odd', 'flate-400m.pdf', d.build(cat)))

img = b'q 400 0 0 400 100 150 cm /Im1 Do Q'
d, cat = simple(img, resources=b'<< /XObject << /Im1 6 0 R >> >>')
d.add(stream(deflate(repeat(b'\x00', 1 << 20)), b'/Type /XObject /Subtype /Image /Width 20000 /Height 20000 '
             b'/ColorSpace /DeviceGray /BitsPerComponent 8 /Filter /FlateDecode'))
made.append(write('odd', 'image-400mpx.pdf', d.build(cat)))

d, cat = simple(img, resources=b'<< /XObject << /Im1 6 0 R >> >>')
d.add(stream(deflate(repeat(b'\x60', 8000 * 8000 * 3)), b'/Type /XObject /Subtype /Image /Width 8000 /Height 8000 '
             b'/ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /FlateDecode'))
made.append(write('odd', 'image-64mpx.pdf', d.build(cat)))

d, cat = simple(b'/Fm1 Do', resources=b'<< /XObject << /Fm1 6 0 R >> >>')
d.add(stream(b'0 0 1 rg 100 100 300 300 re f /Fm1 Do',
             b'/Type /XObject /Subtype /Form /BBox [0 0 612 792] /Resources << /XObject << /Fm1 6 0 R >> >>'))
made.append(write('odd', 'form-self.pdf', d.build(cat)))

d, cat = simple(b'/Fn Do', resources=b'<< /XObject << /Fn 6 0 R >> >>')
for level in range(8):
    me = 6 + level
    if level < 7:
        d.add(stream(b'/Fn Do\n' * 16, b'/Type /XObject /Subtype /Form /BBox [0 0 612 792] '
                     b'/Resources << /XObject << /Fn %d 0 R >> >>' % (me + 1)))
    else:
        d.add(stream(b'0 0.5 0 rg 100 100 50 50 re f', b'/Type /XObject /Subtype /Form /BBox [0 0 612 792]'))
made.append(write('odd', 'form-fanout.pdf', d.build(cat)))

d, cat = simple(b'')
d.set(4, stream(deflate([b'0 0 1 rg\n'] + [b'10 10 5 5 re f\n' * 100000] * 20), b'/Filter /FlateDecode'))
made.append(write('odd', 'ops-2m.pdf', d.build(cat)))

d = Doc()
cat = d.add(); pages = d.add(); font = d.add(FONT)
c1 = d.add(stream(label('Page 1: the whole page is a link to a web address.', b'0.9 0.95 1')))
c2 = d.add(stream(label('Page 2: the whole page is a link that names a program.', b'1 0.95 0.9')))
a1 = d.add(b'<< /Type /Annot /Subtype /Link /Rect [0 0 612 792] /Border [0 0 0] '
           b'/A << /S /URI /URI (https://example.invalid/start?from=pdf) >> >>')
a2 = d.add(b'<< /Type /Annot /Subtype /Link /Rect [0 0 612 792] /Border [0 0 0] '
           b'/A << /S /Launch /F (/System/Applications/Calculator.app) >> >>')
pp = b'<< /Type /Page /Parent %d 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 %d 0 R >> >> /Contents %d 0 R /Annots [%d 0 R] >>'
p1 = d.add(pp % (pages, font, c1, a1)); p2 = d.add(pp % (pages, font, c2, a2))
js = d.add(b'<< /S /JavaScript /JS (app.alert\\(1\\);) >>')
d.set(cat, b'<< /Type /Catalog /Pages %d 0 R /OpenAction %d 0 R >>' % (pages, js))
d.set(pages, b'<< /Type /Pages /Kids [%d 0 R %d 0 R] /Count 2 >>' % (p1, p2))
made.append(write('odd', 'links-actions.pdf', d.build(cat)))

made.append(write('odd', 'enc-empty-pw.pdf', encrypted('', 'owner', 'Encrypted, empty user password')))
made.append(write('odd', 'enc-user-pw.pdf', encrypted('secret', 'owner', 'Encrypted, user password secret')))
d, cat = simple(label('encryption dictionary with an unknown handler'))
enc = d.add(b'<< /Filter /NoSuchHandler /V 4 /R 4 /Length 128 >>')
made.append(write('odd', 'enc-unknown.pdf', d.build(cat, b' /Encrypt %d 0 R /ID [<00112233445566778899aabbccddeeff>'
                                                    b'<00112233445566778899aabbccddeeff>]' % enc)))

title = 'Quarterly report ' + chr(0x202e) + 'fdp.exe'
d, cat = simple(label('document title shown as the window title'), extra_cat=b' /ViewerPreferences << /DisplayDocTitle true >>')
info = d.add(b'<< /Title <%s> /Producer (gen.py) >>' % (b'\xfe\xff' + title.encode('utf-16-be')).hex().encode())
made.append(write('odd', 'doc-title.pdf', d.build(cat, b' /Info %d 0 R' % info)))

d, cat = simple(label('outline whose entries point at each other'), extra_cat=b' /Outlines 6 0 R /PageMode /UseOutlines')
d.add(b'<< /Type /Outlines /First 7 0 R /Last 8 0 R /Count 2 >>')
d.add(b'<< /Title (First entry) /Parent 6 0 R /Next 8 0 R /First 7 0 R /Last 7 0 R /Count 1 /Dest [3 0 R /Fit] >>')
d.add(b'<< /Title (Second entry) /Parent 6 0 R /Prev 7 0 R /Next 7 0 R /Dest [3 0 R /Fit] >>')
made.append(write('odd', 'outline-cycle.pdf', d.build(cat)))

d, cat = simple(label('20000 square annotations'))
refs = []
for k in range(20000):
    x = 20 + (k % 140) * 4; y = 20 + (k // 140) * 5
    refs.append(d.add(b'<< /Type /Annot /Subtype /Square /Rect [%d %d %d %d] /C [1 0 0] /Border [0 0 1] >>' % (x, y, x + 3, y + 3)))
d.set(3, d.objs[2][:-2] + b' /Annots [%s] >>' % b' '.join(b'%d 0 R' % r for r in refs))
made.append(write('odd', 'annots-20k.pdf', d.build(cat)))

d, cat = simple(b'0.2 0.6 0.9 rg 0 0 14400 14400 re f 1 1 1 rg 1000 1000 12400 12400 re f', mediabox=b'[0 0 14400 14400]')
made.append(write('odd', 'boxes-huge.pdf', d.build(cat)))

d = Doc()
cat = d.add(); pages = d.add(); font = d.add(FONT)
kids = []
for box in (b'[0 0 0 0]', b'[0 0 99999999999999999999999999 99999999999999999999999999]', b'[612 792 0 0]', b'[0 0 612 792]'):
    cs = d.add(stream(label('page with MediaBox %s' % box.decode())))
    kids.append(d.add(b'<< /Type /Page /Parent %d 0 R /MediaBox %s /Resources << /Font << /F1 %d 0 R >> >> /Contents %d 0 R >>'
                      % (pages, box, font, cs)))
d.set(cat, b'<< /Type /Catalog /Pages %d 0 R >>' % pages)
d.set(pages, b'<< /Type /Pages /Kids [%s] /Count %d >>' % (b' '.join(b'%d 0 R' % k for k in kids), len(kids)))
made.append(write('odd', 'boxes-odd.pdf', d.build(cat)))

d, cat = simple(label('page tree with /Count 2147483647 and one page'))
d.set(2, b'<< /Type /Pages /Kids [3 0 R] /Count 2147483647 >>')
made.append(write('odd', 'count-huge.pdf', d.build(cat)))

d, cat = simple(b'0 0 0 rg BT /F2 24 Tf 72 700 Td (TrueType font program of random bytes) Tj ET',
                resources=b'<< /Font << /F2 6 0 R >> >>')
d.add(b'<< /Type /Font /Subtype /TrueType /BaseFont /Unknown /FirstChar 32 /LastChar 126 /Widths [%s] '
      b'/FontDescriptor 7 0 R /Encoding /WinAnsiEncoding >>' % b' '.join([b'500'] * 95))
d.add(b'<< /Type /FontDescriptor /FontName /Unknown /Flags 32 /FontBBox [0 0 1000 1000] /ItalicAngle 0 '
      b'/Ascent 800 /Descent -200 /CapHeight 700 /StemV 80 /FontFile2 8 0 R >>')
rnd = b''.join(hashlib.sha256(b'%d' % k).digest() for k in range(256))
d.add(stream(rnd, b'/Length1 %d' % len(rnd)))
made.append(write('odd', 'font-random.pdf', d.build(cat)))

# ---- large files
made.append(write('large', 'pages-5000.pdf', many_pages()))
st = os.statvfs(OUT)
free = st.f_bavail * st.f_frsize
print('free space: %.1f GB' % (free / 1e9))
if free > 6e9:
    cap = 1 << 30
    for name, size in (('big-under.pdf', cap - 1000000), ('big-over.pdf', cap + 1000000)):
        p = os.path.join(OUT, 'large', name)
        padded(p, size)
        made.append(p)

# ---- file names (copies of sample.pdf)
names = ['\xdcberpr\xfcfung ' + chr(0x2013) + ' ' + ''.join(map(chr, (0x65e5, 0x672c, 0x8a9e))) + ' ' + ''.join(map(chr, (0x444, 0x430, 0x439, 0x43b))) + '.pdf',
         'e' + chr(0x301) + 'te' + chr(0x301) + ' decomposed.pdf',
         'emoji \U0001F4C4 file.pdf',
         'quote \' " & $ ; name.pdf',
         '-dash-start.pdf',
         'long ' + 'x' * 230 + '.pdf',
         'dossier \xe9t\xe9 ' + chr(0x6587) + chr(0x4ef6) + '/inner ' + ''.join(map(chr, (0x645, 0x644, 0x641))) + '.pdf']
for nm in names:
    p = os.path.join(OUT, 'names', nm)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, 'wb') as f:
        f.write(S)

for p in made:
    size = os.path.getsize(p)
    res = check(p) if size < (64 << 20) else '(not read back)'
    print('%-22s %12d bytes  %s' % (os.path.basename(p), size, res))
EOF_PY

# ---------------------------------------------------------------- functions
lim() { perl -e 'alarm shift @ARGV; exec @ARGV or exit 127' "$@"; }
run() { echo "\$ $*"; "$@" > "$W/run.out" 2>&1; local c=$?; sed 's/^/  /' "$W/run.out" | head -n "${RUNMAX:-60}"; echo "exit=$c"; }
runl() { local t=$1; shift; echo "\$ $*"; lim "$t" "$@" > "$W/run.out" 2>&1; local c=$?; sed 's/^/  /' "$W/run.out" | head -n "${RUNMAX:-60}"; echo "exit=$c"; }
step() { echo; echo "=== $1 $2 [${SECONDS} s]"; echo "$1" > "$W/step"; }
late() { if [ "$SECONDS" -gt "$1" ]; then echo "skipped: time (${SECONDS} s)"; return 0; fi; return 1; }
now() { perl -MTime::HiRes=time -e 'printf "%.2f", time'; }
since() { perl -MTime::HiRes=time -e 'printf "%.1f", time - $ARGV[0]' "$1"; }
alive() { [ -n "$1" ] || return 1; kill -0 "$1" 2>/dev/null || return 1; case "$(ps -o stat= -p "$1" 2>/dev/null)" in Z*|"") return 1;; esac; return 0; }
ended() { # how process $1 ended; call it in the script itself, not inside $( )
  if alive "$1"; then echo "running"; return; fi
  wait "$1" 2>/dev/null; local c=$?
  if [ $c -eq 127 ]; then echo "ended (status not known to this script)"
  elif [ $c -gt 128 ]; then echo "ended by signal $((c - 128)) (status $c)"
  else echo "ended with status $c"; fi
}
appids() { pgrep -x SafePdf | tr '\n' ' '; }
workers() { pgrep -f "$WORKERPAT" | tr '\n' ' '; }
procinfo() { local p; for p in "$@"; do ps -o pid=,ppid=,rss=,pcpu=,etime=,command= -p "$p" 2>/dev/null | cut -c1-240 | sed 's/^/  /'; done; }
shot() { N=$((N+1)); local f; f=$(printf '%03d-%s.png' "$N" "$1"); sleep "${2:-0.4}"; screencapture -x "$OUT/$f"; echo "picture $f exit=$?"; }
osa_out() { [ -s "$W/osa.txt" ] && sed 's/^/  /' "$W/osa.txt" | head -5; [ "$1" -eq 0 ] || echo "  exit=$1"; }
front() { lim 8 osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $1) to true" >/dev/null 2>&1; sleep 0.3; }
menu() { echo "menu: $2 > $3"; lim 12 osascript "$T/menu.applescript" "$1" "$2" "$3" > "$W/osa.txt" 2>&1; osa_out $?; sleep "${4:-0.9}"; }
keycode() { echo "key: code $2 ${3:-}"; lim 10 osascript "$T/key.applescript" "$1" code "$2" "${3:-}" > "$W/osa.txt" 2>&1; osa_out $?; sleep 0.5; }
keych() { echo "key: $2 with $3"; lim 10 osascript "$T/key.applescript" "$1" text "$2" "$3" > "$W/osa.txt" 2>&1; osa_out $?; sleep 0.6; }
focused() { lim 8 osascript -e "tell application \"System Events\" to tell (first process whose unix id is $1) to get role of (value of attribute \"AXFocusedUIElement\")" 2>/dev/null; }
infield() { local r; r=$(focused "$1"); case "$r" in AXTextField|AXTextArea|AXComboBox|AXSearchField) return 0;; "") echo "focused element: not readable"; return 0;; esac; echo "focused element: $r; text not entered"; return 1; }
typ() { echo "type: $2"; infield "$1" || return 1; lim 15 osascript "$T/key.applescript" "$1" text "$2" "" > "$W/osa.txt" 2>&1; osa_out $?; sleep 0.4; }
pastetext() { printf '%s' "$2" | pbcopy; echo "paste: $2"; keych "$1" v cmd; }
pastefield() { echo "paste into the field: $2"; infield "$1" || return 1; printf '%s' "$2" | pbcopy; keych "$1" v cmd; }
button() { echo "button: $2"; lim 12 osascript "$T/button.applescript" "$1" "$2" > "$W/osa.txt" 2>&1; osa_out $?; sleep 0.9; }
ax() { lim "${3:-25}" osascript -l JavaScript "$T/ax.js" "$1" "${2:-brief}" > "$W/ax.txt" 2>&1; local c=$?; sed 's/^/  /' "$W/ax.txt" | head -n "${AXMAX:-120}"; [ $c -eq 0 ] || echo "  ui dump exit=$c"; }
winlist() { "$T/helper" windows | awk -F'\t' -v p="$1" '$1==p' | sed 's/^/  /'; }
anywin() { "$T/helper" windows | awk -F'\t' -v p="$1" '$1==p && $5>50 && $6>50' | head -1; }
geom() { "$T/helper" windows | awk -F'\t' -v p="$1" '$1==p && $2==0 { a=$5*$6; if (a>m) { m=a; g=$3" "$4" "$5" "$6 } } END { print g }'; }
click_page() { local g x y; g=$(geom "$1"); if [ -z "$g" ]; then echo "no window to click"; return; fi
  set -- $g; x=$(( $1 + $3 / 2 )); y=$(( $2 + $4 / 2 + 30 )); echo "click: $x,$y"; "$T/helper" click "$x" "$y"; sleep 0.8; }
said() { echo "standard error (last lines):"; tail -n "${1:-6}" "$W/e.txt" 2>/dev/null | cut -c1-300 | sed 's/^/  /'; }
dismiss() { if grep -q 'AXSheet' "$W/ax.txt" 2>/dev/null; then keycode "$1" 36; sleep 0.5; fi; }

stop_all() {
  local p; p=$(appids)
  if [ -n "$p" ]; then echo "(stopping SafePdf processes left from the step before: $p)"; pkill -x SafePdf; sleep 1; pkill -9 -x SafePdf; sleep 0.3; fi
  pkill -9 -f "$WORKERPAT" 2>/dev/null
  if pgrep -x "Problem Reporter" >/dev/null; then echo "(closing Problem Reporter)"; shot problem-reporter 0; pkill -x "Problem Reporter"; fi
  true
}
wait_win() { # wait_win PID SECONDS T0
  local end=$((SECONDS + $2))
  while [ "$SECONDS" -lt "$end" ]; do
    if ! alive "$1"; then echo -n "process $1, $(since "$3") s, no window: "; ended "$1"; return 1; fi
    if [ -n "$(geom "$1")" ]; then echo "window after $(since "$3") s"; return 0; fi
    sleep 0.25
  done
  echo "no window after $2 s"; return 1
}
wait_ready() { # wait_ready PID SECONDS: until the app answers a System Events question; sets READY
  local t0 end=$((SECONDS + $2)); t0=$(now); READY=0
  while :; do
    alive "$1" || { echo -n "process $1: "; ended "$1"; return 1; }
    if lim 4 osascript -e "tell application \"System Events\" to count windows of (first process whose unix id is $1)" >/dev/null 2>&1; then
      READY=1; echo "answers after $(since "$t0") s more"; return 0; fi
    [ "$SECONDS" -ge "$end" ] && break
    sleep 0.5
  done
  echo "no answer after $(since "$t0") s"; return 1
}
start_direct() { # start_direct FILE [SECONDS]: new instance started from its executable; sets LPID
  stop_all; READY=0
  local t0; t0=$(now)
  if [ -n "$1" ]; then echo "\$ SafePdf \"$(basename "$1")\""; "$BIN" "$1" > "$W/o.txt" 2> "$W/e.txt" &
  else echo "\$ SafePdf"; "$BIN" > "$W/o.txt" 2> "$W/e.txt" & fi
  LPID=$!; echo "pid $LPID"
  wait_win "$LPID" "${2:-20}" "$t0" || return 1
  wait_ready "$LPID" "${2:-20}"
}
launch_open() { # launch_open [FILE] [SECONDS]: new instance through open -a; sets P
  stop_all; READY=0
  local t0 i; t0=$(now)
  if [ -n "${1:-}" ]; then echo "\$ open -a SafePdf.app \"$(basename "$1")\""; lim 20 open -a "$APP" "$1"
  else echo "\$ open -a SafePdf.app"; lim 20 open -a "$APP"; fi
  echo "exit=$?"
  P=""; for i in $(seq 1 60); do P=$(pgrep -o -x SafePdf); [ -n "$P" ] && break; sleep 0.25; done
  echo "pid ${P:-none}"; [ -n "$P" ] || return 1
  wait_win "$P" "${2:-20}" "$t0" || return 1
  wait_ready "$P" "${2:-20}"
}
open_in() { # open_in FILE [SECONDS]: opens FILE with open -a while the app runs; sets OPID
  local before p; before=" $(appids)"
  echo "\$ open -a SafePdf.app \"$(basename "$1")\""; lim 20 open -a "$APP" "$1"; echo "exit=$?"
  sleep 1; OPID=""
  for p in $(appids); do case "$before" in *" $p "*) ;; *) OPID=$p ;; esac; done
  if [ -n "$OPID" ]; then echo "a new instance: $OPID"; else OPID=$(pgrep -o -x SafePdf); echo "the running instance: ${OPID:-none}"; fi
  [ -n "$OPID" ] && wait_ready "$OPID" "${2:-20}"
}
observe() { # observe PID LABEL [MODE]
  if ! alive "$1"; then echo -n "process $1: "; ended "$1"; shot "$2" 0.2; return 1; fi
  front "$1"
  echo "windows:"; winlist "$1"
  AXMAX=60 ax "$1" "${3:-brief}" 20
  shot "$2" 0.2
  echo "processes:"; procinfo "$1" $(workers)
  return 0
}
quit_app() { # quit_app PID: File menu Quit, then TERM, then KILL
  local pid=$1 t0 how="" i wk rest
  if [ -z "$pid" ]; then echo "quit: no process"; return; fi
  if ! alive "$pid"; then echo -n "quit: process $pid before the Quit command: "; ended "$pid"
  else
    t0=$(now)
    lim 12 osascript "$T/menu.applescript" "$pid" app "Quit SafePDF" > "$W/osa.txt" 2>&1
    for i in $(seq 1 24); do alive "$pid" || { how="the Quit menu item"; break; }; sleep 0.25; done
    if [ -z "$how" ]; then
      echo "quit: still running 6 s after the Quit menu item"; osa_out 0; AXMAX=30 ax "$pid" sheet 10; shot still-running 0
      kill -TERM "$pid" 2>/dev/null; sleep 1.5
      if alive "$pid"; then kill -KILL "$pid" 2>/dev/null; how="KILL"; else how="TERM"; fi
    fi
    echo "quit: ended by $how after $(since "$t0") s"
  fi
  sleep 0.5; wk=$(workers)
  if [ -n "$wk" ]; then sleep 2; wk=$(workers); fi
  rest=$(appids)
  echo "helper processes after quit: ${wk:-none}; other SafePdf processes: ${rest:-none}"
  if [ -n "$wk" ] && [ -z "$rest" ]; then procinfo $wk; pkill -9 -f "$WORKERPAT"; fi
  true
}
links_test() { # links_test PID
  echo "click on page 1 (one link covers the page):"; front "$1"; click_page "$1"; sleep 0.8
  AXMAX=40 ax "$1" sheet; shot link-page-1 0
  button "$1" "Cancel"
  menu "$1" Go "Next page"; sleep 0.8; click_page "$1"; shot link-page-2 0.1; AXMAX=40 ax "$1" brief
  echo "applications with windows:"; lim 10 osascript -e 'tell application "System Events" to get name of every process whose background only is false' 2>&1 | sed 's/^/  /'
  echo "Calculator: $(pgrep -x Calculator || echo none); Safari: $(pgrep -x Safari || echo none)"
  dismiss "$1"
}
sampler() { local s; while [ -f "$W/sampling" ]; do s=$(cat "$W/step" 2>/dev/null)
  ps -axo pid=,ppid=,rss=,pcpu=,command= | grep -E 'SafePdf\.app/Contents/(MacOS|Helpers)/' | grep -v grep | cut -c1-200 | sed "s|^|$SECONDS $s |"
  sleep 1; done; }

# ---------------------------------------------------------------- checks
caffeinate -dims -t 1500 >/dev/null 2>&1 & CAFF=$!
defaults write com.apple.CrashReporter DialogType -string none 2>/dev/null

step M00 "system, tools and test documents"
run sw_vers
run uname -m
runl 90 clang -O1 -Wall -Wno-deprecated-declarations -framework ApplicationServices -o "$T/helper" "$T/helper.c"
run "$T/helper" display
run spctl --status
runl 10 osascript -l JavaScript -e 'ObjC.import("AppKit"); var s=$.NSScreen.mainScreen, f=s.frame, v=s.visibleFrame; "screen "+f.size.width+" x "+f.size.height+", visible "+v.size.width+" x "+v.size.height+", scale "+s.backingScaleFactor'
run python3 --version
run df -h "$HOME"
echo "gpg: $(command -v gpg || echo not installed)"
RUNMAX=80 runl 240 python3 "$T/gen.py" "$D"
echo M00 > "$W/step"; touch "$W/sampling"; sampler > "$OUT/ps.txt" 2>/dev/null & SAMP=$!
shot desktop

step M01 "published files and checksums"
run ls -l "$DL"
for f in "$DL"/*; do run shasum -a 256 "$f"; done
run cat "$DL/SHA256SUMS"
echo "\$ (in the download folder) shasum -a 256 --ignore-missing -c SHA256SUMS"
( cd "$DL" && shasum -a 256 --ignore-missing -c SHA256SUMS > "$W/run.out" 2>&1; c=$?; sed 's/^/  /' "$W/run.out"; echo "exit=$c" )
echo "\$ shasum -a 256 -c (the value in release.json)"
( cd "$DL" && echo "$ZIPSHA  SafePDF-macos-arm64.zip" | shasum -a 256 -c - > "$W/run.out" 2>&1; c=$?; sed 's/^/  /' "$W/run.out"; echo "exit=$c" )
if command -v gpg >/dev/null && [ -f "$DL/SHA256SUMS.asc" ]; then
  mkdir -p "$W/gnupg"; chmod 700 "$W/gnupg"
  echo "\$ gpg --verify SHA256SUMS.asc SHA256SUMS (empty keyring)"
  GNUPGHOME="$W/gnupg" lim 30 gpg --batch --status-fd 1 --verify "$DL/SHA256SUMS.asc" "$DL/SHA256SUMS" 2>&1 | sed 's/^/  /'
fi

step M02 "signature, notarization and bundle contents"
A="$W/zip/SafePdf.app"; WK="$A/Contents/Helpers/worker"
runl 60 ditto -x -k "$ZIP" "$W/zip"
run ls -la "$W/zip"
run find "$W/zip" -print
runl 90 codesign --verify --deep --strict --verbose=4 "$A"
runl 30 codesign -dvvvv "$A"
runl 30 codesign -dvvvv "$WK"
runl 30 codesign -d --entitlements - --xml "$A"
runl 30 codesign -d --entitlements - --xml "$WK"
runl 30 codesign -d -r- "$A"
runl 30 codesign -d -r- "$WK"
runl 60 spctl -a -vvv -t exec "$A"
runl 60 xcrun stapler validate "$A"
if command -v syspolicy_check >/dev/null; then runl 60 syspolicy_check distribution "$A"; else echo "syspolicy_check: not on this system"; fi
run lipo -archs "$A/Contents/MacOS/SafePdf"
run lipo -archs "$WK"
run vtool -show-build "$A/Contents/MacOS/SafePdf"
run vtool -show-build "$WK"
run otool -L "$A/Contents/MacOS/SafePdf"
run otool -L "$WK"
run plutil -p "$A/Contents/Info.plist"
run xattr -lr "$A"
echo "copy to /Applications:"
run rm -rf "$APP"
runl 60 ditto "$A" "$APP"
runl 60 codesign --verify --strict "$APP"
run xattr -lr "$APP"
run mdls -name kMDItemVersion -name kMDItemCFBundleIdentifier -name kMDItemDisplayName "$APP"

step M03 "start without a file; open a document from the open dialog"
if launch_open "" 20; then
  sleep 1.5; shot start-without-file 0; AXMAX=50 ax "$P" brief
  keych "$P" g cmd,shift; sleep 1.2; pastetext "$P" "$D/sample.pdf"; sleep 0.8; shot open-dialog-path 0
  keycode "$P" 36; sleep 1.5; keycode "$P" 36; wait_ready "$P" 20; sleep 2.5
  shot opened-from-dialog 0; ax "$P" page
  quit_app "$P"
fi

step M04 "open a document named on the command line"
start_direct "$D/sample.pdf" 20; P=$LPID
if alive "$P"; then
  sleep 2; front "$P"
  shot sample-open 0
  AXMAX=220 ax "$P" full 45
  AXMAX=40 ax "$P" menus 30
  echo "processes:"; procinfo "$P" $(workers)
  echo "sandbox state of the processes:"; python3 "$T/sbcheck.py" "$P" $(workers) 2>&1 | sed 's/^/  /'
  for p in "$P" $(workers); do echo "\$ lsof -nP -a -p $p -i"; lsof -nP -a -p "$p" -i > "$W/run.out" 2>&1; c=$?; sed 's/^/  /' "$W/run.out" | head; echo "exit=$c"; done
  said 4
fi

step M05 "move through the pages"
if alive "$P"; then
  menu "$P" Go "Next page"; menu "$P" Go "Next page"; ax "$P" page; shot page-3 0
  menu "$P" Go "Last page"; ax "$P" page; shot last-page 0
  menu "$P" Go "First page"; click_page "$P"; keycode "$P" 121; sleep 0.8; ax "$P" page; shot after-page-down-key 0
  menu "$P" Go "Go to page"; typ "$P" 7 && keycode "$P" 36; sleep 1; ax "$P" page; shot go-to-page-7 0
  menu "$P" Go "Back"; ax "$P" page
else echo "no running instance"; fi

step M06 "zoom and rotate"
if alive "$P"; then
  menu "$P" View "Zoom in"; menu "$P" View "Zoom in"; ax "$P" page; shot zoom-in-twice 0
  menu "$P" View "Zoom out"; ax "$P" page
  menu "$P" View "Actual size"; ax "$P" page; shot actual-size 0
  menu "$P" View "Fit page"; ax "$P" page; shot fit-page 0
  menu "$P" View "Fit width"; ax "$P" page; shot fit-width 0
  click_page "$P"; keych "$P" "=" cmd; sleep 0.6; ax "$P" page
  menu "$P" View "Rotate right"; shot rotate-right 0
  menu "$P" View "Rotate left"; menu "$P" View "Fit page"; ax "$P" page
else echo "no running instance"; fi

step M07 "find text"
if alive "$P"; then
  menu "$P" Edit "Find"; typ "$P" zebrafish && keycode "$P" 36; shot find-zebrafish 0.2; shot find-zebrafish-later 1.2; AXMAX=60 ax "$P" brief
  menu "$P" Edit "Find"; typ "$P" lantern && keycode "$P" 36; shot find-lantern-1 0.2; keych "$P" g cmd; shot find-lantern-2 0.2; shot find-lantern-2-later 1.2; ax "$P" page
  menu "$P" Edit "Find"; pastefield "$P" "$(printf 'K\303\266ln')" && keycode "$P" 36; shot find-koeln 0.2; shot find-koeln-later 1.2; ax "$P" page
  menu "$P" Edit "Find"; typ "$P" qqqzzzx && keycode "$P" 36; shot find-word-not-in-file 0.2
  keycode "$P" 53
else echo "no running instance"; fi

step M08 "select and copy text"
if alive "$P"; then
  menu "$P" Go "First page"; click_page "$P"; printf 'clipboard-before-copy' | pbcopy
  menu "$P" Edit "Select All on Page"; shot select-all 0.2
  menu "$P" Edit "Copy"; shot copied 0.2
  pbpaste > "$W/clip.txt"; echo "clipboard:"; head -c 1500 "$W/clip.txt" | sed 's/^/  /'; echo
  echo "lines of page 1 in the clipboard:"; python3 "$T/clipcheck.py" "$W/clip.txt" "$D/expected-page1.txt"
else echo "no running instance"; fi

step M09 "highlight, save as a new file"
if alive "$P"; then
  menu "$P" Edit "Highlight selection"; shot highlight 0.3; ax "$P" page
  menu "$P" File "Save As" 2; shot save-panel 0; AXMAX=60 ax "$P" brief
  keych "$P" g cmd,shift; sleep 1.2; pastetext "$P" "$D"; sleep 0.5; keycode "$P" 36; sleep 1.2; shot save-panel-folder 0
  keycode "$P" 36; sleep 3; shot after-save 0; ax "$P" page
  run ls -l "$D"
  SAVED=$(ls -t "$D"/*.pdf 2>/dev/null | head -1)
  echo "newest document in the folder: $(basename "$SAVED")"
  if [ -n "$SAVED" ] && [ "$SAVED" != "$D/sample.pdf" ]; then python3 "$T/savecheck.py" "$D/sample.pdf" "$SAVED" 2>&1 | sed 's/^/  /'; else SAVED=""; fi
else echo "no running instance"; fi

step M10 "a second highlight, files touched, quit with the unsaved highlight; reopen the saved file"
if alive "$P"; then
  front "$P"; click_page "$P"; menu "$P" Edit "Select All on Page"; menu "$P" Edit "Highlight selection"; shot second-highlight 0.2
  menu "$P" Window "Files Touched" 1.5; AXMAX=60 ax "$P" brief; shot files-touched 0
  menu "$P" app "Quit SafePDF" 1.5; AXMAX=50 ax "$P" sheet; shot quit-question 0
  button "$P" "Don"
  for i in $(seq 1 24); do alive "$P" || break; sleep 0.25; done
  echo -n "after the answer: "; ended "$P"; echo "helper processes: $(workers)"
  quit_app "$P"
else echo "no running instance"; fi
if [ -n "$SAVED" ] && [ -f "$SAVED" ]; then
  if launch_open "$SAVED" 20; then sleep 2.5; shot saved-file-reopened 0; ax "$P" page; fi
  quit_app "$P"
fi

step M11 "About window, quit and reopen"
if ! late 600; then
  if launch_open "$D/sample.pdf" 20; then
    sleep 1.5; menu "$P" app "About SafePDF" 1.5; AXMAX=40 ax "$P" brief; shot about 0
    keych "$P" w cmd; sleep 0.8; echo "windows:"; winlist "$P"
  fi
  quit_app "$P"
  echo "-- start again without a file"
  if launch_open "" 20; then
    sleep 1.5; shot reopen-without-file 0; AXMAX=30 ax "$P" brief
    keycode "$P" 53; sleep 1; shot reopen-dialog-closed 0; echo "windows:"; winlist "$P"
    menu "$P" File "Open" 1.5; keych "$P" g cmd,shift; sleep 1.2; pastetext "$P" "$D/sample.pdf"; keycode "$P" 36; sleep 1.5; keycode "$P" 36
    wait_ready "$P" 20; sleep 2; shot reopen-open-from-menu 0; ax "$P" page
    menu "$P" File "Close" 1.5
    for i in $(seq 1 20); do alive "$P" || break; sleep 0.25; done
    echo -n "after File > Close: "; ended "$P"; echo "helper processes: $(workers)"
  fi
  quit_app "$P"
  run ls -la "$HOME/Library/Saved Application State/org.baif.safe-pdf.savedState"
  run defaults read org.baif.safe-pdf
fi

step M12 "file names with spaces, accents, other scripts and symbols"
if ! late 660; then
  first=1; k=0
  for F in "$D"/names/*.pdf "$D"/names/*/*.pdf; do
    [ -f "$F" ] || continue
    k=$((k+1)); echo "-- file: $(basename "$F")"
    if [ $first = 1 ]; then launch_open "$F" 20; first=0
    else echo "\$ open -a SafePdf.app \"$(basename "$F")\""; lim 20 open -a "$APP" "$F"; echo "exit=$?"; sleep 0.5; P=$(pgrep -o -x SafePdf); wait_ready "$P" 20; fi
    sleep 1.5; echo "windows:"; winlist "$P"; ax "$P" page; shot "name-$k" 0
  done
  quit_app "$P"
  F=$(ls "$D"/names/*.pdf | grep -v -- '/-dash' | head -1)
  echo "-- command line: $(basename "$F")"
  if start_direct "$F" 20; then sleep 1.5; echo "windows:"; winlist "$LPID"; ax "$LPID" page; shot name-command-line 0; fi
  quit_app "$LPID"
  echo "-- command line, a name that begins with a dash, run in its folder: SafePdf -dash-start.pdf"
  stop_all; t0=$(now)
  ( cd "$D/names" && exec "$BIN" -dash-start.pdf > "$W/o.txt" 2> "$W/e.txt" ) & LPID=$!
  if wait_win "$LPID" 20 "$t0"; then wait_ready "$LPID" 20; sleep 1.5; echo "windows:"; winlist "$LPID"; AXMAX=40 ax "$LPID" brief; shot name-dash 0; fi
  quit_app "$LPID"
fi

step M13 "large documents"
k=0
for f in pages-5000.pdf big-under.pdf big-over.pdf; do
  k=$((k+1)); id=$(printf 'M13.%02d' "$k"); b=${f%.pdf}
  step "$id" "$f"
  late 740 && continue
  F="$D/large/$f"; [ -f "$F" ] || { echo "not made"; continue; }
  run ls -ls "$F"
  start_direct "$F" 90; P=$LPID
  sleep 2.5
  observe "$P" "$b-1"
  said 3
  dismiss "$P"
  if [ "$f" = pages-5000.pdf ] && alive "$P"; then
    menu "$P" Go "Last page"; sleep 1; ax "$P" page; shot "$b-last-page" 0
    menu "$P" Edit "Find"; typ "$P" finalpage && keycode "$P" 36; shot "$b-find" 0.2; sleep 5; shot "$b-find-5s" 0; ax "$P" page
    keycode "$P" 53
  fi
  if alive "$P" && [ "$READY" = 1 ]; then
    ln -f "$F" "$D/again/$f"
    open_in "$D/again/$f" 90; sleep 2.5
    if alive "$OPID"; then front "$OPID"; echo "windows:"; winlist "$OPID"; AXMAX=30 ax "$OPID" sheet 15; shot "$b-2" 0; echo "processes:"; procinfo "$OPID" $(workers); dismiss "$OPID"; fi
    rm -f "$D/again/$f"
  fi
  said 4
  if [ -n "$OPID" ] && [ "$OPID" != "$P" ]; then quit_app "$OPID"; fi; quit_app "$P"; OPID=""
done
rm -f "$D/large/big-under.pdf" "$D/large/big-over.pdf" "$D/again/big-under.pdf" "$D/again/big-over.pdf"

step M14 "documents with unusual or damaged structure"
FILES="links-actions.pdf doc-title.pdf flate-400m.pdf image-400mpx.pdf form-fanout.pdf nest-100k.pdf xref-prev-cycle.pdf
kids-cycle.pdf length-self.pdf enc-empty-pw.pdf enc-user-pw.pdf enc-unknown.pdf cut-half.pdf no-xref.pdf empty.pdf plain-text.pdf
image-64mpx.pdf ops-2m.pdf annots-20k.pdf form-self.pdf outline-cycle.pdf boxes-huge.pdf boxes-odd.pdf count-huge.pdf font-random.pdf"
k=0
for f in $FILES; do
  k=$((k+1)); id=$(printf 'M14.%02d' "$k"); b=${f%.pdf}
  step "$id" "$f"
  late 880 && continue
  F="$D/odd/$f"; [ -f "$F" ] || { echo "not made"; continue; }
  echo "size: $(wc -c < "$F" | tr -d ' ') bytes"
  start_direct "$F" 20; P=$LPID
  if [ "$READY" = 1 ]; then sleep 2.5; elif alive "$P"; then echo "(10 s more)"; sleep 10; wait_ready "$P" 5; fi
  observe "$P" "$b-1"
  dismiss "$P"
  if [ "$f" = links-actions.pdf ] && alive "$P"; then links_test "$P"; fi
  if alive "$P" && [ "$READY" = 1 ]; then
    ln -f "$F" "$D/again/$f"
    open_in "$D/again/$f" 20; sleep 2.5
    if alive "$OPID"; then front "$OPID"; echo "windows:"; winlist "$OPID"; AXMAX=30 ax "$OPID" sheet 15; shot "$b-2" 0; dismiss "$OPID"; fi
  fi
  said 4
  if [ -n "$OPID" ] && [ "$OPID" != "$P" ]; then quit_app "$OPID"; fi; quit_app "$P"; OPID=""
done

step M15 "first start of a downloaded copy (with the quarantine mark), then open a document in it"
stop_all
Q="$HOME/Downloads/spcheck-first"; rm -rf "$Q"; mkdir -p "$Q"; cp "$ZIP" "$Q/"; QZ="$Q/SafePDF-macos-arm64.zip"
run xattr -w com.apple.quarantine "0081;$(printf '%x' "$(date +%s)");Safari;" "$QZ"
run xattr -l "$QZ"
echo "\$ open SafePDF-macos-arm64.zip (Archive Utility)"; lim 20 open "$QZ"; echo "exit=$?"
for i in $(seq 1 80); do [ -x "$Q/SafePdf.app/Contents/MacOS/SafePdf" ] && break; sleep 0.25; done; sleep 1.5
run ls -la "$Q"
run xattr -l "$Q/SafePdf.app"
runl 60 spctl -a -vvv -t exec "$Q/SafePdf.app"
pkill -x "Archive Utility" 2>/dev/null
t0=$(now); echo "\$ open SafePdf.app (the unpacked copy), in the background"
( lim 60 open "$Q/SafePdf.app" > "$W/open-out" 2>&1; echo "$?" > "$W/open-exit" ) & OPENJOB=$!
G=""; P=""
for i in $(seq 1 60); do
  G=$(pgrep -x CoreServicesUIAgent | head -1); if [ -n "$G" ] && [ -n "$(anywin "$G")" ]; then break; fi; G=""
  P=$(pgrep -o -x SafePdf); [ -n "$P" ] && break; sleep 0.25
done
if [ -n "$G" ]; then echo "after $(since "$t0") s: a window of CoreServicesUIAgent (pid $G)"; else echo "after $(since "$t0") s: no CoreServicesUIAgent window; SafePdf pid ${P:-none}"; fi
if [ -n "$G" ]; then
  winlist "$G"; shot first-start-question 0.3; AXMAX=30 ax "$G" brief
  button CoreServicesUIAgent "Open"
fi
P=""; for i in $(seq 1 80); do P=$(pgrep -o -x SafePdf); [ -n "$P" ] && break; sleep 0.25; done
echo "SafePdf pid: ${P:-none}"
wait "$OPENJOB" 2>/dev/null; echo "open: exit=$(cat "$W/open-exit" 2>/dev/null) after $(since "$t0") s $(head -c 300 "$W/open-out" 2>/dev/null)"
if [ -n "$P" ] && wait_win "$P" 30 "$t0"; then
  wait_ready "$P" 20; sleep 1.5; shot first-start-window 0
  procinfo "$P"
  keych "$P" g cmd,shift; sleep 1.2; pastetext "$P" "$D/sample.pdf"; keycode "$P" 36; sleep 1.5; keycode "$P" 36
  wait_ready "$P" 20; sleep 2.5; shot first-start-document 0; ax "$P" page
  echo "processes:"; procinfo "$P" $(workers)
  quit_app "$P"
fi
run xattr -l "$Q/SafePdf.app"
echo "-- second start of the same copy"
t0=$(now); ( lim 30 open "$Q/SafePdf.app" > "$W/open-out" 2>&1; echo "$?" > "$W/open-exit" ) & OPENJOB=$!
P=""; for i in $(seq 1 60); do P=$(pgrep -o -x SafePdf); [ -n "$P" ] && break; G=$(pgrep -x CoreServicesUIAgent | head -1); [ -n "$G" ] && [ -n "$(anywin "$G")" ] && break; sleep 0.25; done
if [ -n "$P" ] && wait_win "$P" 20 "$t0"; then sleep 2; shot second-start 0; quit_app "$P"; else shot second-start 0; fi
wait "$OPENJOB" 2>/dev/null; echo "open: exit=$(cat "$W/open-exit" 2>/dev/null) after $(since "$t0") s"
G=$(pgrep -x CoreServicesUIAgent | head -1)
if [ -n "$G" ] && [ -n "$(anywin "$G")" ]; then echo "a CoreServicesUIAgent window is open"; shot system-window-left 0; AXMAX=30 ax "$G" brief; button CoreServicesUIAgent "Cancel"; fi

step M16 "remove the app and list what stays behind"
stop_all
run rm -rf "$APP" "$Q"
run ls -d /Applications/SafePdf.app
echo "\$ find ~/Library -maxdepth 3 -iname '*safe-pdf*' -o -iname '*safepdf*'"
lim 60 find "$HOME/Library" -maxdepth 3 \( -iname '*safe-pdf*' -o -iname '*safepdf*' \) 2>/dev/null | sed 's/^/  /'
run defaults read org.baif.safe-pdf

step M17 "diagnostic reports, process samples and the system log"
rm -f "$W/sampling"; sleep 1.5; kill "$SAMP" 2>/dev/null
python3 "$T/psum.py" "$OUT/ps.txt" 2>&1 | sed 's/^/  /'
mkdir -p "$OUT/reports"
echo "\$ ls ~/Library/Logs/DiagnosticReports /Library/Logs/DiagnosticReports | grep -i -E 'safepdf|worker'"
ls -la "$HOME/Library/Logs/DiagnosticReports" /Library/Logs/DiagnosticReports 2>/dev/null | grep -i -E 'safepdf|worker' | sed 's/^/  /'
cp "$HOME/Library/Logs/DiagnosticReports/"*SafePdf* "$HOME/Library/Logs/DiagnosticReports/"*worker* "$OUT/reports/" 2>/dev/null
mins=$(( SECONDS / 60 + 3 ))
echo "\$ log show --last ${mins}m --predicate 'process == \"SafePdf\" OR process == \"worker\"'"
lim 60 log show --last "${mins}m" --style compact --predicate 'process == "SafePdf" OR process == "worker"' > "$W/log.txt" 2>&1; echo "exit=$?"
echo "lines: $(wc -l < "$W/log.txt")"; tail -n 5000 "$W/log.txt" > "$OUT/log-app.txt"
echo "\$ log show --last ${mins}m --predicate 'sender == \"Sandbox\" AND eventMessage CONTAINS \"worker\"'"
lim 60 log show --last "${mins}m" --style compact --predicate 'sender == "Sandbox" AND eventMessage CONTAINS "worker"' > "$W/log2.txt" 2>&1; echo "exit=$?"
echo "lines: $(wc -l < "$W/log2.txt")"; tail -n 1000 "$W/log2.txt" > "$OUT/log-sandbox.txt"

kill "$CAFF" 2>/dev/null
defaults delete com.apple.CrashReporter DialogType 2>/dev/null
rm -rf "$W"
echo
echo "=== END after ${SECONDS} s"
exit 0
