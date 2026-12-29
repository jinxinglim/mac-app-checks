/* Small helper for the steps in drive.py: lists windows and display modes, moves and clicks the pointer, presses keys. */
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
  } else return 2;
  return 0;
}
