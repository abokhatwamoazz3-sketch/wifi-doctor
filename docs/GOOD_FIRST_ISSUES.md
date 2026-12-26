# Good first issues

1. **Upload test**: add an upload measurement next to the download test (Cloudflare's `__up` endpoint).
2. **Latency under load**: ping the router while the download runs, to show bufferbloat on the Wi-Fi link.
3. **Roaming in mesh homes**: count how often the PC switches access point (BSSID changes in the event log) and explain sticky-client problems.
4. **Saved networks**: list saved networks that are open (no password) and offer to forget them.
5. **6 GHz**: when the adapter supports Wi-Fi 6E and the router offers 6 GHz, explain how to use it.
6. **More band setting names**: drivers name the band setting differently. Add names you find in `Find-WdBandProperty` (with a screenshot of Device Manager).
7. **Report**: `wifidoc.ps1 report` to save the scan and speed history as a Markdown file for a support forum, with network names hidden.
8. **Ethernet hint**: when an Ethernet port is present but unplugged and Wi-Fi is weak, suggest a cable for fixed PCs.
