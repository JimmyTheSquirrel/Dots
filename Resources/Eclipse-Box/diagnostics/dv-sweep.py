#!/usr/bin/env python3
"""Find Dolby Vision Profile 5 files the SERVER cannot see — run ON ECLIPSE.

    scp dv-sweep.py root@<eclipse>:/storage/ && ssh root@<eclipse> python3 /storage/dv-sweep.py

Eclipse (Pi 5, no DV support) decodes a P5 base layer — IPT-C2, no HDR10 fallback — as YCbCr,
and the picture comes out GREEN AND PINK. The add-on patch (patches/patch_dv.py) refuses direct
play when Jellyfin reports VideoRangeType == DOVI, so the server tone-maps those instead.

⛔ That patch is blind to a P5 muxed with no Dolby Vision configuration record in the container:
ffprobe finds no DV and no colour metadata, Jellyfin files it as plain SDR, and it direct-plays
to a pink picture. The only remaining signal is the release NAME — which is what this looks for,
and what TRaSH's "DV (w/o HDR fallback)" CF scores at -10000 in both Sonarr and Radarr.

Reads the server address and token from the Jellyfin add-on's own data.json. Read-only.
Confirm a hit with, on the server:

    ffprobe -v error -select_streams v:0 -read_intervals "%+#2" -show_frames \
            -show_entries frame_side_data=side_data_type <file>      # "Dolby Vision RPU Data"

First run 2026-11-30 over 4182 items: 57 visible DOVI, 2 invisible (Lucky S01E06, Our Flag Means
Death S01E09). DOVIInvalid/DOVIWithEL are Profile 8/7 with a real HDR10 base layer — they are
FINE, do not "fix" them. See Claude/eclipse.md.
"""

import json
import re
import urllib.request

DATA = "/storage/.kodi/userdata/addon_data/plugin.video.jellyfin/data.json"
DV_IN_NAME = re.compile(r"\b(dv|dovi|dolby[ .]?vision)\b", re.I)


def main():
    srv = json.load(open(DATA))["Servers"][0]
    base, tok, uid = srv["address"].rstrip("/"), srv["AccessToken"], srv["UserId"]

    def get(path):
        req = urllib.request.Request(base + path, headers={"Authorization": "MediaBrowser Token=" + tok})
        with urllib.request.urlopen(req, timeout=60) as r:
            return json.load(r)

    start, page, total = 0, 250, None
    counts, visible, invisible = {}, [], []
    while True:
        d = get("/Items?UserId=%s&Recursive=true&IncludeItemTypes=Episode,Movie"
                "&Fields=MediaSources,Path&StartIndex=%d&Limit=%d&SortBy=SortName"
                % (uid, start, page))
        items = d.get("Items") or []
        if total is None:
            total = d.get("TotalRecordCount")
            print("library items:", total)
        if not items:
            break
        for it in items:
            source = (it.get("MediaSources") or [{}])[0]
            streams = [s for s in (source.get("MediaStreams") or []) if s.get("Type") == "Video"]
            v = streams[0] if streams else {}
            rng = v.get("VideoRangeType")
            counts[rng] = counts.get(rng, 0) + 1
            name = (it.get("Path") or "").rsplit("/", 1)[-1]
            no_colour = not (v.get("ColorSpace") or v.get("ColorTransfer") or v.get("ColorPrimaries"))
            if rng == "DOVI":
                visible.append(name)
            elif DV_IN_NAME.search(name) and no_colour and v.get("Codec") == "hevc":
                invisible.append((rng, name))
        start += page
        if start >= (total or 0):
            break

    print("\nVideoRangeType counts:", json.dumps(counts, sort_keys=True))
    print("\nP5 the server CAN see (the patch covers these): %d" % len(visible))
    print("\n*** DV in the name, no colour metadata, NOT reported as DOVI")
    print("*** the patch CANNOT see these, and forcing a transcode will NOT fix them: %d"
          % len(invisible))
    for rng, name in invisible:
        print("   [%s] %s" % (rng, name))


if __name__ == "__main__":
    main()
