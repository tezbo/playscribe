# Copy lint (card tool-copy-lint, Ezra, 2 Dec 2026)
A small stdlib-only Python check that flags UI-string mistakes in Swift sources. Files: copy_lint.py, fixtures/Bad.swift (must produce 6 findings).

## Rules
- C1 Straight apostrophe in a UI string (don't, Couldn't). Use the curly one: ’.
- C2 Dot separator (middle dot or bullet) inside a UI string. Use words, a comma or a label and a button.
- C3 Date without a year ("22 Oct"), and date format templates with day and month but no year. Write "22 Oct 2026". Relative times are fine.
- C4 Promise words: soon, will, we’ll, coming soon. State facts only.
A "UI string" is a Swift string literal with at least two words, no URL, path, format-only or identifier shape. Test, UITest, Fixtures and Preview folders are skipped. Suppress one line with the comment `// copy-lint: ok` (use sparingly, say why).

## Run
python3 tools/copy-lint/copy_lint.py ios/Playscribe --baseline tools/copy-lint/baseline.txt
Exit 1 only for findings not in the baseline, so today's strings do not block anyone. Create the first baseline once, then shrink it as strings are fixed:
python3 tools/copy-lint/copy_lint.py ios/Playscribe --write-baseline tools/copy-lint/baseline.txt

## CI
Add one step to the existing Typography guard workflow (cloud runner, no Xcode needed):
- name: Copy lint
  run: python3 tools/copy-lint/copy_lint.py ios/Playscribe --baseline tools/copy-lint/baseline.txt

## Limits (be honest)
It reads literals, not rendered strings: interpolated strings, localized catalogs and strings built from parts are only partly checked. "will" is flagged anywhere in a UI string, so a legitimate use needs the suppress comment. It does not check tone or the honest-miss rules; that stays with review.

## Hand-off
I cannot push to the repo. A free engineer thread: copy this folder to tools/copy-lint/, run --write-baseline on main, add the workflow step, open the PR; Quinn signs.

## Added 7 Dec 2026 (bug-104)
- C5 Checked line with a clock time ("Checked 5 Dec, 12:23" or a HH:mm format). One format everywhere: relative under 24 h ("Checked 27 min ago"), otherwise a date with the year ("Checked 5 Dec 2026"). Fixture now gives 9 findings.
- C6 bare "No updates yet". Use "No PS5 updates found yet.".
