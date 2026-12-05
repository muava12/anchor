---
status: accepted
date: 2026-12-06
---

# Open the app lock with an app PIN, not the device screen lock

Android's biometric sheet offers a "Use PIN" button that hands the person to
the device screen lock, because `biometricOnly` was false. That button asks for
the device PIN, not for Anchor, and it leaves the cover with no fallback of its
own. The fork now asks for biometrics only (`biometricOnly: true`), labels the
sheet's one button `Use PIN`, and opens an in-app 4-digit PIN pad instead. The
PIN is stored as a PBKDF2-HMAC-SHA256 hash with a random salt in secure
storage, so Anchor never holds a device secret.

## Considered Options

- Keep the device credential fallback (`biometricOnly: false`). No new UI, but
  the sheet keeps the system PIN button, which the owner rejected.
- Pass a custom negative button label from Android. It needs a platform channel
  for one label and one signal, and local_auth already reports the negative
  button as `userCanceled`. The app shows the PIN pad on that code, so the
  channel buys nothing.
- App PIN (chosen). It matches Gopay, works on a device with no fingerprint,
  and gives the cover a fallback the app owns.

## Consequences

A device with no enrolled biometrics now enters by app PIN instead of the
device screen lock. A PIN is required before the lock can be turned on, and
turning the lock off or changing the PIN asks for it. Forgot PIN turns the lock
off and keeps the notes, because the notes are not encrypted; that is honest
rather than a bypass.
