# Anchor

Anchor is an offline-first note app. This glossary names the terms that the
fork uses for note density, motion, and fork maintenance.

## Note density

**Visual check size**:
The drawn square of a note checkbox. It is 22 px in every density.
_Avoid_: checkbox size, box size

**Touch target**:
The invisible 44 px area that accepts a tap on a note checkbox.
_Avoid_: hit area, tap target, checkbox size

**Touch accessibility**:
The rule that keeps the touch target at 44 px when the visual check size changes.
_Avoid_: accessibility size, a11y checkbox

**Compact density**:
The note density with line height 1.40. It keeps a 22 px visual check size
inside a 23.1 px line box.
_Avoid_: tight mode, small mode

**Standard density**:
The note density with line height 1.55.
_Avoid_: normal mode, default mode

## App lock

**App lock**:
The cover over the notes while the app is closed. Entry needs a fingerprint,
a face, or the app PIN.
_Avoid_: app lock screen, password screen

**App PIN**:
The 4-digit code the person sets inside Anchor. It opens the app lock when
biometrics are unavailable, or when the person picks it on the sheet.
_Avoid_: passcode, lock code, device PIN

**Biometric sheet**:
The Android sheet that asks for a fingerprint or a face. Anchor starts it in
biometrics-only mode, so one button leaves it: Use PIN.
_Avoid_: fingerprint dialog, biometric dialog

**Device unlock**:
The phone's own screen lock. The app lock never asks for it.
_Avoid_: device PIN, screen lock fallback

## Motion

**Animation latency**:
The elapsed time from a user action to the end of its transition.
_Avoid_: animation speed, motion speed

**Repaint cost**:
The work that Flutter does to redraw a widget during a transition.
_Avoid_: jank, frame cost

## Checklists

**Checked section**:
The run of checked checklist blocks at the bottom of a checklist group.
_Avoid_: done section, completed list

**Checklist row gap**:
The least empty space between two checklist rows. It holds at every note text
size, even when a line box is shorter than the visual check size.
_Avoid_: row spacing, item padding

**Frozen block**:
A checked checklist block with at least one unchecked descendant. It stays in
place, and its children do not move, until every descendant is checked.
_Avoid_: locked block, pending parent

## Voice notes

**Voice note**:
An audio file a person records into a note. It is an attachment whose file
name starts with `recording_`, which is how the app tells it from an audio
file picked from the phone.
_Avoid_: voice memo, recording (as a noun for the file)

**Recorder bar**:
The card above the editor's tools, and the card in the shade, that show the
running voice note: a red dot, the clock, the level meter, Pause or Resume,
and Stop.
_Avoid_: recording widget, mini player, voice bar

**Recording session**:
One run of the microphone: started from the add sheet's Record audio, held by
the Android foreground service, ended by Stop. A session belongs to one note
until it ends.
_Avoid_: recording, take, capture

## Fork maintenance

**Upstream**:
The `zhfahim/anchor` repository. The fork reads it and never pushes to it.
_Avoid_: origin repository, main repository

**Fork**:
The `muava12/anchor` repository. All release work is pushed here.
_Avoid_: our repo, local anchor

**Upstream sync**:
A merge of upstream commits into the fork, followed by the four gates.
_Avoid_: rebase, update, pull

## App lock

**App lock**:
The cover over the notes that asks the device for the screen lock or the
person's biometrics before the notes show again.
_Avoid_: PIN lock, passcode, password

**Lock grace**:
The time the app stays open after the person leaves it. A return inside the
grace shows the notes without the device prompt. The settings row labels it
"Re-lock after".
_Avoid_: timeout, auto lock delay, session timeout

**Last use**:
The last moment the person used the app: the unlock, or the moment the app
left the screen. The lock grace counts from the last use.
_Avoid_: last unlock, last activity timestamp

## Quick actions

**Quick action**:
A menu Android shows when the user long-presses the app icon; the fork
publishes them at launch and they open a new note, journal entry, or
checklist.
_Avoid_: launcher shortcut, pinned action, widget button
