# Phone wallpaper carousel — feasibility (2026-12-08)

Verdict: **feasible, about 1–2 hours**, no root needed. Checked read-only on the phone (Sailfish OS 5.2.0.22).

## What Sailfish offers

- The wallpaper belongs to an **ambience** (picture + highlight colours derived from it, and the ambience's sounds).
  `ambienced` (user session) manages them over D-Bus: `com.jolla.ambienced` on `/com/jolla/ambienced`:
  - `createAmbience(s url) → x contentId` — makes an ambience from a picture (what Gallery's "Create ambience" does:
    it renders the home/app images and picks colours)
  - `setAmbience(s url) → x contentId` — switches to an existing ambience (a picture's URL, or a `.ambience` file)
  - `remove(i contentType, x contentId)`, `saveAttributes(i, x, a{sv})`, `setFavorite(s url, b)`, `refreshAmbiences()`
- Current state lives in dconf: `/desktop/jolla/theme/active_ambience`, `/desktop/jolla/background/portrait/
  home_picture_filename` and `app_picture_filename` (the processed images in ~/.local/share/ambienced/wallpapers and
  ~/.cache/ambienced).
- The phone already runs user timers (`batt-log.timer`), so scheduling is no problem; `gdbus` is there.

## Plan

1. **Pictures:** a folder on the phone, `~/Pictures/Wallpapers`. Filled either by hand, or by a small pull from a
   Nextcloud folder over WebDAV (curl + an app password) when on home Wi-Fi — the camera upload already uses
   Nextcloud, this is the reverse direction.
2. **`wallpaper-next`** (phone, POSIX sh — BusyBox): takes the next picture (in order or shuffled), calls
   `createAmbience` the first time a picture is used (remembering its contentId), then `setAmbience`. Keeps at most
   N carousel ambiences and `remove`s the oldest, so the Ambiences list doesn't fill up. Skips while a call is active
   or the display is on (no flicker under your thumb).
3. **When:** a user timer (e.g. every morning at 6:00, or every 3 hours), or "every unlock" by listening to MCE's
   display signals like wake-watch does. Deployed by `phone/deploy.sh` as the other phone services.
4. A favourite can be pinned by not cycling: `wallpaper-next pause` / `resume`.

## To test first (the open questions)

- **Sounds:** an ambience carries ringtone/notification sounds. Check that an ambience made by `createAmbience`
  keeps your current sounds (if not: set them on each new ambience with `saveAttributes`, or keep a template).
- How long `createAmbience` takes on the phone (the Gallery takes ~1–2 s) and its battery cost (negligible at a
  few changes a day).
- Lighter alternative if ambiences misbehave: write the dconf `home_picture_filename` directly (wallpaper only,
  highlight colours stay); then app backgrounds don't match, and ambienced may put its own image back.
