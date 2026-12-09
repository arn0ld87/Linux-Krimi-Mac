// Runs the x86 Alpine guest inside the app's hidden web view.
// The page has no UI: bytes of the guest's console go to Swift, lines from Swift go to the guest.
import { V86 } from "./libv86.mjs";

const BLOCK = 4096;
const post = (message) => window.webkit.messageHandlers.guest.postMessage(message);

let emulator = null;
let disk = null;      // the live disk image the emulator writes into
let saved = null;     // what Swift already has on file
let queued = [];
let flushTimer = null;

function base64(bytes) {
    let text = "";
    for (let start = 0; start < bytes.length; start += 0x8000) {
        text += String.fromCharCode.apply(null, bytes.subarray(start, start + 0x8000));
    }
    return btoa(text);
}

function flush() {
    flushTimer = null;
    const joined = new Uint8Array(queued.reduce((sum, part) => sum + part.length, 0));
    let offset = 0;
    for (const part of queued) {
        joined.set(part, offset);
        offset += part.length;
    }
    queued = [];
    post({ type: "output", data: base64(joined) });
}

async function load(name) {
    const response = await fetch(name);
    if (!response.ok) throw new Error(`${name}: HTTP ${response.status}`);
    return response.arrayBuffer();
}

window.guest = {
    async boot(memoryMB) {
        try {
            const [bios, kernel, initrd, image] = await Promise.all(
                ["seabios.bin", "bzImage", "initramfs.cpio.gz", "disk.raw"].map(load));
            disk = image;
            saved = new Uint8Array(image.slice(0));
            emulator = new V86({
                wasm_path: "v86.wasm",
                bios: { buffer: bios },
                bzimage: { buffer: kernel },
                initrd: { buffer: initrd },
                cmdline: "console=hvc0 quiet loglevel=3 panic=-1",
                memory_size: memoryMB * 1024 * 1024,
                hda: { buffer: disk },
                virtio_console: true,
                autostart: true,
                disable_keyboard: true,
                disable_mouse: true,
                disable_speaker: true,
            });
            emulator.add_listener("virtio-console0-output-bytes", (bytes) => {
                queued.push(bytes.slice());
                if (flushTimer === null) flushTimer = setTimeout(flush, 4);
            });
        } catch (error) {
            post({ type: "error", message: String(error) });
        }
    },

    send(line) {
        if (emulator) emulator.bus.send("virtio-console0-input-bytes", new TextEncoder().encode(line));
    },

    // Returns the runs of disk blocks that changed since the last call.
    changes() {
        if (!disk) return [];
        const live = new Uint8Array(disk);
        const liveWords = new Uint32Array(disk);
        const savedWords = new Uint32Array(saved.buffer);
        const wordsPerBlock = BLOCK / 4;
        const runs = [];
        let runStart = -1;
        const close = (end) => {
            if (runStart < 0) return;
            const part = live.subarray(runStart, end);
            runs.push({ offset: runStart, data: base64(part) });
            saved.set(part, runStart);
            runStart = -1;
        };
        for (let block = 0; block * BLOCK < live.length; block++) {
            let changed = false;
            const first = block * wordsPerBlock;
            for (let word = first; word < first + wordsPerBlock; word++) {
                if (liveWords[word] !== savedWords[word]) { changed = true; break; }
            }
            // Keep one message small enough to cross the bridge comfortably.
            if (changed && runStart >= 0 && block * BLOCK - runStart >= 1024 * 1024) close(block * BLOCK);
            if (changed && runStart < 0) runStart = block * BLOCK;
            if (!changed) close(block * BLOCK);
        }
        close(live.length);
        return runs;
    },
};

post({ type: "loaded" });
