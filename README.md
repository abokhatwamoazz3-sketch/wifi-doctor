# wifi-doctor

Find out why Wi-Fi on your Windows PC is slow or keeps dropping, fix the settings on the PC that cause it, and get plain instructions for the rest.

- **Wi-Fi or internet?** The speed test pings your router and the internet side by side, so you know whether to blame the Wi-Fi link or your provider before you call anyone.
- **Fixes the PC settings that cause drops and lag**: the adapter stuck on crowded 2.4 GHz when your router offers 5 GHz, Windows switching the adapter off to save power, and the power plan making the adapter nap between beacons. Every change is undoable.
- **Explains what only you can change**: weak signal, a crowded channel (and which channel to pick), an old driver, a router in an old 802.11g mode.
- **Counts real drops.** It reads the Windows event log and counts disconnects that came back within two minutes, so sleep and turning Wi-Fi off are not counted.
- **No placebo tweaks.** It changes nothing that does not have a clear reason, and says what each change costs.

Windows 10 and 11. Runs on the Windows PowerShell that is already on every Windows PC, so there is nothing to install. Works in any Windows language (it uses the Windows Wi-Fi API and setting IDs, not text on screen).

> Status: version 0.1. The logic is tested with fakes on every push; a read-only scan runs on a real Windows machine in CI (without Wi-Fi). It has not had many runs on real Wi-Fi PCs yet. Please [report what you see](../../issues/new?template=bug_report.md).

## Quick start

1. Download the ZIP (green **Code** button > **Download ZIP**) and extract it.
2. Double-click **Start.bat**. Click **Yes** when Windows asks for administrator rights.
3. Choose **2. Speed test**, then **1. Scan**, then **3. Fix**. Run the speed test again afterwards.

From a PowerShell window:

```powershell
powershell -ExecutionPolicy Bypass -File .\wifidoc.ps1 scan         # what is wrong (changes nothing)
powershell -ExecutionPolicy Bypass -File .\wifidoc.ps1 speed        # router vs internet, plus a download test
powershell -ExecutionPolicy Bypass -File .\wifidoc.ps1 speed -NoDownload   # pings only (on a metered connection)
powershell -ExecutionPolicy Bypass -File .\wifidoc.ps1 fix          # choose what to change
powershell -ExecutionPolicy Bypass -File .\wifidoc.ps1 fix -Yes     # apply everything Recommended
powershell -ExecutionPolicy Bypass -File .\wifidoc.ps1 undo         # put settings back
powershell -ExecutionPolicy Bypass -File .\wifidoc.ps1 history      # changes made and past speed tests
```

## What it looks like

A laptop on a busy apartment block's 2.4 GHz band (output from the test profile `stuck-on-24`, shortened):

```
wifi-doctor 0.1.0
  Adapter: Example Wireless-AC 9560
  Connected to ExampleHome: 2.4 GHz, channel 6, Wi-Fi 4 (802.11n), signal 45%, link 72 Mbit/s

 1. [RECOMMENDED] Prefer 5 GHz when the router offers it
      You are on 2.4 GHz, but your router also offers 5 GHz under the same name with 62%
      signal here. The adapter's "Preferred Band" is set to "No Preference".
      - Change: "Preferred Band" to "Prefer 5GHz band".

 2. [RECOMMENDED] Stop Windows switching the Wi-Fi adapter off
      Windows may switch the adapter off to save power, and the connection dropped 30 times
      in 7 days.

 3. [RECOMMENDED] Wi-Fi power saving in the power plan
      Even when plugged in, the power plan lets the Wi-Fi adapter nap to save power, which
      adds delay.
        * Plugged in: Maximum Power Saving -> Maximum Performance
        * On battery: Maximum Power Saving -> Maximum Performance  (uses more battery)

    [ADVICE] Wi-Fi drops in the last 7 days
      The connection dropped and came back 30 times in 7 days (about 4.3 a day).

    [ADVICE] Crowded Wi-Fi channel
      5 other networks share or overlap your channel 6. Channel 1 has 2.
      - To do: in the router's settings, set the 2.4 GHz channel to 1. Or use 5 GHz, which
      is far less crowded.

    [ADVICE] Wi-Fi driver age
      The Wi-Fi driver is 3 years old (2023-09-13, version 20.70.0.5).
```

The speed test:

```
  To the router:   3 ms, 11% lost, jitter 17.1 ms
  To the internet: 20 ms, 0% lost, jitter 0 ms
  Download:        120.5 Mbit/s

  The problem is the Wi-Fi link between this PC and the router: 11% of pings to the router
  were lost, and replies jump around by 17.1 ms. A healthy link answers in under 10 ms with
  nothing lost.
```

## What it checks

| Check | What it looks at | Fix | You give up |
|---|---|---|---|
| `band-5ghz` | On 2.4 GHz while your router offers 5 GHz | Adapter "Preferred Band" set to 5 GHz; undoable. Advice if the router uses a separate "-5G" name | Nothing; it still falls back to 2.4 GHz when 5 GHz is weak |
| `adapter-power-saving` | "Allow the computer to turn off this device" | Turned off; undoable. Recommended when Wi-Fi drops often | A little battery in sleep |
| `power-plan-wifi` | Power plan "Wireless Adapter Settings > Power Saving Mode" | Maximum Performance when plugged in; on battery only if Wi-Fi drops often; undoable | Battery life, on battery only |
| `signal` | Signal strength and link speed | Advice: router placement, mesh or wired access point | - |
| `drops` | Quick disconnect-and-reconnect cycles in the event log, 7 days | Advice | - |
| `channel-crowding` | Neighbors on your channel; best of 1, 6 and 11 on 2.4 GHz | Advice: which channel to set on the router | - |
| `driver-age` | Driver older than 2 years, or the generic Windows driver | Advice: where to get the maker's driver | - |
| `old-standard` | Connected with 802.11b/g/a | Advice: router wireless mode, or replacing it | - |

Never touched: the router, saved Wi-Fi passwords, network profiles, DNS, or anything that needs a restart. Changing an adapter setting restarts the adapter, so Wi-Fi drops for a few seconds.

## Where things are kept

Undo journal, speed test history and logs: `%LOCALAPPDATA%\WifiDoctor`. The speed test downloads a 25 MB test file from Cloudflare's public speed test (`speed.cloudflare.com`) and pings your router and `1.1.1.1`. Nothing else is sent anywhere.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) and [docs/GOOD_FIRST_ISSUES.md](docs/GOOD_FIRST_ISSUES.md).

## License

MIT
