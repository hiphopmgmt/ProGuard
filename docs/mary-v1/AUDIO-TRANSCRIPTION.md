# Mary · Portuguese audio transcription

The ERP media POST and the WhatsApp audio worker support a CPU-only backend. The web route requires an authenticated member, role checks, MFA where applicable, consent, privacy approval and a media budget reservation. Attachments do not execute commands. The reviewer can select editable sections of up to 2,000 characters. Only a separate send submits text to the ERP, subject to the staff history policy. Check dates, amounts and names against the original recording.

The WhatsApp worker retains the Meta account/recipient checks, bounded download, SHA-256 verification and database lease/finish contract. Local mode claims one audio job per run. Meta connectivity is still required to retrieve real voice notes. The existing database controls privacy, retention, context and outbound eligibility. No change to sending permissions, Instagram ingestion or demo routes.

## CPU host

Use a Linux host with Node 22+, FFmpeg, the whisper.cpp CLI and a multilingual model installed ahead of time. The native programs must be available **inside** each enabled runtime. The stock API Docker image and managed serverless hosts do not include them. Do not put binaries or weights in the public web directory. A read-only deployment needs writable private temporary storage for the FFmpeg MP4 seek cache. The helpers do not save audio or transcripts to application files.

For a reproducible local build with Git, CMake, a C++ compiler and curl, run in a new working directory on a development host:

```sh
git clone --depth 1 --branch v1.7.6 https://github.com/ggml-org/whisper.cpp.git source
test "$(git -C source rev-parse HEAD)" = a8d002cfd879315632a579e73f0148d06959de36 || exit 1
cmake -S source -B out -DCMAKE_BUILD_TYPE=Release -DWHISPER_BUILD_TESTS=OFF -DGGML_NATIVE=OFF
cmake --build out --target whisper-cli -j2
curl -fL https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base-q5_1.bin -o base.bin
echo '422f1ae452ade6f30a004d7e5c6a43195e4433bc370bf23fac9cc591f01a8898  base.bin' | sha256sum -c - || exit 1
export MARY_FFMPEG_BIN="$(command -v ffmpeg)"
export MARY_WHISPER_BIN="$PWD/out/bin/whisper-cli"
export MARY_WHISPER_MODEL="$PWD/base.bin"
export MARY_TRANSCRIPTION_BACKEND=local
```

Keep the compiled libraries with the binary. Configure the absolute paths in the trusted environment of each enabled runtime. No model download occurs at request time. Review native dependencies and run with unprivileged accounts and resource limits before release. Local mode uses compute and storage but does not call a transcription provider or silently fall back on failure. An absent backend setting preserves the existing external path. Disable the relevant feature flags before removing local configuration to prevent switching to a paid provider.

- ERP requires MARY_MULTIMODAL_ENABLED and MARY_MULTIMODAL_PRIVACY_APPROVED plus user consent. MARY_MEDIA_DAILY_LIMIT is enforced even locally. Web uploads are limited to 3.5 MB. New recordings stop after approximately two minutes.
- WhatsApp requires MARY_INBOUND_WORKER_ENABLED, MARY_WHATSAPP_AUDIO_ENABLED, existing Supabase worker access, authorized Meta settings and database eligibility. The worker accepts up to 8 MiB and a 4,000-character transcript. Do not turn on outbound delivery to test transcription.
- Both local paths reject audio over 120 seconds. One local inference runs at a time per process, with eight seconds for decoding and 35 seconds for inference. A slow host can time out sooner than the duration limit. The current web review limit is 12,000 characters. Silent and malformed inputs return errors. Speech recognition is probabilistic.

## Checks

Run the standard repository tests and both builds. With the local environment above, copy tests/integration/mary-audio-local.mjs to a temporary directory containing esbuild. From the repository root, run that copy with a synthetic Portuguese WAV as its first argument. The expected phrase is “Bom dia. Eu quero fazer uma reserva para amanhã às dez horas.” The test uses the real model, a stub ERP authorization/ledger and a simulated Meta download/lease, without remote requests. It checks consent, silence, malformed input, duration, review-only results and the WhatsApp transcript. The Chromium integration in mary-chat-browser.mjs uses a fake microphone and mocked responses to check opt-in and long transcript review.

Local reference run used a synthetic Brazilian Portuguese Piper voice (faber medium). WAV, WebM and Ogg/Opus preserved the requested day and hour. With MP3 and M4A, “amanhã” became “manhã” in this sample. This is a smoke test, not a measured accuracy rate. Verify with representative authorized recordings before rollout.
