# Wi-Fi energy hotfix, 1.0.1

## Captured failure

On October 18 the running app consumed 126.7544% of one CPU core over a six-second process-counter measurement. A three-second stack sample showed the main thread waiting normally, while two CoreWLAN event-client queues repeatedly entered `CWWiFiClient`'s internal reconnect and `__startMonitoringEventWithType` path, alongside airportd XPC work. This was a live app failure, not an extrapolation from the Energy Impact score.

The Wi-Fi watcher created a new client on each start and registered three CoreWLAN events. Stop attempted to unregister the events, ignored failures, and discarded the client. Apple's installed SDK explicitly recommends one long-lived client. Old clients remaining active is consistent with the two queues in the sample; the exact interruption that triggered the SDK loop was not established.

The registration code predates 1.0. The recent network change adjusted notification debouncing, not this registration path. The previous release audit missed the SDK's reconnect behavior; its ping-monitor stress test did not exercise CoreWLAN event subscriptions.

## Fix and safety boundary

`WirelessMonitor` no longer conforms to `CWEventDelegate` or calls either CoreWLAN event registration API. A SystemConfiguration observer instead subscribes to four exact state keys per physical IEEE80211 interface: AirPort, Link, IPv4 and IPv6. It does not subscribe to peer-to-peer interface patterns, read network names, scan, poll or change network configuration.

One retained, read-only CoreWLAN client supplies the existing guarded Wi-Fi/Personal Hotspot classification. Pause and sleep/wake no longer create replacement clients. Registration teardown detaches the SystemConfiguration dispatch queue, clears its keys and releases the session. Callback generations and an activation token reject old notifications, queued starts and stale reads. A failed registration reports unavailable rather than retrying in a loop.

The critical safety fact is that the CoreWLAN event-registration path captured spinning is no longer called by the app. Source inspection confirms no CoreWLAN event start/stop calls or event delegate remain. The replacement's lifetime and cancellation behavior are exercised by the production-monitor harness.

## Verification

| Check | Result |
| --- | --- |
| Full app before fix | 126.7544% CPU over 6.012 seconds |
| Full app after fix | 0.0331% CPU over 60.044 seconds; physical footprint did not grow |
| Feature configuration during measurement | App unpaused; Wi-Fi and Hotspot activities both enabled |
| Fresh stack sample | Previous event-registration spin absent |
| Preferences | Activity-preference checksum unchanged across normal quit, installation and relaunch |
| Actual SystemConfiguration APIs | Physical Wi-Fi discovery, exact-key registration, queue attachment/detachment and clearing succeeded on this Mac |
| Independent ten-second read-only observer probe | Zero idle callbacks, 0.000409 CPU seconds |
| Wireless lifecycle harness | Quiet baselines, 1,000 duplicate starts, notification-burst coalescing, reconnect deduplication, stale callbacks/reads, serialized reads, 1,000 blocked restart cycles, 100 completed cycles, stop-before-debounce, idle silence and registration-failure silence passed |
| Existing regressions | 99 Swift tests, six updater configuration tests and all native lifecycle checks passed |

The synthetic lifecycle harness runs the real production monitor with injected notifications and a read-only fixture. It does not alter Wi-Fi, Hotspot, DNS, VPN or user settings. No real connection transition or forced machine sleep was induced during verification. The one-minute measurement proves the captured immediate runaway is gone in the replacement process; it does not prove overnight behavior.

## Requested extended diagnostic

The built-in 12-hour diagnostic was started through About on 1.0.1 build 10 at 12:00:06 Europe/Zurich on October 18. Its start event, build number, 12-hour duration and initial metrics were verified in the local run file. Expected completion is shortly after 00:00 on October 19, subject to the app and Mac continuing to run. A thread follow-up checks the same run and reports sustained load, completion or interruption. Results are pending; no 12-hour pass is claimed here.

Diagnostic files remain in the user's local Application Support directory and are not included in this repository or release archive. Activity Monitor's 12-hour energy total retains historical consumption after the fixed process starts.
