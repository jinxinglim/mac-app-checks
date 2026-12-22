#!/bin/bash
# The store page's Mac steps for leanzip, followed literally: open the disk image, drag the folder, run the command shown on the page.
mkdir -p "$OUT"
{
sw_vers; D=$(ls "$DL"/*.dmg | head -1); shasum -a 256 "$D"
for pass in 1 2; do
echo "=== pass $pass"
T=$(mktemp -d "$HOME/leanzip-test.XXXX"); mkdir -p "$T/My Folder"
hdiutil attach -nobrowse "$D" | tail -1; V=$(ls -d /Volumes/*eanzip* | head -1); echo "volume: $V"; ls -la "$V"; ls "$V"/leanzip | head
for how in "folder"; do cp -R "$V/leanzip" "$T/My Folder/"; done
head -c 3000000 /dev/zero | tr '\0' 'a' > "$T/bigfile.txt"
echo "--- as on the page, from the folder with the file"
/bin/zsh -lic "cd '$T'; leanzip bigfile.txt" </dev/null 2>&1; echo "exit=$?"
echo "--- as on the page, from inside the dragged folder"
/bin/zsh -lic "cd '$T/My Folder/leanzip'; leanzip -h" </dev/null 2>&1 | head -4; echo "exit=${PIPESTATUS[0]}"
P=$(find "$T/My Folder/leanzip" -type f -name leanzip -perm +111 | head -1); echo "program: ${P#$T/}"
echo "--- with the program's full path"
/bin/zsh -lic "cd '$T'; '$P' bigfile.txt && ls -l bigfile.txt.gz && mv bigfile.txt orig.txt && '$P' -d bigfile.txt.gz && cmp bigfile.txt orig.txt && echo same" </dev/null 2>&1; echo "exit=$?"
hdiutil detach "$V" | tail -1; rm -rf "$T"
done
echo "=== END"
} 2>&1 | tee "$OUT/mac.txt"
