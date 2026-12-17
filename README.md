# Deploy Gemma 4 on ROCm

* Model: [google/gemma-4-12B-it](https://huggingface.co/google/gemma-4-12B-it) ("12B unified", encoder-free, 11.95B params, 48 layers, 256K context)
* Weights used: [google/gemma-4-12B-it-qat-q4_0-gguf](https://huggingface.co/google/gemma-4-12B-it-qat-q4_0-gguf)
* License: Apache-2.0 ([Gemma 4 license](https://ai.google.dev/gemma/docs/gemma_4_license))
* Lab: Google DeepMind

Adjustments

* Inference engine: llama.cpp (mainline, built for `gfx1201`)
* Format: GGUF
* Quantization: `Q4_0` with Quantization-Aware Training (QAT) by Google: near-bf16 quality at 4 bit
* Model size: ~7 GB, fits fully into VRAM together with a 131072-token KV cache
* Modalities: text only (`--no-mmproj`); the model itself also accepts image and audio
* Sampling (model card): `temperature=1.0`, `top_p=0.95`, `top_k=64`
* Thinking: on by default (llama.cpp `--reasoning auto` detects it from the template, output in
  `reasoning_content`); disable per request with `"chat_template_kwargs": {"enable_thinking": false}`
* Port: `50003` (50001/50002 are used by the Bienenelfe deployments)

Why the 12B: the 26B-A4B MoE (14.4 GB) and 31B dense (~19 GB) do not fit
into 16 GB VRAM with a large context and would spill to RAM; the 12B runs
entirely on the GPU.

Hardware

* CPU: AMD Ryzen 9 9950X (16 core / 32 threads)
* System RAM: 64 Gb
* GPU: AMD Radeon RX 9070 XT (16 Gb VRAM), `gfx1201`, ROCm/HIP


## Setup

### `.env` Parameter auslesen

Lese die IDs aus und trage diese in `.env` ein
```bash
getent group video
getent group render
```

Nur die RX 9070 XT verwenden (nicht die iGPU `gfx1036`). UUID und Render-Node auslesen und in `.env` eintragen (`GPU_UUID`, `GPU_RENDER_NODE`):
```bash
# UUID der gfx1201
rocminfo | grep -B1 -A2 'Marketing Name:.*9070' | grep Uuid
# Render-Node der Karte auf PCI 03:00.0
ls -l /dev/dri/by-path/ | grep '03:00.0-render'
```

Checke ob Geräte existieren 
```bash
# AMD compute interface
ls -l /dev/kfd
# GPU device access
ls -l /dev/dri
# läuft ROCm
rocminfo
```

### Podman
Installiere Podman ggf.
```bash
sudo apt update
sudo apt install -y podman podman-compose
``` 
(eventuell muss der User Zugang zu den Groups noch erhalten: `sudo usermod -aG video,render $USER`)


## Build

```bash
# build image (llama.cpp pinned to 38edfd25b; newer: --build-arg LLAMA_CPP_REF=master)
podman-compose build --no-cache

# start container detached (first start downloads ~7 GB into ./cache)
podman-compose up -d

# show runtime logs
podman-compose logs -f gemma4

# enter container into bash console
podman exec -it gemma4 bash
```

Check if it works:

* Open http://localhost:50003
* Run `curl http://localhost:50003/health`
* Watch `watch -n 1 amd-smi monitor` or run `btop`

`--fit` sizes the placement from the VRAM free at container start: if another
model (e.g. `bienenelfe-mini`) occupies the card, layers spill to RAM and
generation gets slower. Check the `load_tensors: offloaded N/49 layers` line
in the logs.

## Smoke test

Measured (thinking off, nothing else on the GPU): ~330 tok/s prompt eval,
~67 tok/s generation, ~9.5 GiB VRAM, ~2 GiB container RAM. With thinking on,
reserve enough `max_tokens` (the prime question below used ~1400 tokens).

```bash
curl -s http://localhost:50003/v1/chat/completions -H 'Content-Type: application/json' -d '{
  "messages": [{"role": "user", "content": "Erkläre in drei Sätzen, was Quantization-Aware Training ist."}],
  "chat_template_kwargs": {"enable_thinking": false},
  "max_tokens": 256
}' | jq -r '.choices[0].message.content, "\n\(.timings.predicted_per_second|floor) tok/s"'
```

With thinking (default):

```bash
curl -s http://localhost:50003/v1/chat/completions -H 'Content-Type: application/json' -d '{
  "messages": [{"role": "user", "content": "Wie viele Primzahlen liegen zwischen 100 und 150?"}],
  "max_tokens": 2048
}' | jq -r '.choices[0].message | "reasoning: \(.reasoning_content // "" | .[:300])\nanswer: \(.content)"'
```
