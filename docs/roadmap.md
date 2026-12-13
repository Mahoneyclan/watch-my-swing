# WatchMySwing roadmap (agreed 9 Dec 2026)

DeepSwing-style swing analysis combined with two camera angles of the same swing. Each slice is a
working piece the owner tries before the next starts, and gets its own detailed plan, approved before
building. Every screen works with **one camera or two**. Everything runs on the device: no cloud,
account or subscription. Devices: iPhone 16 / iPad Air M1 or newer, iOS 26 or later.

| # | Slice | What you get | Usable result | Biggest risk |
|---|---|---|---|---|
| 1 | Line up and play | Pick one or two videos from Photos; lined up on the impact sound (swing phase as backup); side by side, frame by frame, 1/4 and 1/8 speed, nudge | Review two imported angles | Smooth playback of two slow-mo videos at once on a real iPad |
| 2 | Hands-free capture (one device) | Session: each swing kept automatically on impact, "Swing captured", instant replay | One-camera app | Missing quiet shots; battery and heat |
| 3 | iPhone + iPad linked | iPad controller, iPhone camera; live preview; both keep the same swing; clip sent to the iPad | Two-angle recorder at the range | Link drops at the range |
| 4 | Saved swings + compare | Past swings (date, club, note, thumbnail, storage used, delete unwanted swings, save chosen swings); compare two swings lined up by phase | Track progress | 240 fps clips filling the device |
| 5 | Swing analysis + Apple Intelligence | Phases; body checks per angle (tempo, head, sway, posture, impact position, turn if accurate); automatic lines; friendly tips and session summary worded by Apple Intelligence from measured facts only, pre-written tips when it's unavailable | The friend's comments | A confident wrong number; body tracking in poor light |
| 6 | Live coaching | Readings and cues while you hit, maybe spoken | Feedback without walking over | Heat and battery |
| 6a | Voice commands | During a session, say "Watch my swing, ...": change club, replay, delete that, keep that, stop; the app says back what it understood. On-device speech recognition, only while a session runs; tap controls always stay | Hands-free control | Missed or wrong words at a distance, in wind or range noise (fallback: AirPods microphone) |
| 7 | Drawing tools | Lines, angles, circles, swing planes on either view, kept with the clip | Mark up swings; fallback for club path | Drawings staying put while scrubbing |
| 8 | Ball flight trace | Ball path drawn on the video | See the shot shape | Small, fast ball hard to follow |
| 9 | Club path trace | Clubhead trail (mainly down-the-line); small trial first; our own detector trained on labelled frames of the owner's swings | See the path | Detector not good enough |
| 10 | Ghost swing | Ghost of your own best swing (2D first, 3D later) | Swing along | 3D accuracy |
| 11 | Ask about your swing | Questions answered by Apple Intelligence from this swing's measurements only | Conversation with "the friend" | Answers that sound sure but aren't |

## Before slice 5
- Research how to improve swing dynamics from body measurements: which measurements matter (tempo,
  head, sway, posture, sequence, impact position), what the evidence says good looks like, and which tips
  follow from each. The slice 5 checks and tips are built from this research (owner's request, 13 Dec 2026).
- Reference: the hand-made "same swing, two angles" side by side of 13 Dec 2026 (in `media/`, not in git)
  is the target for the two-angle review: lined up at impact, skeleton on both, measures per view.

## How it could fail overall (and the fallback)
- Too big to finish: each slice works alone; slices 1-3 are the core two-angle app.
- Two-device link unreliable: each device records alone and the other clip is imported (slice 1).
- Impact sound unclear: line up by swing phase, or nudge by hand. Sound reaches each camera slightly
  late (about 3 ms per metre), so tripods about the same distance from the ball, plus nudge.
- Clubhead detector falls short: draw the plane by hand (slice 7).
- Apple Intelligence off or unavailable: pre-written tips.

## Not included
Launch monitor, course GPS, golf game, community feed, pro-swing library, cloud AI.
