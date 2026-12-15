# WatchMySwing roadmap (agreed 9 Dec 2026, updated 15 Dec 2026)

DeepSwing-style swing analysis combined with two camera angles of the same swing. Each slice is a
working piece the owner tries before the next starts, and gets its own detailed plan, approved before
building. Every screen works with **one camera or two**. Everything runs on the device: no cloud,
account or subscription. Devices: iPhone 16 / iPad Air M1 or newer, iOS 26 or later.

| # | Slice | What you get | Usable result | Biggest risk | Status (15 Dec) |
|---|---|---|---|---|---|
| 1 | Line up and play | Pick one or two videos from Photos; lined up on the impact sound (swing phase as backup); side by side, frame by frame, 1/4 and 1/8 speed, nudge | Review two imported angles | Smooth playback of two slow-mo videos at once on a real iPad | Built, tested |
| 2 | Hands-free capture (one device) | Session: each swing kept automatically on impact, "Swing captured", instant replay; Keep That; front/back camera; rumble filter and video recovery after the first range test | One-camera app | Missing quiet shots; battery and heat | Built, range-tested 13 Dec; orientation fix to confirm |
| 3 | iPhone + iPad linked | Either device controls (start, end, club, camera, Keep That); a strike heard by either saves on both; clips exchanged; both angles reviewed side by side on either device, framed alike (same golfer height, feet visible); framing check while filming; live picture later | Two-angle recorder at the range | Link drops at the range | Built: link, shared controls, clip exchange, matched framing, spoken framing, zoom. **Range test Sat 19 Dec** |
| 4 | Saved swings + compare | Past swings (date, club, note, thumbnail, storage used, delete unwanted swings, save chosen swings); compare two swings lined up by phase | Track progress | 240 fps clips filling the device | Next after 3 |
| 5 | Swing analysis + Apple Intelligence | Phases; body checks per angle (from behind: spine tilt, knee flex; face-on: head, sway, side bend; plus tempo, impact position, turn if accurate); automatic lines; friendly tips and session summary worded by Apple Intelligence from measured facts only, pre-written tips when it's unavailable | The friend's comments | A confident wrong number; body tracking in poor light | First part built 15 Dec: phases, tempo, sway, head, body angles, tracking lines, shareable report (PDF and photos). Next: combined video; Apple Intelligence wording after Saturday |
| 6 | Live coaching | Readings and cues while you hit, maybe spoken: the app watches each swing as it happens and coaches you straight away. The ultimate feature, "a coach in your pocket" (owner, 15 Dec 2026) | Feedback without walking over | Heat and battery | Planned: after the first release |
| 6a | Voice commands | During a session, say "Watch my swing, ...": change club, replay, delete that, keep that, stop; the app says back what it understood. On-device speech recognition, only while a session runs; tap controls always stay | Hands-free control | Missed or wrong words at a distance, in wind or range noise (fallback: AirPods microphone) | Planned |
| 7 | Drawing tools | Lines, angles, circles, swing planes on either view, kept with the clip | Mark up swings; fallback for club path | Drawings staying put while scrubbing | Planned |
| 8 | Ball flight trace | Ball path drawn on the video | See the shot shape | Small, fast ball hard to follow | Planned |
| 9 | Club path trace | Clubhead trail (mainly down-the-line); small trial first; our own detector trained on labelled frames of the owner's swings | See the path | Detector not good enough | Planned |
| 10 | Ghost swing | Ghost of your own best swing (2D first, 3D later) | Swing along | 3D accuracy | Planned |
| 11 | Ask about your swing | Questions answered by Apple Intelligence from this swing's measurements only | Conversation with "the friend" | Answers that sound sure but aren't | Planned |
| 12 | Mac as a device | A Mac laptop joins the session: a third angle beside the iPhone and iPad, in place of one of them when only one is with you, and a big screen for watching the replay | More angles; bigger replay | Mac cameras film about 30 frames a second, not 240 slow motion, so swings blur and analysis is weaker; a Mac version of filming and the link | Planned: after the first release (owner, 15 Dec 2026) |
| T | TestFlight | The app on TestFlight so others can install it. Must work fully with a single device; a second device only adds the other angle. A TestFlight build counts as Released: privacy policy, support page, usability checks, ARCHITECTURE.md, SECURITY.md, release checklist | Others can try it | Released-level work adds days; Beta App Review | Needed (owner, 13 Dec 2026); timing to confirm |
| R | Store release and collateral | Released standards (public repo, support page, privacy policy, App Store listing); App Store screenshots and preview video and GitHub images made from real two-angle swings (back cameras, golfers framed well, with their OK to be shown) | Others can use it | Footage of people who haven't agreed to be shown; App Review | Later: not needed until after TestFlight (owner, 13 Dec 2026) |

## This week: working product by Saturday 19 Dec 2026
| Day | Work |
|---|---|
| Mon 14 | Orientation fixed for good; owner tests shared controls and framing check |
| Tue 15 | One swing saved on both devices: owner's home test (built 13 Dec) |
| Wed 16 | Clips sent to the other device |
| Thu 17 | Two-angle review on either device: lined up at impact, framed alike |
| Fri 18 | Fixes from tests, full test run, commit |
| Sat 19 | Range test with the back cameras |

## Before slice 5
- Research how to improve swing dynamics from body measurements: which measurements matter (tempo,
  head, sway, posture, sequence, impact position), what the evidence says good looks like, and which tips
  follow from each. The slice 5 checks and tips are built from this research (owner's request, 13 Dec 2026).
- Reference: the hand-made "same swing, two angles" side by side of 13 Dec 2026 (in `media/`, not in git)
  is the target for the two-angle review: lined up at impact, skeleton on both, measures per view.

## Slice 5: review screen layout (owner, 14 Dec 2026)
- Top bar: Done on the left; on the right an analysis switch (videos with or without body tracking drawn
  on) and Share (standard iOS share sheet, both angles).
- Middle: the two videos side by side, tracking lines drawn on when the switch is on.
- Under the videos: the playback controls.
- Each swing has space for onboard AI feedback (Apple Intelligence: a summary of the swing and its issues,
  worded from measured facts only). iPad: a panel down the right. iPhone: a pull-up card at the bottom
  showing the one-line summary, dragged up for the full list.
- Built in slice 5 when there's something to show, not as empty placeholders now.
- First part built 15 Dec 2026, before the range test: see `docs/plans/slice-5.md`.

## How it could fail overall (and the fallback)
- Too big to finish: each slice works alone; slices 1-3 are the core two-angle app.
- Two-device link unreliable: each device records alone and the other clip is imported (slice 1).
- Impact sound unclear: line up by swing phase, or nudge by hand. Sound reaches each camera slightly
  late (about 3 ms per metre), so tripods about the same distance from the ball, plus nudge.
- Clubhead detector falls short: draw the plane by hand (slice 7).
- Apple Intelligence off or unavailable: pre-written tips.

## Not included
Launch monitor, course GPS, golf game, community feed, pro-swing library, cloud AI.
