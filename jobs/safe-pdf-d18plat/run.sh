#!/bin/bash
# SafePDF, published macOS build (disk image and zip): checksums, signature, install, version, main use,
# file names, a few unusual documents, first start of a downloaded copy, removal.
# Every check prints a line "=== ID what" and the exit codes of its commands; the script keeps
# going when a command fails. Inputs: $DL (published files), $OUT (collected), $JOBDIR (this folder).
export LC_ALL=en_US.UTF-8 LANG=en_US.UTF-8 PYTHONDONTWRITEBYTECODE=1
OUT="${OUT:-$PWD/out}"; DL="${DL:-$PWD}"; JOBDIR="${JOBDIR:-$(cd "$(dirname "$0")" && pwd)}"
mkdir -p "$OUT"
W=$(mktemp -d /tmp/pdfcheck.XXXXXX); W=$(cd "$W" && pwd -P)
T="$W/tools"; D="$W/docs"; mkdir -p "$T" "$D"
APPN=SafePDF; BUNDLE=SafePdf.app; EXE=SafePdf; BID=org.baif.safe-pdf; VERSION=0.1.0-poc.6
ZIPN=SafePDF-macos-arm64.zip; ZIPSHA=5baddae062d1409da08fb8704af16d779b84da52eee25627ddab7cb6353989a9
DMGN=SafePDF-macos-arm64.dmg; DMGSHA=d82f86724a6f9fc1740e956167a6d1be9d7aa8beab01ea5ba4494d7316ab086e
UZIPN=SafePDF-macos-arm64-unsigned.zip; UZIPSHA=ae458f5ee0a2429587e36a713f7535e33d00ff9dae63fff4b1b60f71ff0b6e3a
ZIP="$DL/$ZIPN"; DMG="$DL/$DMGN"
APP="/Applications/$BUNDLE"; BIN="$APP/Contents/MacOS/$EXE"
WORKERPAT="$BUNDLE/Contents/Helpers/worker"
N=0; P=""; LPID=""; OPID=""; SAVED=""; READY=0

