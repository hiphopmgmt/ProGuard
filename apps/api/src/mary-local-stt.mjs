// Server-only, explicitly selected CPU backend. No shell or remote fallback. FFmpeg uses a transient seek cache for MP4.
import { execFile } from "node:child_process";
import { accessSync, constants, statSync } from "node:fs";
import { isAbsolute } from "node:path";

const demuxers = new Map([
  ["audio/ogg", "ogg"],
  ["audio/webm", "matroska"],
  ["audio/mp4", "mov"],
  ["audio/wav", "wav"],
  ["audio/mpeg", "mp3"],
]);
const bytesPerSecond = 32000;
const maximum = 120 * bytesPerSecond;
let busy = false;
export function localReady(env) {
  if (env.MARY_TRANSCRIPTION_BACKEND !== "local") return false;
  try {
    for (const [path, permission] of [
      [env.MARY_FFMPEG_BIN, constants.X_OK],
      [env.MARY_WHISPER_BIN, constants.X_OK],
      [env.MARY_WHISPER_MODEL, constants.R_OK],
    ]) {
      if (!path || !isAbsolute(path) || !statSync(path).isFile()) return false;
      accessSync(path, permission);
    }
    return true;
  } catch {
    return false;
  }
}
function pipe(binary, args, input, timeout, maxBuffer) {
  return new Promise((resolve, reject) => {
    const child = execFile(
      binary,
      args,
      {
        timeout,
        maxBuffer,
        encoding: "buffer",
        killSignal: "SIGKILL",
        env: { LANG: "C", OMP_NUM_THREADS: "2" },
      },
      (error, out) =>
        error ? reject(Error("Audio processing failed")) : resolve(out),
    );
    child.stdin.on("error", () => child.kill("SIGKILL"));
    child.stdin.end(input);
  });
}
function wave(pcm) {
  const header = Buffer.alloc(44);
  header.write("RIFF");
  header.writeUInt32LE(36 + pcm.length, 4);
  header.write("WAVEfmt ", 8);
  header.writeUInt32LE(16, 16);
  header.writeUInt16LE(1, 20);
  header.writeUInt16LE(1, 22);
  header.writeUInt32LE(16000, 24);
  header.writeUInt32LE(bytesPerSecond, 28);
  header.writeUInt16LE(2, 32);
  header.writeUInt16LE(16, 34);
  header.write("data", 36);
  header.writeUInt32LE(pcm.length, 40);
  return Buffer.concat([header, pcm]);
}
export async function transcribeLocal(bytes, mime, env) {
  const demux = demuxers.get(mime);
  if (
    !localReady(env) ||
    !demux ||
    !(bytes instanceof Uint8Array) ||
    !bytes.length ||
    bytes.length > 8388608
  )
    throw Error("Invalid audio configuration or input");
  if (busy) throw Object.assign(Error("Transcriber busy"), { code: "busy" });
  busy = true;
  try {
    const pcm = await pipe(
      env.MARY_FFMPEG_BIN,
      [
        "-nostdin",
        "-v",
        "error",
        "-xerror",
        "-protocol_whitelist",
        demux === "mov" ? "cache,pipe" : "pipe",
        "-threads",
        "1",
        "-f",
        demux,
        // Some MP4 encoders put the sample index after the audio data.
        ...(demux === "mov"
          ? ["-read_ahead_limit", "-1", "-i", "cache:pipe:0"]
          : ["-i", "pipe:0"]),
        "-map",
        "0:a:0",
        "-t",
        "121",
        "-ac",
        "1",
        "-ar",
        "16000",
        "-f",
        "s16le",
        "pipe:1",
      ],
      bytes,
      8000,
      maximum + bytesPerSecond + 1024,
    );
    if (pcm.length > maximum)
      throw Object.assign(Error("Audio too long"), { code: "duration" });
    let active = 0;
    for (let i = 0; i + 1 < pcm.length; i += 2)
      if (Math.abs(pcm.readInt16LE(i)) > 100) active++;
    if (pcm.length < 8000 || active < 320)
      throw Object.assign(Error("No speech detected"), { code: "empty" });
    const out = await pipe(
      env.MARY_WHISPER_BIN,
      [
        "-m",
        env.MARY_WHISPER_MODEL,
        "-l",
        "pt",
        "-t",
        "2",
        "-np",
        "-ng",
        // Enable the normal stdout callback for stdin, without writing an output file.
        "-of",
        "unused",
        "-f",
        "-",
      ],
      wave(pcm),
      35000,
      65536,
    );
    const text = out
      .toString("utf8")
      // Keep timestamp decoding active so repeated segments aren't collapsed.
      .replace(/^\s*\[\d+:\d\d:\d\d\.\d{3} --> \d+:\d\d:\d\d\.\d{3}\]\s*/gm, " ")
      .replace(/[\u0000-\u001f\u007f]/g, " ")
      .replace(/\s+/g, " ")
      .trim();
    if (
      !text ||
      text.length > 12000 ||
      !/[\p{L}\d]/u.test(text) ||
      /^\[.*\]$/.test(text)
    )
      throw Object.assign(Error("Empty transcript"), { code: "empty" });
    return text;
  } finally {
    busy = false;
  }
}
