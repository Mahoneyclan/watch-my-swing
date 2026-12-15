# Test data

Recorded from the owner's own swing video (driver, on grass, iPhone 12 Pro, 30 fps, IMG_4414),
used with the owner's permission on 9 Dec 2026. No video or pictures are kept here.

| File | What | How it was made |
|---|---|---|
| `impact-driver-grass.wav` | 2.5 s of sound around impact (crack at about 1.4985 s) | `ffmpeg -i IMG_4414.mov -ss 10.0 -t 2.5 -ac 1 -ar 44100 -c:a pcm_s16le` |
| `voices-no-impact.wav` | 4.5 s of talking and footsteps, no shot | `ffmpeg -i IMG_4414.mov -ss 1.0 -t 4.5 -ac 1 -ar 44100 -c:a pcm_s16le` |
| `impact-wedge-range-ipad.wav` | 2 s of sound at an indoor range, wedge strike at about 1.0 s, over loud room rumble | Owner's iPad clip, 13 Dec 2026: `ffmpeg -ss 1.17 -t 2.0 -i <clip>.mov -vn -ac 1 -ar 44100 -c:a pcm_s16le` |
| `hands-range.json` | Hand positions only (no video) every 0.25 s from 5 indoor range clips, 13 Dec 2026: 3 real swings and 2 clips saved from a strike in the next bay while the golfer stood at address. Impact times are in each clip's picture timeline | Apple Vision body pose on the owner's range clips (macOS), in the app's `HandSighting` units |
| `poses-driver-grass.json` | Body-joint positions for every frame from 8.47 s to 12.5 s | Apple Vision body pose on each frame (macOS), saved in the app's `PoseSample` format |
| `poses-driver-range-behind.json` | Body-joint positions about every 1/60 s through a whole driver swing filmed from behind (down-the-line) at an indoor range, 13 Dec 2026, owner's iPhone. Impact (sound) at 3.236 s in the picture's timeline. No video | Apple Vision body pose on the owner's clip (macOS, swing-analysis prototype), every other frame, saved in the app's `PoseSample` format |

Times in the JSON are in the original video's timeline. Impact sound in the original video: about 11.4985 s
(read with AVFoundation).

`poses-longiron-floor-angled.json`: body-joint positions every 1/60 s through a whole long-iron swing, 15 Dec
2026, owner's iPhone on the ground at an angle (set as down-the-line), ultra-wide lens, outdoors. Impact
(sound) at 3.064 s in the picture's timeline. Apple Vision body pose on the owner's clip (macOS scratch tool),
saved in the app's `PoseSample` format. No video.