# ---------------------------------------------------------------- helper files
cat > "$T/helper.c" <<'EOF_C'
/* Lists on-screen windows, prints the display size, clicks at a point, presses keys, types text. */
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
static void keypress(int code, CGEventFlags flags) {
  CGEventRef d = CGEventCreateKeyboardEvent(NULL, (CGKeyCode)code, true);
  CGEventRef u = CGEventCreateKeyboardEvent(NULL, (CGKeyCode)code, false);
  if (d && u) {
    CGEventSetFlags(d, flags); CGEventSetFlags(u, flags);
    CGEventPost(kCGHIDEventTap, d); usleep(20000); CGEventPost(kCGHIDEventTap, u);
  }
  if (d) CFRelease(d);
  if (u) CFRelease(u);
  usleep(80000);
}
static void typetext(const char *s) {
  CFStringRef str = CFStringCreateWithCString(NULL, s, kCFStringEncodingUTF8);
  if (!str) return;
  for (CFIndex i = 0; i < CFStringGetLength(str); i++) {
    UniChar c = CFStringGetCharacterAtIndex(str, i);
    CGEventRef d = CGEventCreateKeyboardEvent(NULL, 0, true), u = CGEventCreateKeyboardEvent(NULL, 0, false);
    if (d && u) {
      CGEventKeyboardSetUnicodeString(d, 1, &c); CGEventKeyboardSetUnicodeString(u, 1, &c);
      CGEventPost(kCGHIDEventTap, d); usleep(15000); CGEventPost(kCGHIDEventTap, u); usleep(25000);
    }
    if (d) CFRelease(d);
    if (u) CFRelease(u);
  }
  CFRelease(str);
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
  } else if (!strcmp(what, "key")) {
    CGEventFlags f = 0;
    const char *m = argc > 3 ? argv[3] : "";
    if (strstr(m, "cmd")) f |= kCGEventFlagMaskCommand;
    if (strstr(m, "shift")) f |= kCGEventFlagMaskShift;
    if (strstr(m, "opt")) f |= kCGEventFlagMaskAlternate;
    if (strstr(m, "ctrl")) f |= kCGEventFlagMaskControl;
    keypress(argc > 2 ? atoi(argv[2]) : 0, f);
  } else if (!strcmp(what, "type")) {
    if (argc > 2) typetext(argv[2]);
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
  set keyMode to item 2 of argv
  set keyValue to item 3 of argv
  set modText to ""
  if (count of argv) > 3 then set modText to item 4 of argv
  set modList to {}
  if modText contains "cmd" then set end of modList to command down
  if modText contains "shift" then set end of modList to shift down
  if modText contains "opt" then set end of modList to option down
  if modText contains "ctrl" then set end of modList to control down
  tell application "System Events"
    set p to first process whose unix id is pid
    if frontmost of p is false then
      set frontmost of p to true
      delay 0.3
    end if
    if keyMode is "code" then
      if modList is {} then
        key code (keyValue as integer)
      else
        key code (keyValue as integer) using modList
      end if
    else
      if modList is {} then
        keystroke keyValue
      else
        keystroke keyValue using modList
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
PAGE1 = ['PDF viewer test document', 'The quick brown fox jumps over the lazy dog.',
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

img = b'q 400 0 0 400 100 150 cm /Im1 Do Q'
d, cat = simple(img, resources=b'<< /XObject << /Im1 6 0 R >> >>')
d.add(stream(deflate(repeat(b'\x00', 1 << 20)), b'/Type /XObject /Subtype /Image /Width 20000 /Height 20000 '
             b'/ColorSpace /DeviceGray /BitsPerComponent 8 /Filter /FlateDecode'))
made.append(write('odd', 'image-400mpx.pdf', d.build(cat)))

made.append(write('odd', 'enc-user-pw.pdf', encrypted('secret', 'owner', 'Encrypted, user password secret')))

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
appids() { pgrep -x $EXE | tr '\n' ' '; }
workers() { pgrep -f "$WORKERPAT" | tr '\n' ' '; }
procinfo() { local p; for p in "$@"; do ps -o pid=,ppid=,etime=,command= -p "$p" 2>/dev/null | cut -c1-240 | sed 's/^/  /'; done; }
shot() { N=$((N+1)); local f; f=$(printf '%03d-%s.png' "$N" "$1"); sleep "${2:-0.4}"; screencapture -x "$OUT/$f"; echo "picture $f exit=$?"; }
osa_out() { [ -s "$W/osa.txt" ] && sed 's/^/  /' "$W/osa.txt" | head -5; [ "$1" -eq 0 ] || echo "  exit=$1"; }
front() { lim 8 osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $1) to true" >/dev/null 2>&1; sleep 0.3; }
menu() { echo "menu: $2 > $3"; lim 12 osascript "$T/menu.applescript" "$1" "$2" "$3" > "$W/osa.txt" 2>&1; osa_out $?; sleep "${4:-0.9}"; }
kc_of() { case "$1" in a) echo 0;; c) echo 8;; g) echo 5;; v) echo 9;; w) echo 13;; =) echo 24;; *) echo "";; esac; }
keycode() { echo "key: code $2 ${3:-}"; lim 10 osascript "$T/key.applescript" "$1" code "$2" "${3:-}" > "$W/osa.txt" 2>&1; local c=$?; osa_out $c
  if [ $c -ne 0 ]; then front "$1"; "$T/helper" key "$2" "${3:-}"; echo "  (sent as a CGEvent: exit=$?)"; fi; sleep 0.5; }
keych() { echo "key: $2 with $3"; lim 10 osascript "$T/key.applescript" "$1" text "$2" "$3" > "$W/osa.txt" 2>&1; local c=$?; osa_out $c
  if [ $c -ne 0 ]; then local k; k=$(kc_of "$2"); if [ -n "$k" ]; then front "$1"; "$T/helper" key "$k" "$3"; echo "  (sent as a CGEvent: exit=$?)"; fi; fi; sleep 0.6; }
