# iOS location feedback and Live Activities

## Status source

The console, details and Live Activity consume LocationStatusStore's snapshot. Four states are derived from actual credential inspection, coordinator connection/running state and CLLocation.sourceInformation.isProducedByAccessory. A connected endpoint alone never proves adoption. A system fix must be newer than the current connection, no more than 30 seconds old and carry the accessory source flag to confirm adoption. Missing, invalid or rejected credentials show 未认证. A disconnected or stopped accessory shows 未启动; a connected accessory without valid adoption feedback shows 未生效.

The separate ReportedLocation value preserves the raw coordinate, timestamp, horizontal accuracy and source flags. The map uses MapKit's native MKUserLocation/MKUserLocationView and its real Core Location feed. Fresh fixes within 500 metres enable the native system marker and accuracy presentation. Less accurate, expired or invalid fixes are hidden on the map; accuracy does not change the source flag or negate confirmed system adoption. A target change cannot change this value; target and native user-location annotations coexist, including at identical coordinates. When close on screen, the target reticle opens its centre to keep the native system dot visible without moving either coordinate. The target reticle is drawn at the native blue-dot size, and the precision ring around it is a geographic MKCircle whose radius is the configured accuracy in metres (resolved, including the jitter range). Because it is projected by MapKit rather than a fixed number of points, it shrinks when the camera pulls back, grows when the user zooms in, and is redrawn whenever the configured accuracy changes. It belongs to the target, never replaces the native system dot. No custom system-dot geometry, arrow, guessed direction, private MapKit selector or forced camera tracking is used. The native control follows the installed OS and authorization level. The public default MapKit style is not a pixel-level guarantee of the Apple Maps app's private presentation, especially heading while freely browsing. Keep the legend until that full equivalence is verified on hardware.

## Native coordinate boundary

Apple documents CLLocationCoordinate2D in the WGS-84 reference frame. MapKit's coordinate conversion, annotations and Core Location all expose that type. There is no documented public API that reads the active MapKit data vendor, regional map version or a GCJ/WGS switch. The native map provider chooses regional rendering automatically. We therefore pass native coordinates unchanged through MapDatum and retain WGS-84 internally and in the existing NMEA protocol. No language, time zone, store region, IP or GPS-region heuristic is used. The explicit Gcj02 helper is retained for independently tagged external data; it is not applied to native taps, searches or fixes.

This follows the public API contract, not a claim to detect the phone's map-data vendor. It cannot certify the behaviour of an undocumented provider conversion on every regional device. Compare real taps, Core Location fixes and Apple Maps on mainland and international devices before accepting regional behaviour; do not alter returned fixes to hide a discrepancy. An untagged imported external coordinate remains ambiguous; GPX/manual input retains the existing WGS-84 contract.

## Live Activity lifecycle and compatibility

The app remains iOS 16.0+. The embedded WidgetKit extension and ActivityKit integration require iOS 16.2+, where ActivityContent.staleDate and ActivityViewContext.isStale are available. iOS 16.0/16.1 retain the full app without Live Activities. Phones without Dynamic Island use the lock-screen presentation. All layouts use SF Symbols and the same four status texts. No APNs server, App Group or new background mode is needed.

Only an explicit foreground start/retry requests an activity, after checking app and system permissions. App foreground/background transitions, identity changes, coordinator changes and valid location observations update the shared snapshot. ActivityKit writes are deduplicated and serialized. Stop, terminal failure and disabled permission end the activity with the final state; reconnection attempts publish their real state. A dismissed activity is not automatically recreated. A process restart ends activities left from the previous process rather than presenting their old success as current confirmation.

An app cannot execute arbitrary updates after iOS suspends or kills it. The activity's success confirmation has the same expiry as the fix; WidgetKit uses its stale flag to remove success when updates stop. This is a system-scheduled stale presentation, not a guaranteed real-time heartbeat. The current background location option continues to control the existing streaming keep-alive. Force termination, user dismissal, system quotas and Live Activities disabled in Settings remain normal system limitations.

## Validation

GitHub Actions builds both SDK 26.2 and SDK 18.5 fallback paths, runs protocol and UI regressions, builds the arm64 unsigned app plus extension and checks their bundle IDs, embedding, deployment target and Live Activity plist support. The public package must contain no imported MFi material. Unit fixtures only exercise decision logic and do not replace production location or accessory data.

Hardware checks still required: import an actual valid MFi identity; confirm manufacturer iap2loc in the real identification exchange; confirm external-source true/false transitions; compare both pins with Apple Maps; start/stop/retry and lock/unlock; revoke identity and system permission; disable/dismiss Live Activities; interrupt/reconnect and terminate/relaunch the process; verify compact/expanded/minimal Island and lock-screen layouts with VoiceOver and light/dark appearance.

## Primary references

- [Native MKUserLocationView style](https://developer.apple.com/documentation/mapkit/mkuserlocationview)
- [MapKit user location and its Core Location source](https://developer.apple.com/documentation/mapkit/mkmapview/showsuserlocation)
- [CLLocationCoordinate2D reference frame](https://developer.apple.com/documentation/corelocation/cllocationcoordinate2d)
- [CLLocation and source information](https://developer.apple.com/documentation/corelocation/cllocation)
- [isProducedByAccessory](https://developer.apple.com/documentation/corelocation/cllocationsourceinformation/isproducedbyaccessory)
- [Displaying live data with Live Activities](https://developer.apple.com/documentation/activitykit/displaying-live-data-with-live-activities)
- [ActivityViewContext.isStale, iOS 16.2+](https://developer.apple.com/documentation/widgetkit/activityviewcontext/isstale)
