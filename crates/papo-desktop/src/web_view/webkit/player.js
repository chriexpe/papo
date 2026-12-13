// Runs at document start in each frame, in Papo's own content world (`media`), wrapped as
// `((initialMute) => { … })(true|false)`: says whether the frame's audio and video sound, and
// mutes them while Papo asks (`papoSetPlayerMuted`), giving back each one's own mute after.
const frame = String(Math.random()).slice(2);
const send = (event, value = false) =>
    window.webkit.messageHandlers.papoPlayer.postMessage([event, frame, value]);

let forcedMute = initialMute;
let sounding = false;
const previousMute = new WeakMap();

const media = () => document.querySelectorAll("audio,video");
function updateSound() {
    const audible = Array.from(media()).some(element =>
        !element.paused && !element.ended && !element.muted && element.volume > 0);
    if (audible !== sounding) {
        sounding = audible;
        send("sound", audible);
    }
}
function applyMute(element) {
    if (forcedMute) {
        if (!previousMute.has(element)) previousMute.set(element, element.muted);
        if (!element.muted) element.muted = true;
    } else if (previousMute.has(element)) {
        element.muted = previousMute.get(element);
        previousMute.delete(element);
    }
}
Object.defineProperty(globalThis, "papoSetPlayerMuted", {
    value(muted) {
        forcedMute = muted;
        media().forEach(applyMute);
        updateSound();
    }
});
for (const name of ["play", "playing", "pause", "ended", "volumechange", "loadedmetadata", "emptied"]) {
    document.addEventListener(name, event => {
        if (event.target instanceof HTMLMediaElement) {
            applyMute(event.target);
            updateSound();
        }
    }, true);
}
window.addEventListener("pagehide", () => send("unload"));
window.addEventListener("pageshow", () => {
    send("frame");
    sounding = false;
    updateSound();
});
send("frame");
