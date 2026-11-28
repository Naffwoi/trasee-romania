import { clearHeartbeat, sendHeartbeat } from "#lib/live/live_client.ts";

export interface MapPresenceController {
    onPositionUpdate: (lat: number, lon: number) => void;
    destroy: () => void;
}

export function createMapPresenceController(getSingleTrailId: () => string): MapPresenceController {
    let mapPresencePos: { lat: number; lon: number } | null = null;
    let lastMapHeartbeatAt = 0;

    function maybeSendMapPresenceHeartbeat(force = false) {
        if (!mapPresencePos) return;
        if (typeof document !== "undefined" && document.visibilityState !== "visible") return;
        const now = Date.now();
        if (!force && now - lastMapHeartbeatAt < 40_000) return;
        lastMapHeartbeatAt = now;
        void sendHeartbeat({
            trailId: getSingleTrailId(),
            lat: mapPresencePos.lat,
            lon: mapPresencePos.lon,
            inNavigation: false,
        });
    }

    if (typeof navigator !== "undefined" && navigator.permissions?.query && navigator.geolocation) {
        void navigator.permissions
            .query({ name: "geolocation" })
            .then((perm) => {
                if (perm.state === "granted") {
                    navigator.geolocation.getCurrentPosition(
                        (pos) => {
                            mapPresencePos = {
                                lat: pos.coords.latitude,
                                lon: pos.coords.longitude,
                            };
                            maybeSendMapPresenceHeartbeat(true);
                        },
                        () => {},
                        { enableHighAccuracy: false, maximumAge: 30_000, timeout: 8_000 },
                    );
                }
            })
            .catch(() => {});
    }

    const timer = setInterval(() => {
        maybeSendMapPresenceHeartbeat(false);
    }, 45_000);

    const onPageHide = () => {
        if (mapPresencePos) {
            void clearHeartbeat();
        }
    };
    const onVisibility = () => {
        if (document.visibilityState === "hidden" && mapPresencePos) {
            void clearHeartbeat();
        } else if (document.visibilityState === "visible" && mapPresencePos) {
            maybeSendMapPresenceHeartbeat(true);
        }
    };
    window.addEventListener("pagehide", onPageHide);
    document.addEventListener("visibilitychange", onVisibility);

    return {
        onPositionUpdate(lat: number, lon: number) {
            mapPresencePos = { lat, lon };
            maybeSendMapPresenceHeartbeat(false);
        },
        destroy() {
            clearInterval(timer);
            window.removeEventListener("pagehide", onPageHide);
            document.removeEventListener("visibilitychange", onVisibility);
        },
    };
}
