/* slow X Y: move the pointer to X Y, press and release its button with the pauses of a hand. */
#include <ApplicationServices/ApplicationServices.h>
#include <stdlib.h>
#include <unistd.h>
static void send(CGEventType type, double x, double y) {
  CGEventRef e = CGEventCreateMouseEvent(NULL, type, CGPointMake(x, y), kCGMouseButtonLeft);
  if (type != kCGEventMouseMoved) CGEventSetIntegerValueField(e, kCGMouseEventClickState, 1);
  CGEventPost(kCGHIDEventTap, e); CFRelease(e);
}
int main(int argc, char **argv) {
  if (argc < 3) return 2;
  double x = atof(argv[1]), y = atof(argv[2]);
  for (int i = 5; i >= 0; i--) { send(kCGEventMouseMoved, x - 2 * i, y - i); usleep(40000); }
  usleep(200000); send(kCGEventLeftMouseDown, x, y); usleep(120000); send(kCGEventLeftMouseUp, x, y); usleep(100000);
  return 0;
}
