// Prints the page count and the first words of page 1 of a PDF (PDFKit).
ObjC.import('Foundation');
try { ObjC.import('PDFKit'); } catch (e) { ObjC.import('Quartz'); }
function run(argv) {
  var d = $.PDFDocument.alloc.initWithURL($.NSURL.fileURLWithPath(argv[0]));
  if (!d || (d.isNil && d.isNil())) { return 'could not open'; }
  var p1 = ObjC.unwrap(d.pageAtIndex(0).string) || '';
  return 'pages: ' + d.pageCount + '\npage 1: ' + p1.replace(/\s+/g, ' ').slice(0, 160);
}
