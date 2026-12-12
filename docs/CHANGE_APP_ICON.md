# Changing the app icon / logo

The app carries **two icons**. Switch between them on the phone, no GitHub
needed: **Settings > Appearance > App icon**, tap *Main icon* or *Second icon*.
The home-screen icon changes within a few seconds (some phones close the app
once; just reopen it).

Each icon set comes from **one picture**:

    frontend_flutter/tool/branding/app_icon_source.png     (main icon)
    frontend_flutter/tool/branding/app_icon_source_2.png   (second icon)

Android only shows icons that are inside the installed APK, so putting a
*new* picture in needs a rebuild, as below.

The build turns that picture into the Android launcher icon (every screen
density, round and adaptive shapes, and the one-colour "themed icon" on
Android 13+), the Windows icon, and the logo shown inside the app (sign-in
screen and About). You never edit the many generated files by hand.

## From your phone or a browser (no computer needed)

1. Get a square picture, ideally **1024 x 1024 px or larger**, as a PNG.
   - A **logo on a plain colour** (like the current gold crest on red) works best:
     the plain colour becomes the icon background and the logo is resized to fit
     every launcher shape.
   - A **logo with a transparent background** (a cut-out PNG) is placed on
     a navy background.
   - A **photograph** also works: it is centre-cropped to a square and fills the icon.
   - Keep important detail in the middle. Launchers cut the edges off as a circle or rounded square.
2. On GitHub, open the repository and go to
   `frontend_flutter/tool/branding/`.
3. Tap **Add file → Upload files**, upload your picture, and **rename it to
   exactly `app_icon_source.png`** (main icon) or **`app_icon_source_2.png`**
   (second icon) first, so it replaces the old one. Commit it to
   your working branch.
4. Go to **Actions → Build apps → Run workflow**, pick the same branch, and run it.
5. When it finishes (about 10-15 minutes), download the new APK from the
   **Releases** page (or the run's artifacts) and install it over the old app.
   Your data on the phone is kept.

If the icon on the home screen does not change straight away, restart the phone
or remove the shortcut and add it again: some launchers cache icons.

## On a computer

    cd frontend_flutter
    pip install pillow
    python3 tool/make_icons.py path/to/new_logo.png   # or no argument: uses app_icon_source.png
    cp path/to/new_logo.png tool/branding/app_icon_source.png

The script prints which mode it used (`emblem mode` with the detected background
colour, or `photo mode`). Commit `tool/branding/` and
`assets/branding/app_logo.png`, then build as usual.

## The app name

The name under the icon is set in `tool/configure_platforms.py` (Android label).
(`APP_LABEL`). Ask for it to be changed there if needed.

## Note on official emblems

Official emblems (for example the State Emblem of India or service crests) are
protected by law, including the State Emblem of India (Prohibition of Improper
Use) Act, 2005. Use them only where your unit authorises it, and do not publish
an app carrying them on a public store without that authority.
