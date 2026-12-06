Text("Couldn't check for new PS5 updates.")
Text("Live on PS5 · 13 GB")
Text("Latest update 22 Oct is PC only")
Text("More coming soon")
Text("We will tell you when it lands")
f.dateFormat = "d MMM"
Text("Checked 12 min ago.") // fine
Text("Couldn’t check for new PS5 updates.") // fine
Text("Latest update 22 Oct 2026 is PC only") // fine
Text("Couldn't ever") // copy-lint: ok
let u = "https://example.com/it's a page"
