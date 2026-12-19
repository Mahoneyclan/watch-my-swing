# WatchMySwing

Records a golf swing from two angles at once on an iPhone and iPad and plays both back in step, for when there's no one there to watch your swing.

## About the app

I built this for practice sessions at the range on my own. Set an iPhone and an iPad on the ground or on
tripods, one face-on and one from behind (down-the-line), and hit balls. The app does the rest:

- **Hands-free filming.** Each swing is kept automatically when the app hears the strike, in slow motion, from
  both cameras at once. The two devices link to each other, so either one can start, stop or change the club.
- **Framing help.** A spoken and on-screen check that the golfer is in the picture, feet to head, with zoom.
- **Side-by-side replay.** Both angles play together, lined up on the moment of impact, at full, quarter or
  eighth speed, frame by frame.
- **Swing analysis.** Apple's on-device body tracking finds address, the top of the backswing, impact and
  the follow-through, then measures tempo, sway, head movement, spine tilt and body angles. Tracking lines
  can be shown over the video.
- **Swing report to share.** A PDF of the readings and body angles, plus photos of both angles at address,
  top, impact and follow-through, sent with the share sheet.

Everything stays on your devices. There's no account, no subscription, and nothing is sent anywhere unless
you share it yourself.

**Its limits:** the measurements are flat 2D readings from each camera, so a low or angled camera changes
them. They're best for comparing your own swings over time. It's a guide, not a coach.

## Get help

Questions, problems or ideas? Email **[mahoneyclanapps+watchmyswing@gmail.com](mailto:mahoneyclanapps+watchmyswing@gmail.com)**.

If you're reporting a problem, please include:

- what you were doing and what happened
- your iPhone, iPad or Mac model and its system version
- the app version (in the App Store or TestFlight)
- a screenshot or a short screen recording, if it helps

**Please note:** I'm a novice developer and make this app as a hobby, in my spare time. I'm happy to help and I read every message, but replies and fixes may take a while, and some problems may be beyond what I can fix.

## Privacy

See the [privacy policy](PRIVACY.md). In short: everything stays on your devices, with no account and no tracking.

---

# How it works (for developers)

[ARCHITECTURE.md](ARCHITECTURE.md) has the map of the code, and [SECURITY.md](SECURITY.md) what data there
is, where it's kept and how it's protected.

## Roadmap

The app is built in small steps, each one useful on its own. The ultimate aim is a live coach that watches
each swing and tells you straight away: a coach in your pocket.

![The roadmap as a fan: today at the bottom left, the goal, a coach in your pocket, in the top corner, and
each numbered step placed by when it comes (built, next, soon, later, last) and what it's part of (core app,
saved swings, analysis, visual tools, asking questions)](docs/roadmap.png)

**Built**
- Line up and play two videos side by side, slowed down, frame by frame.
- Hands-free filming on one device: each swing kept when the strike is heard.
- iPhone and iPad linked: both angles filmed at once and reviewed on either device, framed alike.
- Swing analysis, first part: swing phases, tempo, sway, head movement and body angles, with a shareable
  swing report.
- A Mac as the second device, linked to an iPhone, with replays on the big screen.
- TestFlight for testers.

**Next**
- A combined video of both angles with the tracking lines, to share.
- Saved swings: browse past swings and compare two of them, lined up by phase.
- Friendlier tips worded by Apple Intelligence, from the measured readings only.

**Later**
- Live coaching: readings and cues while you hit, maybe spoken.
- Voice commands during a session ("Watch my swing, keep that").
- Drawing tools: lines, angles and swing planes on the video.
- Ball flight and club path traced on the video.
- A ghost of your own best swing to swing along with.
- Asking questions about your swing, answered from its measurements.
- More from the Mac: linking with an iPad, and a third angle.
- The App Store.

## Needs

- iOS 26 or later; macOS 26 (Tahoe) or later for the Mac version.
- One iPhone works on its own. An iPad, a Mac or a second iPhone adds a second angle.

## Building

The Xcode project is made from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen): run
`xcodegen generate`, then open `WatchMySwing.xcodeproj`. Native Swift and SwiftUI, no third-party packages.

## Licence

© 2026 Mahoneyclan. This is free software, released under the [GNU General Public License v3.0](LICENSE)
(GPL-3.0). You may share and change it under that licence; it comes with no warranty.
