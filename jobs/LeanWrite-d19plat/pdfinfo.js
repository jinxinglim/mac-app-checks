// Prints the page count, the first words of page 1, and for each further argument the pages whose text contains it (PDFKit).
ObjC.import('Foundation');
try { ObjC.import('PDFKit'); } catch (e) { ObjC.import('Quartz'); }
function run(argv) {
  var d = $.PDFDocument.alloc.initWithURL($.NSURL.fileURLWithPath(argv[0]));
  if (!d || (d.isNil && d.isNil())) { return 'could not open'; }
  var n = d.pageCount, texts = [];
  for (var i = 0; i < n; i++) { texts.push((ObjC.unwrap(d.pageAtIndex(i).string) || '').replace(/\s+/g, ' ')); }
  var out = 'pages: ' + n + '\npage 1: ' + texts[0].slice(0, 200);
  for (var k = 1; k < argv.length; k++) {
    var hits = [];
    for (var j = 0; j < n; j++) { if (texts[j].toLowerCase().indexOf(argv[k].toLowerCase()) >= 0) { hits.push(j + 1); } }
    out += '\nphrase "' + argv[k] + '": pages ' + JSON.stringify(hits);
  }
  return out;
}