focused() { lim 8 osascript -e "tell application \"System Events\" to tell (first process whose unix id is $1) to get role of (value of attribute \"AXFocusedUIElement\")" 2>/dev/null; }
infield() { local r; r=$(focused "$1"); case "$r" in AXTextField|AXTextArea|AXComboBox|AXSearchField) return 0;; "") echo "focused element: not readable"; return 0;; esac; echo "focused element: $r; text not entered"; return 1; }
typ() { echo "type: $2"; infield "$1" || return 1; lim 15 osascript "$T/key.applescript" "$1" text "$2" "" > "$W/osa.txt" 2>&1; local c=$?; osa_out $c
  if [ $c -ne 0 ]; then front "$1"; "$T/helper" type "$2"; echo "  (typed as CGEvents: exit=$?)"; fi; sleep 0.4; }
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
  if [ -n "$p" ]; then echo "(stopping $EXE processes left from the step before: $p)"; pkill -x $EXE; sleep 1; pkill -9 -x $EXE; sleep 0.3; fi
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
  if [ -n "$1" ]; then echo "\$ $EXE \"$(basename "$1")\""; "$BIN" "$1" > "$W/o.txt" 2> "$W/e.txt" &
  else echo "\$ $EXE"; "$BIN" > "$W/o.txt" 2> "$W/e.txt" & fi
  LPID=$!; echo "pid $LPID"
  wait_win "$LPID" "${2:-20}" "$t0" || return 1
  wait_ready "$LPID" "${2:-20}"
}
launch_open() { # launch_open [FILE] [SECONDS]: new instance through open -a; sets P
  stop_all; READY=0
  local t0 i; t0=$(now)
  if [ -n "${1:-}" ]; then echo "\$ open -a $BUNDLE \"$(basename "$1")\""; lim 20 open -a "$APP" "$1"
  else echo "\$ open -a $BUNDLE"; lim 20 open -a "$APP"; fi
  echo "exit=$?"
  P=""; for i in $(seq 1 60); do P=$(pgrep -o -x $EXE); [ -n "$P" ] && break; sleep 0.25; done
  echo "pid ${P:-none}"; [ -n "$P" ] || return 1
  wait_win "$P" "${2:-20}" "$t0" || return 1
  wait_ready "$P" "${2:-20}"
}
open_in() { # open_in FILE [SECONDS]: opens FILE with open -a while the app runs; sets OPID
  local before p; before=" $(appids)"
  echo "\$ open -a $BUNDLE \"$(basename "$1")\""; lim 20 open -a "$APP" "$1"; echo "exit=$?"
  sleep 1; OPID=""
  for p in $(appids); do case "$before" in *" $p "*) ;; *) OPID=$p ;; esac; done
  if [ -n "$OPID" ]; then echo "a new instance: $OPID"; else OPID=$(pgrep -o -x $EXE); echo "the running instance: ${OPID:-none}"; fi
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
    lim 12 osascript "$T/menu.applescript" "$pid" app "Quit" > "$W/osa.txt" 2>&1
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
  echo "helper processes after quit: ${wk:-none}; other $EXE processes: ${rest:-none}"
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

# ---------------------------------------------------------------- checks
caffeinate -dims -t 1500 >/dev/null 2>&1 & CAFF=$!
defaults write com.apple.CrashReporter DialogType -string none 2>/dev/null

copy_test() { # copy_test PID LABEL: Select All on Page and Copy through the menus
  local pid=$1
  printf 'clipboard-before-copy' | pbcopy
  menu "$pid" Edit "Select All on Page"; shot "$2-select-all" 0.2
  menu "$pid" Edit "Copy"; shot "$2-copied" 0.2
  pbpaste > "$W/clip.txt"; echo "clipboard after the menu items:"; head -c 600 "$W/clip.txt" | sed 's/^/  /'; echo
  python3 "$T/clipcheck.py" "$W/clip.txt" "$D/expected-page1.txt"
}
close_window() { lim 10 osascript -e "tell application \"System Events\" to tell (first process whose unix id is $1) to click (first button of window \"$2\" whose subrole is \"AXCloseButton\")" > "$W/osa.txt" 2>&1; echo "close window $2: exit=$?"; sleep 0.8; }
mountdmg() { # mountdmg DMG MOUNTPOINT
  mkdir -p "$2"; echo "\$ hdiutil attach -nobrowse -readonly -noautoopen -mountpoint $2 $(basename "$1")"
  lim 120 hdiutil attach -nobrowse -readonly -noautoopen -mountpoint "$2" "$1" > "$W/run.out" 2>&1; local c=$?; sed 's/^/  /' "$W/run.out" | head -20; echo "exit=$c"; }

step M00 "system, tools and test documents"
echo "app under test: $APPN ($BUNDLE, $BID), expected version $VERSION"
run sw_vers
run uname -m
runl 90 clang -O1 -Wall -Wno-deprecated-declarations -framework ApplicationServices -o "$T/helper" "$T/helper.c"
run "$T/helper" display
run spctl --status
echo "gpg: $(command -v gpg || echo not installed)"
RUNMAX=60 runl 240 python3 "$T/gen.py" "$D"
shot desktop

