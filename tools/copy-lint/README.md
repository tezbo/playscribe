# copy-lint

Ezra's check for UI strings in Swift sources. It runs in the Typography guard workflow.

| Rule | Flags | Write instead |
|---|---|---|
| C1 | Straight apostrophe in a UI string | ’ |
| C2 | A dot separator (· • ∙ ⋅) | Words, a comma or a label |
| C3 | A date without a year, or a date format with no `y` | 22 Oct 2026 |
| C4 | Promise words: soon, will, we’ll | State facts only |

- `tools/copy-lint/baseline.txt` holds the strings that existed when the check was added (15). They don't fail CI. A new or changed string does. To fix an old one, change the string and delete its line from the baseline.
- To suppress a single line, add `// copy-lint: ok` and give the reason in review.
- `fixtures/Bad.swift` must return 6 findings: `python3 tools/copy-lint/copy_lint.py tools/copy-lint/fixtures/Bad.swift`.
- Limitations: it reads string literals only, so interpolated and catalogue strings are checked only in part. It skips test, fixture and preview folders.
