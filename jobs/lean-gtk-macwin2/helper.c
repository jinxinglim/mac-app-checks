/* Small helper for the steps in drive.py: lists windows, moves, clicks and drags the pointer, presses keys, sends text. */
#include <ApplicationServices/ApplicationServices.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

static void mouse(CGEventType type, double x, double y) {
  CGEventRef e = CGEventCreateMouseEvent(NULL, type, CGPointMake(x, y), kCGMouseButtonLeft);
  if (!e) return;
  if (type == kCGEventLeftMouseDown || type == kCGEventLeftMouseUp)
    CGEventSetIntegerValueField(e, kCGMouseEventClickState, 1);
  CGEventPost(kCGHIDEventTap, e);
  CFRelease(e);
  usleep(60000);
}

/* The pointer comes in small steps and rests a moment. */
static void approach(double x, double y) {
  for (int i = 4; i >= 0; i--) mouse(kCGEventMouseMoved, x - 2 * i, y - i);
  usleep(150000);
}

static void key(int code, bool down, bool repeat) {
  CGEventRef e = CGEventCreateKeyboardEvent(NULL, (CGKeyCode)code, down);
  if (!e) return;
  if (repeat) CGEventSetIntegerValueField(e, kCGKeyboardEventAutorepeat, 1);
  CGEventPost(kCGHIDEventTap, e);
  CFRelease(e);
}

static int number(CFDictionaryRef d, CFStringRef name) {
  int n = 0;
  CFNumberRef v = (CFNumberRef)CFDictionaryGetValue(d, name);
  if (v) CFNumberGetValue(v, kCFNumberIntType, &n);
  return n;
}