step M01 "published files and checksums"
run ls -l "$DL"
for f in "$DL"/*; do run shasum -a 256 "$f"; done
run cat "$DL/SHA256SUMS"
echo "\$ (in the download folder) shasum -a 256 --ignore-missing -c SHA256SUMS"
( cd "$DL" && shasum -a 256 --ignore-missing -c SHA256SUMS > "$W/run.out" 2>&1; c=$?; sed 's/^/  /' "$W/run.out"; echo "exit=$c" )
for pair in "$ZIPSHA  $ZIPN" "$DMGSHA  $DMGN" "$UZIPSHA  $UZIPN"; do
  echo "\$ shasum -a 256 -c (the value in release.json and on the page): ${pair#*  }"
  ( cd "$DL" && echo "$pair" | shasum -a 256 -c - > "$W/run.out" 2>&1; c=$?; sed 's/^/  /' "$W/run.out"; echo "exit=$c" )
done
if command -v gpg >/dev/null && [ -f "$DL/SHA256SUMS.asc" ]; then
  mkdir -p "$W/gnupg"; chmod 700 "$W/gnupg"
  echo "\$ gpg --verify SHA256SUMS.asc SHA256SUMS (empty keyring)"
  GNUPGHOME="$W/gnupg" lim 30 gpg --batch --status-fd 1 --verify "$DL/SHA256SUMS.asc" "$DL/SHA256SUMS" 2>&1 | sed 's/^/  /'
fi

step M02 "disk image: signature, notarization, contents; the app copied to /Applications from it"
RUNMAX=30 runl 60 hdiutil imageinfo "$DMG"
runl 60 codesign -dvv "$DMG"
runl 60 spctl -a -vvv -t open --context context:primary-signature "$DMG"
runl 60 xcrun stapler validate "$DMG"
MNT="$W/mnt"; mountdmg "$DMG" "$MNT"
run ls -la "$MNT"
for x in "$MNT"/* "$MNT"/.[!.]*; do [ -e "$x" ] || [ -L "$x" ] || continue; echo "  item: $(basename "$x")$( [ -L "$x" ] && echo " -> $(readlink "$x")")"; done
DA="$MNT/$BUNDLE"
runl 90 codesign --verify --deep --strict --verbose=2 "$DA"
runl 30 codesign -dvv "$DA"
runl 60 spctl -a -vvv -t exec "$DA"
runl 60 xcrun stapler validate "$DA"
run plutil -p "$DA/Contents/Info.plist"
run rm -r -f "${APP:?}"
runl 60 ditto "$DA" "$APP"
runl 60 hdiutil detach "$MNT"
runl 60 codesign --verify --strict "$APP"
run ls -la "$APP/Contents" "$APP/Contents/MacOS" "$APP/Contents/Helpers" "$APP/Contents/Resources"

step M03 "zip archives: signature, notarization, contents"
runl 60 ditto -x -k "$ZIP" "$W/zip"
A="$W/zip/$BUNDLE"
run ls -la "$W/zip"
runl 90 codesign --verify --deep --strict --verbose=2 "$A"
runl 60 spctl -a -vvv -t exec "$A"
runl 60 xcrun stapler validate "$A"
echo "\$ diff -rq (app from the disk image) (app from the zip)"; diff -rq "$APP" "$A" > "$W/run.out" 2>&1; c=$?; sed 's/^/  /' "$W/run.out" | head; echo "exit=$c"
runl 60 ditto -x -k "$DL/$UZIPN" "$W/uzip"
run ls -la "$W/uzip"
runl 30 codesign -dvv "$W/uzip/$BUNDLE"
run plutil -p "$W/uzip/$BUNDLE/Contents/Info.plist"
run lipo -archs "$APP/Contents/MacOS/$EXE"
run lipo -archs "$APP/Contents/Helpers/worker"
run vtool -show-build "$APP/Contents/MacOS/$EXE"

step M04 "version shown by Finder, by the bundle and by the About window (two fresh starts)"
run defaults read "$APP/Contents/Info" CFBundleShortVersionString
run defaults read "$APP/Contents/Info" CFBundleVersion
run defaults read "$APP/Contents/Info" CFBundleName
run defaults read "$APP/Contents/Info" NSHumanReadableCopyright
runl 30 osascript -e "tell application \"Finder\" to get version of (POSIX file \"$APP\" as alias)"
runl 30 osascript -e "tell application \"Finder\" to get displayed name of (POSIX file \"$APP\" as alias)"
runl 30 osascript -e "tell application \"Finder\" to open information window of (POSIX file \"$APP\" as alias)" -e "tell application \"Finder\" to activate"
sleep 2; shot finder-get-info 0
runl 20 osascript -e 'tell application "Finder" to close every information window'
run mdls -name kMDItemVersion -name kMDItemDisplayName -name kMDItemCFBundleIdentifier "$APP"
for i in 1 2; do
  echo "-- start $i"
  if launch_open "$D/sample.pdf" 20; then
    sleep 1.5; menu "$P" app "About" 1.5; AXMAX=40 ax "$P" brief; shot "about-$i" 0
  fi
  quit_app "$P"
done

step M05 "open a document named on the command line: menus, pages, zoom, rotate, find, select and copy"
start_direct "$D/sample.pdf" 20; P=$LPID
if alive "$P"; then
  sleep 2; front "$P"; shot sample-open 0
  AXMAX=40 ax "$P" menus 30
  AXMAX=60 ax "$P" brief
  said 4
  menu "$P" Go "Next page"; menu "$P" Go "Next page"; ax "$P" page; shot page-3 0
  menu "$P" Go "Last page"; ax "$P" page; shot last-page 0
  menu "$P" Go "Go to page"; typ "$P" 7 && keycode "$P" 36; sleep 1; ax "$P" page; shot go-to-page-7 0
  menu "$P" Go "First page"
  menu "$P" View "Zoom in"; menu "$P" View "Zoom in"; ax "$P" page; shot zoom-in-twice 0
  menu "$P" View "Fit page"; menu "$P" View "Rotate right"; shot rotate-right 0
  menu "$P" View "Rotate left"; menu "$P" View "Fit page"; ax "$P" page
  menu "$P" Edit "Find"; typ "$P" zebrafish && keycode "$P" 36; sleep 1.2; ax "$P" page; shot find-zebrafish 0
  keycode "$P" 53
  menu "$P" Go "First page"; click_page "$P"; copy_test "$P" page1
else echo "no running instance"; fi

step M06 "highlight, Save As, quit with an unsaved highlight, open the saved file again"
SAVED=""
if alive "$P"; then
  front "$P"; click_page "$P"
  menu "$P" Edit "Select All on Page"; menu "$P" Edit "Highlight selection"; shot highlight 0.3
  menu "$P" File "Save As" 2; AXMAX=40 ax "$P" sheet; shot save-panel 0
  keych "$P" g cmd,shift; sleep 1.2; pastetext "$P" "$D"; sleep 0.5; keycode "$P" 36; sleep 1.2; shot save-panel-folder 0
  keycode "$P" 36; sleep 3; AXMAX=40 ax "$P" sheet; shot after-save 0; ax "$P" page
  run ls -l "$D"
  SAVED=$(ls -t "$D"/*.pdf 2>/dev/null | head -1)
  echo "newest document in the folder: $(basename "$SAVED")"
  if [ -n "$SAVED" ] && [ "$SAVED" != "$D/sample.pdf" ]; then python3 "$T/savecheck.py" "$D/sample.pdf" "$SAVED" 2>&1 | sed 's/^/  /'; else SAVED=""; fi
  front "$P"; click_page "$P"; menu "$P" Edit "Select All on Page"; menu "$P" Edit "Highlight selection"; shot second-highlight 0.3
  menu "$P" app "Quit" 1.5; AXMAX=40 ax "$P" sheet; shot quit-question 0
  button "$P" "Don"
  for i in $(seq 1 24); do alive "$P" || break; sleep 0.25; done
  echo -n "after the answer: "; ended "$P"; echo "helper processes: $(workers)"
fi
quit_app "$P"
if [ -n "$SAVED" ] && [ -f "$SAVED" ]; then
  echo "-- the saved file, opened again"
  if launch_open "$SAVED" 20; then sleep 2.5; shot saved-file-reopened 0; ax "$P" page; fi
  quit_app "$P"
fi

step M07 "start without a file and open a document from the open dialog"
if launch_open "" 20; then
  sleep 1.5; shot start-without-file 0; AXMAX=30 ax "$P" brief
  keych "$P" g cmd,shift; sleep 1.2; pastetext "$P" "$D/sample.pdf"; sleep 0.8; shot open-dialog-path 0
  keycode "$P" 36; sleep 1.5; keycode "$P" 36; wait_ready "$P" 20; sleep 2
  shot opened-from-dialog 0; ax "$P" page
fi
quit_app "$P"

step M08 "a file whose name begins with a dash, named on the command line (two fresh starts)"
run ls -la "$D/names"
for i in 1 2; do
  echo "-- start $i: in its folder, $EXE -dash-start.pdf"
  stop_all; t0=$(now)
  ( cd "$D/names" && exec "$BIN" -dash-start.pdf > "$W/o.txt" 2> "$W/e.txt" ) & LPID=$!
  if wait_win "$LPID" 20 "$t0"; then wait_ready "$LPID" 20; sleep 2; echo "windows:"; winlist "$LPID"; AXMAX=40 ax "$LPID" brief; shot "name-dash-$i" 0; fi
  said 3; quit_app "$LPID"
done
echo "-- in its folder, $EXE -- -dash-start.pdf"
stop_all; t0=$(now)
( cd "$D/names" && exec "$BIN" -- -dash-start.pdf > "$W/o.txt" 2> "$W/e.txt" ) & LPID=$!
if wait_win "$LPID" 20 "$t0"; then wait_ready "$LPID" 20; sleep 2; echo "windows:"; winlist "$LPID"; AXMAX=40 ax "$LPID" brief; shot name-dash-separator 0; fi
said 3; quit_app "$LPID"
echo "-- with its full path: $EXE /.../names/-dash-start.pdf"
start_direct "$D/names/-dash-start.pdf" 20
if alive "$LPID"; then sleep 2; echo "windows:"; winlist "$LPID"; AXMAX=30 ax "$LPID" brief; shot name-dash-full-path 0; fi
quit_app "$LPID"
echo "-- through open -a"
if launch_open "$D/names/-dash-start.pdf" 20; then sleep 2; echo "windows:"; winlist "$P"; AXMAX=30 ax "$P" brief; shot name-dash-open 0; fi
quit_app "$P"

step M09 "a page with a 20000 x 20000 pixel image (two fresh starts)"
for i in 1 2; do
  start_direct "$D/odd/image-400mpx.pdf" 30; P=$LPID
  sleep 5
  if alive "$P"; then front "$P"; echo "windows:"; winlist "$P"; AXMAX=80 ax "$P" brief; shot "image-400mpx-$i" 0; fi
  said 4; quit_app "$P"
done

step M10 "a document whose second page has a MediaBox of 1e26 points (two fresh starts)"
for i in 1 2; do
  start_direct "$D/odd/boxes-odd.pdf" 20; P=$LPID
  if alive "$P"; then
    sleep 2; ax "$P" page; shot "boxes-odd-page1-$i" 0
    menu "$P" Go "Next page"; sleep 6
    echo "windows:"; winlist "$P"; AXMAX=80 ax "$P" brief; shot "boxes-odd-page2-$i" 0
  fi
  said 4; quit_app "$P"
done

step M11 "documents with damaged structure"
for f in xref-prev-cycle.pdf kids-cycle.pdf empty.pdf plain-text.pdf cut-half.pdf enc-user-pw.pdf; do
  echo "-- $f"
  start_direct "$D/odd/$f" 20; P=$LPID
  if [ "$READY" = 1 ]; then sleep 2.5; elif alive "$P"; then sleep 6; wait_ready "$P" 5; fi
  if alive "$P"; then front "$P"; echo "windows:"; winlist "$P"; AXMAX=50 ax "$P" brief; shot "odd-${f%.pdf}" 0; dismiss "$P"; else echo -n "process: "; ended "$P"; fi
  said 3; quit_app "$P"
done

step M12 "first start of a copy taken from a downloaded disk image (quarantine mark)"
stop_all
Q="$HOME/Downloads/pdfcheck-first"; rm -r -f "${Q:?}"; mkdir -p "$Q"; cp "$DMG" "$Q/"; QD="$Q/$DMGN"
run xattr -w com.apple.quarantine "0081;$(printf '%x' "$(date +%s)");Safari;" "$QD"
QM="$W/qmnt"; mountdmg "$QD" "$QM"
run xattr -l "$QM/$BUNDLE"
runl 60 ditto "$QM/$BUNDLE" "$Q/$BUNDLE"
runl 60 hdiutil detach "$QM"
if ! xattr -p com.apple.quarantine "$Q/$BUNDLE" >/dev/null 2>&1; then echo "(the copy has no quarantine mark; adding one)"; xattr -w com.apple.quarantine "0081;$(printf '%x' "$(date +%s)");Safari;" "$Q/$BUNDLE"; fi
run xattr -l "$Q/$BUNDLE"
runl 60 spctl -a -vvv -t exec "$Q/$BUNDLE"
t0=$(now); echo "\$ open $BUNDLE (the copy), in the background"
( lim 90 open "$Q/$BUNDLE" > "$W/open-out" 2>&1; echo "$?" > "$W/open-exit" ) & OPENJOB=$!
G=""; for i in $(seq 1 60); do G=$(pgrep -x CoreServicesUIAgent | head -1); if [ -n "$G" ] && [ -n "$(anywin "$G")" ]; then break; fi; G=""; P=$(pgrep -o -x "$EXE"); [ -n "$P" ] && [ -n "$(geom "$P")" ] && break; sleep 0.25; done
if [ -n "$G" ]; then
  echo "after $(since "$t0") s: a window of CoreServicesUIAgent (pid $G)"; winlist "$G"; shot first-start-question 0.3; AXMAX=20 ax "$G" brief
  button CoreServicesUIAgent "Open"
else echo "after $(since "$t0") s: no CoreServicesUIAgent window"; fi
P=""; for i in $(seq 1 120); do P=$(pgrep -o -x "$EXE"); [ -n "$P" ] && [ -n "$(geom "$P")" ] && break; sleep 0.25; done
echo "$EXE pid: ${P:-none}, window after $(since "$t0") s: $(geom "$P")"
if [ -n "$P" ] && alive "$P"; then
  wait_ready "$P" 20; sleep 1.5; shot first-start-window 0; procinfo "$P"
  keych "$P" g cmd,shift; sleep 1.2; pastetext "$P" "$D/sample.pdf"; keycode "$P" 36; sleep 1.5; keycode "$P" 36
  wait_ready "$P" 20; sleep 2.5; shot first-start-document 0; ax "$P" page
fi
quit_app "$P"
wait "$OPENJOB" 2>/dev/null; echo "open: exit=$(cat "$W/open-exit" 2>/dev/null) after $(since "$t0") s"

step M13 "remove the app and list what stays behind"
stop_all
run rm -r -f "${APP:?}" "${Q:?}"
run ls -d "$APP"
echo "\$ find ~/Library -maxdepth 3 -iname '*safe-pdf*' -o -iname '*safepdf*' -o -iname '*leanpdf*'"
lim 60 find "$HOME/Library" -maxdepth 3 \( -iname '*safe-pdf*' -o -iname '*safepdf*' -o -iname '*leanpdf*' -o -iname '*lean-pdf*' \) 2>/dev/null | sed 's/^/  /'
run defaults read "$BID"

step M14 "diagnostic reports and the system log of the app"
mkdir -p "$OUT/reports"
echo "\$ ls ~/Library/Logs/DiagnosticReports /Library/Logs/DiagnosticReports | grep -i -E '$EXE|worker'"
ls -la "$HOME/Library/Logs/DiagnosticReports" /Library/Logs/DiagnosticReports 2>/dev/null | grep -i -E "$EXE|worker" | sed 's/^/  /'
cp "$HOME/Library/Logs/DiagnosticReports/"*"$EXE"* "$OUT/reports/" 2>/dev/null
mins=$(( SECONDS / 60 + 3 ))
echo "\$ log show --last ${mins}m --predicate 'process == \"$EXE\"'"
lim 60 log show --last "${mins}m" --style compact --predicate "process == \"$EXE\"" > "$W/log.txt" 2>&1; echo "exit=$?"
echo "lines: $(wc -l < "$W/log.txt")"; tail -n 3000 "$W/log.txt" > "$OUT/log-app.txt"

kill "$CAFF" 2>/dev/null
defaults delete com.apple.CrashReporter DialogType 2>/dev/null
rm -r -f "${W:?}"
echo
echo "=== END after ${SECONDS} s"
exit 0
