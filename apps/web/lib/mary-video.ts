// Browser-only sampling. No video URL or original file leaves the device.
export async function sampleVideo(file: File) {
  if (!["video/mp4", "video/webm"].includes(file.type))
    throw Error("Use vídeo MP4 ou WebM.");
  const video = document.createElement("video");
  video.muted = true;
  video.playsInline = true;
  const url = URL.createObjectURL(file);
  const wait = (event: string) =>
    new Promise<void>((resolve, reject) => {
      const controller = new AbortController();
      const stop = (ok = false) => {
        clearTimeout(timer);
        controller.abort();
        if (ok) resolve();
        else reject(Error("Não foi possível decodificar o vídeo."));
      };
      const timer = setTimeout(stop, 6000);
      video.addEventListener(event, () => stop(true), {
        signal: controller.signal,
      });
      video.addEventListener("error", () => stop(), {
        signal: controller.signal,
      });
    });
  try {
    const ready = wait("loadeddata");
    video.src = url;
    video.load();
    await ready;
    const { duration, videoWidth: w, videoHeight: h } = video;
    if (
      !Number.isFinite(duration) ||
      duration <= 0 ||
      duration > 60 ||
      !w ||
      !h ||
      w * h > 8294400
    )
      throw Error("Use um vídeo de até 60 segundos e resolução máxima de 4K.");
    const canvas = document.createElement("canvas");
    canvas.width = 1536;
    canvas.height = 896;
    const ctx = canvas.getContext("2d");
    if (!ctx) throw Error("Leitura de vídeo indisponível.");
    ctx.fillRect(0, 0, 1536, 896);
    const scale = Math.min(512 / w, 408 / h);
    for (let i = 0; i < 6; i++) {
      const seek = wait("seeked");
      video.currentTime = (duration * (i + 0.5)) / 6;
      await seek;
      const x = (i % 3) * 512,
        y = Math.floor(i / 3) * 448;
      ctx.drawImage(
        video,
        x + (512 - w * scale) / 2,
        y + (408 - h * scale) / 2,
        w * scale,
        h * scale,
      );
      ctx.fillStyle = "#fff";
      ctx.font = "22px sans-serif";
      ctx.fillText(
        "Quadro " + (i + 1) + " · " + video.currentTime.toFixed(2) + " s",
        x + 12,
        y + 436,
      );
    }
    const blob = await new Promise<Blob | null>((done) =>
      canvas.toBlob(done, "image/jpeg", 0.86),
    );
    if (!blob) throw Error("Falha ao preparar os quadros.");
    return new File([blob], "quadros.jpg", { type: "image/jpeg" });
  } finally {
    video.removeAttribute("src");
    video.load();
    URL.revokeObjectURL(url);
  }
}
