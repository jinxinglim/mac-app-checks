leanzip
=======

A command-line program that compresses and decompresses one file in the gzip (RFC 1952),
zlib (RFC 1950) or raw DEFLATE (RFC 1951) format. It is built from lean-zip, a DEFLATE
implementation written in Lean 4 whose guarantees are machine-checked.

    leanzip mybigfile.dat          writes mybigfile.dat.gz
    leanzip -d mybigfile.dat.gz    writes mybigfile.dat

Both keep the input file, and replace an existing file only with -f. With all options:

    leanzip [-f] [--level 0..10] <file>...
    leanzip -d [-f] [--max-size BYTES] <file>.gz...
    leanzip compress   [--format gzip|zlib|raw] [--level 0..10] <input> <output>
    leanzip decompress [--max-size BYTES] <input> <output>
    leanzip --self-test
    leanzip --version

Defaults: gzip, level 6, and a limit of 1 GiB (1073741824 bytes) on the decompressed size.
To decompress more than that, give a larger --max-size. `decompress` and `-d` recognize the
format from the first bytes of the file. `compress` and `decompress` replace the output file
without asking. Files are read and written whole: the program needs memory
for the input and the output together.

It is a terminal program and has no window. On Windows run it from PowerShell or the Command
Prompt; on macOS from Terminal.

First run
---------
macOS: the copy on VeriApps is signed and notarized by Apple and starts without a warning. A
copy you built yourself is not; if macOS refuses to open it, run once
    xattr -d com.apple.quarantine leanzip
Windows: the program has no Windows signature, so Windows may warn the first time. Choose "More
info", then "Run anyway", or right-click the file, Properties, Unblock.

What is proved, and what is trusted
-----------------------------------
The specifications (in plain English: specs.csv in the source repository) are about the
library functions this program calls. verification.json in this folder is the record of the
proof check made during this build: the Lean kernel checked every proof, and the proofs use
only Lean's three standard axioms. Trusted, not proved: the Lean compiler and runtime, twelve
small C primitives, and this program's own argument and file handling.

Platforms: Windows x86-64, macOS 14 or later on Apple silicon, Linux x86-64.

Source and license: https://github.com/Beneficial-AI-Foundation/lean-zip (Apache 2.0).
The licenses of the code linked into the program are in the licenses folder.
