import { FullscreenControl } from "#lib/vendor/maplibre-fullscreen/fullscreen-control.ts";
import { baseMapStyles } from "#lib/vendor/maplibre-layer-manager/layers.ts";
import type { LayerManager } from "#lib/vendor/maplibre-layer-manager/maplibre-layer-manager.ts";
import { StyleSwitcherControl } from "#lib/vendor/maplibre-style-switcher/style-switcher-control.ts";
import { UserLocationControl } from "#lib/vendor/maplibre-user-location/user-location-control.ts";
import * as M from "maplibre-gl";

class Terrain3DPillControl implements M.IControl {
    private container?: HTMLDivElement;
    private button?: HTMLButtonElement;
    private onToggle: () => void;
    private label: string;
    private active: boolean;

    constructor(label: string, initialActive: boolean, onToggle: () => void) {
        this.label = label;
        this.active = initialActive;
        this.onToggle = onToggle;
    }

    setActive(active: boolean) {
        this.active = active;
        if (this.button) {
            this.button.setAttribute("aria-pressed", String(active));
        }
    }

    onAdd(): HTMLElement {
        this.container = document.createElement("div");
        this.container.className = "maplibregl-ctrl hiiko-3d-ctrl";
        const btn = document.createElement("button");
        btn.type = "button";
        btn.setAttribute("data-testid", "map-3d-btn");
        btn.setAttribute("aria-pressed", String(this.active));
        btn.setAttribute("aria-label", this.label);
        btn.className = "hiiko-3d-pill";
        btn.innerHTML = `<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M21 8a2 2 0 0 0-1-1.73l-7-4a2 2 0 0 0-2 0l-7 4A2 2 0 0 0 3 8v8a2 2 0 0 0 1 1.73l7 4a2 2 0 0 0 2 0l7-4A2 2 0 0 0 21 16Z"/><path d="m3.3 7 8.7 5 8.7-5"/><path d="M12 22V12"/></svg><span>${this.label}</span>`;
        btn.addEventListener("click", () => this.onToggle());
        this.container.appendChild(btn);
        this.button = btn;
        return this.container;
    }

    onRemove(): void {
        this.container?.remove();
        this.container = undefined;
        this.button = undefined;
    }
}

export function createDirectionCaretLoader(getMap: () => M.Map | null | undefined, directionCaretSrc: string) {
    const img = new Image(20, 20);
    const ensureDirectionCaretImage = () => {
        const map = getMap();
        if (!map || !map.style || !img.complete || img.naturalWidth <= 0) return;
        try {
            if (!map.hasImage("direction-caret")) {
                map.addImage("direction-caret", img);
            }
        } catch {
            // Ignore transient style swap race
        }
    };
    img.onload = ensureDirectionCaretImage;
    img.src = directionCaretSrc;
    return ensureDirectionCaretImage;
}

export function attachBaseMapControls(params: {
    map: M.Map;
    layerManager: LayerManager;
    mobileChrome: boolean;
    showTerrain: boolean;
    enable3D: boolean;
    onToggle3D?: () => void;
    label3D?: string;
    showStyleSwitcher: boolean;
    showFullscreen: boolean;
    interactive: boolean;
    fitBounds: "animate" | "instant" | "off";
    scalePosition: M.ControlPosition;
    controlLayout: "legacy" | "canvas";
    unit: "metric" | "imperial";
    labels: {
        locateMe: string;
        followNorthUp: string;
        followHeadingUp: string;
        permissionDenied: string;
        insecureContext: string;
        toggleFullscreen: string;
    };
    onlocationerror?: (message: string) => void;
    onPositionUpdate: (lat: number, lon: number) => void;
    onfullscreen?: () => void;
}): {
    scaleControl: M.ScaleControl;
    geolocateControl?: UserLocationControl;
    terrain3DControl?: Terrain3DPillControl;
} {
    const {
        map,
        layerManager,
        mobileChrome,
        showTerrain,
        enable3D,
        onToggle3D,
        label3D = "3D",
        showStyleSwitcher,
        showFullscreen,
        interactive,
        fitBounds,
        scalePosition,
        controlLayout,
        unit,
        labels,
        onlocationerror,
        onPositionUpdate,
        onfullscreen,
    } = params;

    const switcherControl = new StyleSwitcherControl({
        styles: baseMapStyles,
        onchange: (state) => {
            layerManager.update(JSON.parse(JSON.stringify(state)));
        },
        state: JSON.parse(JSON.stringify(layerManager.state)),
    });

    if (showStyleSwitcher) {
        map.addControl(switcherControl, "top-right");
    }

    let terrain3DControl: Terrain3DPillControl | undefined;
    if (controlLayout === "canvas" && onToggle3D) {
        terrain3DControl = new Terrain3DPillControl(label3D, enable3D, onToggle3D);
        map.addControl(terrain3DControl, "top-right");
    }

    const scaleControl = new M.ScaleControl({ maxWidth: 120, unit });

    let geolocateControl: UserLocationControl | undefined;
    if (interactive) {
        geolocateControl = new UserLocationControl({
            enableHighAccuracy: true,
            animate: fitBounds === "animate",
            onError: onlocationerror,
            onPositionUpdate: (fix) => onPositionUpdate(fix.latitude, fix.longitude),
            labels: {
                locateMe: labels.locateMe,
                followNorthUp: labels.followNorthUp,
                followHeadingUp: labels.followHeadingUp,
                permissionDenied: labels.permissionDenied,
                insecureContext: labels.insecureContext,
            },
        });
    }

    if (controlLayout === "canvas") {
        map.addControl(new M.AttributionControl({ compact: true }), "bottom-left");
        map.addControl(scaleControl, "bottom-left");
        if (geolocateControl) {
            map.addControl(geolocateControl, "bottom-right");
        }
        map.addControl(
            new M.NavigationControl({
                showZoom: true,
                showCompass: false,
                visualizePitch: false,
            }),
            "bottom-right",
        );
    } else {
        map.addControl(
            new M.NavigationControl({
                showZoom: !mobileChrome,
                showCompass: true,
                visualizePitch: showTerrain,
            }),
        );
        map.addControl(scaleControl, scalePosition);
        if (geolocateControl) {
            map.addControl(geolocateControl);
        }
    }

    if (showFullscreen) {
        map.addControl(
            new FullscreenControl(() => {
                onfullscreen?.();
            }, labels.toggleFullscreen),
            "bottom-right",
        );
    }

    return { scaleControl, geolocateControl, terrain3DControl };
}