static void string(CFDictionaryRef d, CFStringRef name, char *to, int size) {
  to[0] = 0;
  CFStringRef v = (CFStringRef)CFDictionaryGetValue(d, name);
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

static int modes(int want_w, int want_h) {
  CGDirectDisplayID d = CGMainDisplayID();
  CFArrayRef list = CGDisplayCopyAllDisplayModes(d, NULL);
  int done = 1;
  if (!list) return 1;
  for (CFIndex i = 0; i < CFArrayGetCount(list); i++) {
    CGDisplayModeRef m = (CGDisplayModeRef)CFArrayGetValueAtIndex(list, i);
    int w = (int)CGDisplayModeGetWidth(m), h = (int)CGDisplayModeGetHeight(m);
    if (!want_w) {
      printf("%d %d pixels %d %d\n", w, h, (int)CGDisplayModeGetPixelWidth(m), (int)CGDisplayModeGetPixelHeight(m));
      done = 0;
    } else if (w == want_w && h == want_h) {
      done = (int)CGDisplaySetDisplayMode(d, m, NULL);
      sleep(1);
      break;
    }
  }
  CFRelease(list);
  return done;
}

/* One key event for every character, with the character as its text. */
static void type(const char *utf8) {
  CFStringRef s = CFStringCreateWithCString(NULL, utf8, kCFStringEncodingUTF8);
  if (!s) return;
  CFIndex n = CFStringGetLength(s);
  for (CFIndex i = 0; i < n;) {
    UniChar u[2];
    int k = 1;
    u[0] = CFStringGetCharacterAtIndex(s, i);
    if (u[0] >= 0xD800 && u[0] < 0xDC00 && i + 1 < n) { u[1] = CFStringGetCharacterAtIndex(s, i + 1); k = 2; }
    for (int down = 1; down >= 0; down--) {
      CGEventRef e = CGEventCreateKeyboardEvent(NULL, 0, down);
      CGEventKeyboardSetUnicodeString(e, k, u);
      CGEventPost(kCGHIDEventTap, e);
      CFRelease(e);
      usleep(20000);
    }
    i += k;
    usleep(40000);
  }
  CFRelease(s);
}

/* A key with modifiers: 1 command, 2 shift, 4 option, 8 control. */
static void combo(int code, int mods) {
  CGEventFlags f = (mods & 1 ? kCGEventFlagMaskCommand : 0) | (mods & 2 ? kCGEventFlagMaskShift : 0) |
                   (mods & 4 ? kCGEventFlagMaskAlternate : 0) | (mods & 8 ? kCGEventFlagMaskControl : 0);
  for (int down = 1; down >= 0; down--) {
    CGEventRef e = CGEventCreateKeyboardEvent(NULL, (CGKeyCode)code, down);
    CGEventSetFlags(e, f);
    CGEventPost(kCGHIDEventTap, e);
    CFRelease(e);
    usleep(50000);
  }
}

int main(int argc, char **argv) {
  const char *what = argc > 1 ? argv[1] : "";
  double n[8] = {0};
  for (int i = 2; i < argc && i < 10; i++) n[i - 2] = atof(argv[i]);
  if (!strcmp(what, "windows")) windows();
  else if (!strcmp(what, "display")) {
    CGRect r = CGDisplayBounds(CGMainDisplayID());
    CGDisplayModeRef m = CGDisplayCopyDisplayMode(CGMainDisplayID());
    printf("%.0f %.0f pixels %d %d\n", r.size.width, r.size.height,
           m ? (int)CGDisplayModeGetPixelWidth(m) : 0, m ? (int)CGDisplayModeGetPixelHeight(m) : 0);
  } else if (!strcmp(what, "modes")) return modes(0, 0);
  else if (!strcmp(what, "setmode")) {
    /* The mode lasts as long as this program, so it waits until it is stopped. */
    int r = modes((int)n[0], (int)n[1]);
    printf("setmode %d\n", r);
    fflush(stdout);
    if (r == 0) pause();
    return r;
  } else if (!strcmp(what, "move")) approach(n[0], n[1]);
  else if (!strcmp(what, "click")) { /* with the pauses of a hand */
    approach(n[0], n[1]);
    mouse(kCGEventLeftMouseDown, n[0], n[1]);
    usleep(80000);
    mouse(kCGEventLeftMouseUp, n[0], n[1]);
    usleep(60000);
  } else if (!strcmp(what, "drag")) {
    approach(n[0], n[1]);
    mouse(kCGEventLeftMouseDown, n[0], n[1]);
    usleep(100000);
    for (int i = 1; i <= 10; i++)
      mouse(kCGEventLeftMouseDragged, n[0] + (n[2] - n[0]) * i / 10, n[1] + (n[3] - n[1]) * i / 10);
    usleep(150000);
    mouse(kCGEventLeftMouseUp, n[2], n[3]);
    usleep(60000);
  } else if (!strcmp(what, "keys")) { /* keys <pause in ms> <code> <code> ... */
    for (int i = 3; i < argc; i++) {
      key(atoi(argv[i]), true, false);
      usleep(5000);
      key(atoi(argv[i]), false, false);
      usleep((useconds_t)(n[0] * 1000));
    }
  } else if (!strcmp(what, "hold")) { /* hold <code> <repeats> */
    key((int)n[0], true, false);
    usleep(400000);
    for (int i = 0; i < (int)n[1]; i++) { key((int)n[0], true, true); usleep(33000); }
    key((int)n[0], false, false);
    usleep(50000);
  } else if (!strcmp(what, "press")) { /* press x y ms: prints the milliseconds between the two events */
    approach(n[0], n[1]);
    CGEventRef d = CGEventCreateMouseEvent(NULL, kCGEventLeftMouseDown, CGPointMake(n[0], n[1]), kCGMouseButtonLeft);
    CGEventRef u = CGEventCreateMouseEvent(NULL, kCGEventLeftMouseUp, CGPointMake(n[0], n[1]), kCGMouseButtonLeft);
    CGEventSetIntegerValueField(d, kCGMouseEventClickState, 1);
    CGEventSetIntegerValueField(u, kCGMouseEventClickState, 1);
    struct timespec s, e;
    clock_gettime(CLOCK_MONOTONIC, &s);
    CGEventPost(kCGHIDEventTap, d);
    usleep((useconds_t)(n[2] * 1000));
    CGEventPost(kCGHIDEventTap, u);
    clock_gettime(CLOCK_MONOTONIC, &e);
    printf("%.0f\n", (e.tv_sec - s.tv_sec) * 1e3 + (e.tv_nsec - s.tv_nsec) / 1e6);
    CFRelease(d); CFRelease(u);
    usleep(100000);
  } else if (!strcmp(what, "text")) type(argc > 2 ? argv[2] : "");
  else if (!strcmp(what, "combo")) combo((int)n[0], (int)n[1]);
  else if (!strcmp(what, "carry")) { /* a slow drag, as of a file between two windows */
    approach(n[0], n[1]);
    mouse(kCGEventLeftMouseDown, n[0], n[1]);
    usleep(500000);
    for (int i = 1; i <= 40; i++) {
      mouse(kCGEventLeftMouseDragged, n[0] + (n[2] - n[0]) * i / 40, n[1] + (n[3] - n[1]) * i / 40);
      if (i < 4) usleep(100000);
    }
    for (int i = 0; i < 8; i++) mouse(kCGEventLeftMouseDragged, n[2] + i % 2, n[3]);
    usleep(900000);
    if (argc > 6) { system(argv[6]); }
    mouse(kCGEventLeftMouseUp, n[2], n[3]);
    usleep(100000);
  } else if (!strcmp(what, "wheel")) { /* wheel x y lines */
    approach(n[0], n[1]);
    CGEventRef e = CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitLine, 1, (int)n[2]);
    CGEventPost(kCGHIDEventTap, e);
    CFRelease(e);
    usleep(100000);
  } else return 2;
  return 0;
}
