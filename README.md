# mac-app-checks

Test scripts for published macOS builds, run on GitHub's macOS runners. Each job downloads a release from its public
release folder, checks its SHA-256 and runs `jobs/<job>/run.sh`. Nothing here is part of the apps themselves.
