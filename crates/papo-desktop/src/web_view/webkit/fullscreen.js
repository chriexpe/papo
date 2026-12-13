// Runs at document start in each frame, in the page's own world (`media`): the provider's full
// screen asks Papo, which opens its viewer when the person pressed for it, instead of WebKit
// taking the window (its element full screen is off).
(() => {
    const ask = () => window.webkit.messageHandlers.papoPlayerFullscreen.postMessage(true);
    for (const name of ["requestFullscreen", "webkitRequestFullscreen", "webkitRequestFullScreen"]) {
        Object.defineProperty(Element.prototype, name, {
            configurable: true,
            writable: true,
            value: name === "requestFullscreen"
                ? () => { ask(); return Promise.resolve(); }
                : ask,
        });
    }
    // Element full screen is off in WebKit, so a player would grey its button out: it is on,
    // as far as the page can tell.
    for (const name of ["fullscreenEnabled", "webkitFullscreenEnabled"]) {
        Object.defineProperty(Document.prototype, name, {
            configurable: true,
            get: () => true,
        });
    }
    for (const name of ["webkitEnterFullscreen", "webkitEnterFullScreen"]) {
        Object.defineProperty(HTMLVideoElement.prototype, name, {
            configurable: true,
            writable: true,
            value: ask,
        });
    }
})();
