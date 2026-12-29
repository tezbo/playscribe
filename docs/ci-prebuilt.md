# One compile per ios/ tree (macOS runner time)

Precheck compiles both test schemes on every branch push. It now keeps the compiled products (`Build/Products`, a 43 MB tar)
as an artifact named `ios-build-<git tree hash of ios/>-<xcode hash>` for 2 days. The jobs that used to compile the same
code again look for that name first (`.github/actions/prebuilt`):

| Job | On a hit | On a miss |
| --- | --- | --- |
| iOS unit (`ios.yml`) | `xcodebuild test-without-building`; the UI-test compile step is skipped (Precheck built both schemes) | compiles as before |
| Screen diffs, after side | skips `build-for-testing`, then `test-without-building` as before; if nothing renders it compiles and renders again | compiles as before |
| Duo scenarios | installs the kept app, skips the build | builds as before |

The key is the content of `ios/`, so a hit means the same sources and the same Xcode. A PR job checks out the merge with main:
its tree equals the Precheck tree only while main's `ios/` has not moved since the branch was pushed; otherwise it is a miss and
costs nothing extra. Duo builds the dispatched branch head (or `app_ref`, since t-081), so it hits whenever Precheck ran on that head; the job log prints the app commit and ios/ tree it shot.
Precheck itself always compiles; it never reads the cache. The tests that run are the same tests.

Measured 24 Dec (run 51589148507): both schemes compile in 3 min 33 s; tar 5 s, upload 3 s, 43 MB (162 MB unpacked).
