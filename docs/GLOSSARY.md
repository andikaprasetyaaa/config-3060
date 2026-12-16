# Glossary

**Active parameters.** In an MoE model, the parameters actually used for one token, for example ~3B of
Qwen3.6-35B-A3B's 35B. Decode speed depends on these, not on the total.

**Alias.** The model name a server answers to. config-3060 uses the slug name, for example `qwen3.5-4b/q6k`.

**Bandwidth (memory bandwidth).** How many bytes per second the GPU (or CPU) can read from its memory: 336 GB/s for the
RTX 3060 Laptop GPU, and 51–77 GB/s for laptop dual-channel RAM. It sets generation speed.

**Batch / ubatch.** How many prompt tokens llama.cpp processes at once. `batch` is the logical size (2048) and `ubatch`
the physical one (512). VRAM is allocated for the ubatch, so a smaller ubatch saves VRAM and costs some prefill speed.

**Context (n_ctx).** How many tokens the model can see at once: prompt, history and answer together. 64K ≈ 50,000
English words.

**CUDA.** NVIDIA's GPU computing platform. llama.cpp's CUDA backend runs the model on the RTX GPU.

**Decode (generation).** Producing the answer, one token at a time. It is memory-bandwidth-bound and measured in tokens
per second (tok/s, `tg` in benchmarks).

**Dense model.** A model that uses all its weights for every token, unlike an MoE model.

**Dual channel.** Two RAM modules working in parallel, which doubles RAM bandwidth compared with one module.

**Dynamic Boost.** A laptop feature that shifts power from the CPU to the GPU when the GPU is busy.

**Embedding.** A vector of numbers that represents a text's meaning. It is used to find similar texts (search, RAG).
It is served on `/v1/embeddings`.

**Expert / MoE (mixture of experts).** A model whose feed-forward layers are split into many "experts", of which only a
few run per token. The experts can live in system RAM while attention runs on the GPU, which is how 20–35B models run on
6 GB cards.

**FIM (fill-in-the-middle).** Code completion that sees the code before and after the cursor. It is served on `/infill`.

**`--fit`.** llama.cpp's automatic placement. It measures free VRAM at start-up and decides how many layers, or which
experts, go to the GPU, keeping `LLAMA_ARG_FIT_TARGET` MiB spare.

**Flash attention.** A faster, memory-saving attention algorithm. It is required for a quantized V cache, and on in every
profile.

**GGUF.** llama.cpp's model file format: weights plus metadata in one file. The quantization type is in the file name
(`Q6_K`, `IQ4_XS`, …).

**Hybrid mode (Optimus).** A laptop mode where the integrated GPU drives the screen and the RTX GPU only computes. It is
best for LLMs. The **MUX switch** toggles between it and dGPU-only mode.

**Jinja / chat template.** The template that turns a list of messages into the exact text a model expects. llama-server
reads it from the GGUF (`LLAMA_ARG_JINJA=true`).

**KV cache.** The attention keys and values of every token in the context, kept so they are not recomputed. Its size
grows with context and is the main VRAM cost after the weights. `q8_0` stores it at about half the size of `f16`.

**llama-server.** llama.cpp's HTTP server: an OpenAI-compatible API plus a built-in chat page.

**`LLAMA_ARG_*`.** Environment variables that llama-server reads as its command-line flags: `LLAMA_ARG_CTX_SIZE` is
`--ctx-size`. config-3060's settings are made of them.

**mmproj.** The multimodal projector: the vision (or audio) encoder file that lets a model read images.

**Offload.** Putting part of a model on the GPU (GPU offload) or keeping part in system RAM (CPU offload).

**Prefill (prompt processing).** Reading the whole prompt before the first answer token. It is compute-bound and
measured in tokens per second (`pp` in benchmarks).

**Profile (hardware profile).** A file in `profiles/hardware/` with the settings for one kind of GPU or laptop. It is
picked by `c3060 detect`.

**Quantization (quant).** Storing weights with fewer bits: Q8_0 ≈ 8.5 bits, Q6_K ≈ 6.6, Q4_K_M ≈ 4.8, IQ4_XS ≈ 4.25,
IQ3_XXS ≈ 3.1. Fewer bits mean a smaller, faster model with some quality loss. "UD" (Unsloth Dynamic) quants keep
sensitive tensors at higher precision. "QAT" checkpoints were trained to be quantized.

**RAG (retrieval-augmented generation).** Answering from your documents: embed them, retrieve the relevant passages, and
give those to the model.

**Router.** llama-server's multi-model mode: one endpoint, many models, loaded on demand (`c3060 router`).

**Sliding-window attention (SWA).** Layers that only attend to the last N tokens. Their KV cache does not grow with the
context, which is why Gemma 4 handles 128K on 6 GB.

**Slug.** One catalog entry, `<model>/<variant>`: a GGUF file plus the settings to run it (`models/<model>/<variant>.env`).

**Sysmem Fallback (Windows).** A driver feature that spills GPU memory into system RAM when VRAM is full. It is slow for
LLMs, so turn it off for llama-server.

**Thinking / reasoning.** Models that write out their reasoning before answering. llama-server returns it in
`reasoning_content`.

**Token.** The unit models read and write, about ¾ of an English word on average.

**VRAM.** The GPU's own memory: 6 GB on the RTX 3060 Laptop GPU. Everything on the GPU (weights, KV cache, buffers)
must fit in it.
