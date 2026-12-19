# Security

What data WatchMySwing has, where it's kept, how it's protected, and what risks remain. Questions or a
problem to report: mahoneyclanapps+watchmyswing@gmail.com.

## The data
- **Swing clips:** a few seconds of video and sound around each swing, in the app's own storage
  (Application Support), left out of iCloud backup. Kept until deleted.
- **Swing records and measurements:** a SwiftData record of each saved swing, and analysis results (body
  joint positions and measures), in the app's own storage.
- **Imported videos:** copies of videos picked in Photos, in a working folder emptied on the next import.
- **The link key:** a shared key for the linked device, in the Keychain, this device only
  (`AfterFirstUnlockThisDeviceOnly`), never synced or backed up off the device.
- **Settings:** small preferences (club, camera, view, voice) in the app's settings.

There's no account, server, analytics, advertising or AI service. The app makes no internet connections.

## How it's protected
- Everything is in the app's sandbox, protected by iOS and macOS file protection and the device passcode.
- **Linking** happens only on the local network, directly between the two devices:
  - first pairing: each device makes a Curve25519 key pair; a commitment step stops either side choosing
    its random number after seeing the other's; both screens show the same 6-digit code, which the person
    checks before the link is saved;
  - after that, every connection is TLS 1.2 with a pre-shared key (PSK, AES-128-GCM) derived from the
    pairing, so only the paired device can connect or read the link.
- **Clips received from the other device** are checked before they're written: a plain `.mov` file name with no
  folders, and a size a real clip could be. Anything else is refused.
- Sharing uses Apple's share sheet; the app sends nothing itself.
- No keys, tokens or passwords are in the code or the repo.

## Risks that remain
- Anyone who can unlock the device can watch its swings.
- The pairing messages themselves are not encrypted; the 6-digit check is what stops a device in the
  middle. If someone skips the check and taps Match anyway, a nearby attacker on the same network during
  that minute could link instead. The app asks for the check every time.
- Shared swing reports and videos are outside the app's control once sent.
- Videos imported from Photos are read by Apple's video frameworks; a deliberately broken video file could
  only affect the app itself, inside its sandbox.
