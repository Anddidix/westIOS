# ETL Pipeline — Quick Start

No Python installation needed.

## One-time setup on a new machine

1. **Run `ETL-Pipeline-Setup-v<version>.exe`** and click through (no admin
   rights needed). It installs to `%LOCALAPPDATA%\ETL Pipeline` and adds
   **ETL Pipeline** to the Start menu (and the desktop, if ticked).
   **Upgrading later:** just run the newer Setup — it closes the app,
   replaces the program and keeps your cookies, Google key, queues and
   output. Rule/template files it replaces are backed up to `backup\` first.

2. Start **ETL Pipeline** and open **Settings** in the left sidebar:
   - **nutcloud cookies** (required for downloads): log in to
     https://www.jianguoyun.com in your browser, press F12 →
     Application → Cookies, paste the three values, Save.
     Cookies expire periodically — refresh them here when searches
     start failing.
   - **Google Sheet upload** (optional, for the Upload button): paste
     the service-account JSON key, Save, then hit **Test connection**.
     BOTH sides' spreadsheets must be shared with the service account's
     client_email as Editor (one key serves East and West).

   (Everything can also be configured by hand — see
   `config\secrets.py.example` — the Settings view just writes those
   same files for you.)

## Daily use

1. Start **ETL Pipeline** from the Start menu or desktop.
2. Pick the **SIDE** at the top of the sidebar — **EAST** (加东/TOR, teal)
   or **WEST** (加西/CAL, blue). Each side keeps its own queue, output
   folder (`output\east` / `output\west`) and Google Sheet. The A/B
   container suffix maps A→East, B→West; queueing the wrong half raises a
   *Switch side / Run anyway / Cancel* dialog.
3. Paste container/AWB numbers (one per line, `A`/`B` suffix supported).
4. **▶ Run Pipeline** — downloads plans, generates PODs, UPS pick-up
   records and 面单 labels into the side's output folder, and builds
   `Master_Consolidated_FBA.xlsx`. The log ends with a RUN SUMMARY
   table of successes and failures.
5. **↑ Upload to Google Sheet** — appends the master to THAT SIDE's
   database (AWBs already uploaded are skipped automatically; the EAST
   upload is FC-only and carries no timestamp).

Light / Dark / System appearance is at the bottom of the sidebar and
is remembered between sessions.

Detailed logs: `logs\pipeline.log`.
