---
status: accepted
date: 2026-12-01
---

# One recorder for voice notes, started from the add sheet

A voice note is recorded by the Android foreground service
(`android/.../recorder/RecordingService.kt`), never by the add sheet.
The sheet keeps its **Record audio** option, but on Android that option
closes the sheet and starts the service; the recorder bar in the editor
then shows what is running, whether the keyboard is up or down, and
whether the app is on screen.

The sheet's own recorder (the `record` package, its live waveform and its
listen-before-keeping review step) stays for iOS only, because iOS has no
foreground service to hand the microphone to. On both platforms the
surface is the same recorder bar.

## Considered Options

- Keep the mic tool in the editor toolbar as the only door. The bar and
  the sheet then disagreed about where recording lives, and upstream's
  add sheet still offered its own recorder next to it.
- Keep the sheet's inline recorder on Android and drop the service. That
  loses the background recording, which is the point of the feature: a
  recording that stops when the sheet closes cannot run while the note is
  written.
- One recorder, two doors (toolbar tool and sheet). Two doors needs two
  ways to explain the same state, and the toolbar tool was the one part
  of the design that no other screen needed.

## Consequences

- **Stop saves, there is no review.** A finished recording is attached to
  its note straight away. Undoing means deleting the attachment from the
  note's strip. The review sheet (`recordingReviewTitle`,
  `recordingReviewHelp`, `recordingAgain`, `recordingDiscard`) is now
  iOS-only.
- **A recording starts only from the editor.** Read-only notes, the trash
  and the notes list have no way to start one, which is what upstream
  did too.
- **The audio is never lost with the note.** If the note was deleted or a
  new note was thrown away while recording, the audio goes into a new
  note titled from the moment it stopped, and a snackbar says so.
- The editor toolbar returns to its upstream tools (Aa, checklist, bullet,
  add) plus Undo, Redo and Hide keyboard: `EditorTool.record` is gone.
