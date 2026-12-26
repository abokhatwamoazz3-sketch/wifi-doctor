# Changelog

## 0.1.0 (first release)

- 8 checks: 5 GHz preference, adapter power saving, power plan Wi-Fi power saving, signal, drops, channel crowding, driver age, old Wi-Fi standard.
- Speed test that tells a Wi-Fi problem from an internet problem (router ping vs internet ping, loss, jitter, download), saved and compared with the first test.
- Counts only quick drops (reconnect within two minutes); sleep and manual disconnects are ignored.
- Every change is undoable; `fix -Yes` applies only Recommended changes.
- Works in every Windows language: Wi-Fi API, registry keywords and power setting GUIDs, not screen text.
