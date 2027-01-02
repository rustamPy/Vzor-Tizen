---
name: publish
description: "Publish a new version of Kinolet on GitHub - version, builds, tests, release. Use only when the user asks in so many words to publish or release a version, for example \"publish 1.0.7\"."
---

# Publishing a version

`tool/release.sh` does the work. It needs a Mac, `gh` signed in and `~/tizen-dev` (or `TIZEN_DEV`).

1. **The version.** Take the one asked for. None named: the last number plus one. See `git log origin/main..HEAD` and `git status`: what goes in must be committed, by file name. Changes that are not yours stay out, ask about them.
2. **Prepare.** It takes several minutes, run it in the background:
   ```bash
   tool/release.sh prepare 1.0.7
   ```
   It writes the version in all four files, commits it, builds, tests and signs. The Android app is built by GitHub meanwhile (branch `android-tv`, about 5 minutes) and signed on this Mac. The stress test on weak TVs is never part of a release: run it only when asked, with `gh workflow run android-tv.yml --ref main -f stress=true`. No release is public yet. On `STOP` read the log it names, repair, commit, run it again.
3. **The notes**, in a temporary file, in Russian. Start from the last ones: `gh release view -R rustamPy/KinoLet-TV --json body --jq .body`.
   - The first list is `**Новое в 1.0.7**` and lines with `- `: the app shows exactly this list to people on the TV. Short, about what they notice. No emojis.
   - Keep the Mac and Windows commands and the line about «Обновить».
   - Keep and correct the last paragraph: what was not tried on a real TV or a real Windows.
4. **Publish**, in the background too:
   ```bash
   tool/release.sh publish 1.0.7 <notes file>
   ```
   It pushes `main`, uploads a draft, compares the checksums, opens the release, tries the six links and updates the folder open in VS Code.
5. **Say** that it is out only after the line `published:`. Then: what is new, what was not checked.

## Never

- Make a new Android key, or copy the one in `~/tizen-dev/kinolet-android-key` anywhere: no TV takes an update signed with another.
- Replace a file of a published release: its link breaks for minutes. Make the next version.
- Publish past a `STOP`, or make the checks milder to get through.
- Push with force, or leave out a failed check in the answer.

Stopped in the middle of the upload: the release is a draft that only the owner sees. Look at it with `gh release view v1.0.7 -R rustamPy/KinoLet-TV --json isDraft,assets`. Delete only that draft, after making sure `isDraft` is `true`, and publish again.
