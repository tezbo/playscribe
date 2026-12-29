# TestFlight feedback

`testflight-feedback.yml` checks App Store Connect every 5 minutes and opens one issue per new feedback item. This repository is
public, so the issue says only the kind (screenshot or crash), the build and the item's id. It never holds the tester's comment,
device, iOS version, language, time sent or screenshots.

## Read an item

1. Make a key pair. Keep the private key out of the repository.

   ```sh
   openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:3072 -out /tmp/fb.pem
   openssl pkey -in /tmp/fb.pem -pubout -out /tmp/fb.pub
   ```
2. Run the workflow with the id and kind from the issue.

   ```sh
   gh api repos/tezbo/playscribe/actions/workflows/testflight-feedback.yml/dispatches -X POST -f ref=main \
     -f 'inputs[feedback_id]=<id>' -f 'inputs[feedback_kind]=screenshot' -f "inputs[feedback_pubkey]=$(cat /tmp/fb.pub)"
   ```
3. Download the run's `feedback-encrypted` artifact, unzip it into an empty folder and open it. It is deleted after one day.

   ```sh
   python3 ios/tools/asc_feedback_item.py open /tmp/fb.pem <folder>
   ```

`feedback.zip` then holds the comment, device, iOS version, language, date and screenshots. The tester's email is left out.
Never paste any of it into an issue, a pull request or a commit. In a public card or commit, describe the fault in your own words.

A crash's log is a separate run, with `crash_id` and `crash_pubkey` (`ios/tools/asc_crashlog.py`).
