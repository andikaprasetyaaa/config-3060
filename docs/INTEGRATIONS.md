# Integrations

Every slug runs llama-server, which speaks the **OpenAI API**. Anything that can talk to OpenAI with a custom base URL
can talk to your RTX 3060.

| Endpoint | Use |
|---|---|
| `http://127.0.0.1:8060/` | llama-server's built-in chat page |
| `/v1/chat/completions`, `/v1/completions` | OpenAI chat and text completions, with streaming and tool calls |
| `/v1/models` | What is loaded (in router mode: everything available) |
| `/v1/embeddings` | Embeddings (the `embeddinggemma-300m/q8` slug, port 8061) |
| `/infill` | Fill-in-the-middle code completion (the `qwen2.5-coder-1.5b/fim` slug, port 8012) |
| `/health`, `/props`, `/metrics` | Readiness, server settings, Prometheus metrics |

**Model name:** the slug, for example `qwen3.5-4b/q6k` (`c3060 status` shows it). A single-model server answers whatever
name you send, while the router needs the exact name. **API key:** anything, unless you set `LLAMA_API_KEY`.

## Open WebUI

A full chat interface: conversations, documents (RAG), image upload, and a model picker.

### With Docker

```bash
./c3060 router            # or: ./c3060 launch
./c3060 webui             # → http://127.0.0.1:3000
./c3060 webui down        # stop it (chats are kept in the open-webui volume)
```

`webui` picks the right network setup itself. On Linux with Docker Engine it uses host networking. With Docker
Desktop (Windows, WSL2 integration) it uses `host.docker.internal`. Open WebUI starts without a login screen, since
it is a single-user laptop. Set `WEBUI_AUTH=true` in the environment before `up` if others can reach it. With the
router running, every downloaded model appears in Open WebUI's model picker and loads when you choose it.

For **documents and RAG**, also start the embedding server. Open WebUI is already configured to use it:

```bash
./c3060 launch embeddinggemma-300m/q8     # port 8061, on the CPU: no VRAM used
```

### Without Docker

Open WebUI is also a Python package (it needs Python 3.11):

```bash
uvx --python 3.11 open-webui@latest serve           # with uv
# or
python3.11 -m venv ~/.venvs/openwebui && ~/.venvs/openwebui/bin/pip install open-webui
OPENAI_API_BASE_URL=http://127.0.0.1:8060/v1 OPENAI_API_KEY=none ENABLE_OLLAMA_API=false \
  ~/.venvs/openwebui/bin/open-webui serve            # → http://127.0.0.1:8080
```

On Windows, use `py -3.11 -m venv` and set the same variables with `$env:NAME = "value"`. Or add the connection later
in Open WebUI under *Admin settings → Connections → OpenAI*.

## Python, JavaScript, curl

```python
from openai import OpenAI

client = OpenAI(base_url="http://127.0.0.1:8060/v1", api_key="none")

# streaming
for chunk in client.chat.completions.create(
        model="qwen3.5-4b/q6k", stream=True,
        messages=[{"role": "user", "content": "Write a haiku about VRAM."}]):
    print(chunk.choices[0].delta.content or "", end="", flush=True)

# tool calling
tools = [{"type": "function", "function": {
    "name": "get_weather", "description": "Current weather for a city",
    "parameters": {"type": "object", "properties": {"city": {"type": "string"}}, "required": ["city"]}}}]
r = client.chat.completions.create(model="qwen3.5-4b/q6k", tools=tools,
        messages=[{"role": "user", "content": "Weather in Jakarta?"}])
print(r.choices[0].message.tool_calls)
```

```js
import OpenAI from "openai";
const client = new OpenAI({ baseURL: "http://127.0.0.1:8060/v1", apiKey: "none" });
const r = await client.chat.completions.create({
  model: "qwen3.5-4b/q6k",
  messages: [{ role: "user", content: "Hello!" }],
});
console.log(r.choices[0].message.content);
```

Thinking models return their reasoning separately, in `choices[0].message.reasoning_content`, with the answer in
`content`. LangChain, LlamaIndex, Semantic Kernel and similar libraries work through their "OpenAI-compatible" classes
with `base_url` set.

## Editor autocomplete (VS Code, Vim)

The [llama.vscode](https://marketplace.visualstudio.com/items?itemName=ggml-org.llama-vscode) extension and
[llama.vim](https://github.com/ggml-org/llama.vim) call `/infill` on `127.0.0.1:8012` by default, which is exactly where
the FIM slug listens:

```bash
./c3060 launch qwen2.5-coder-1.5b/fim     # ~2.2 GiB of VRAM, port 8012
```

Install the extension, and completions appear as you type. To also chat from the editor, start a chat model next to it,
launching the FIM server first (see [TUNING.md](TUNING.md#running-two-servers-on-one-gpu)). On 6 GB,
`gemma-4-e2b/q4kxl` fits next to the FIM model entirely on the GPU.

**Continue** (VS Code / JetBrains) can use both servers. Here is an example `config.yaml`; Continue's format changes
between versions, so check its docs:

```yaml
models:
  - name: Local chat (RTX 3060)
    provider: openai
    model: qwen3.5-4b/q6k
    apiBase: http://127.0.0.1:8060/v1
    apiKey: none
    roles: [chat, edit, apply]
  - name: Local autocomplete
    provider: llama.cpp
    model: qwen2.5-coder-1.5b-fim
    apiBase: http://127.0.0.1:8012
    roles: [autocomplete]
```

**Coding agents** (Aider, Cline, OpenCode, …) accept any OpenAI-compatible endpoint, for example
`aider --openai-api-base http://127.0.0.1:8060/v1 --openai-api-key none --model openai/qwen3.5-9b/iq4xs`.
Agents send long prompts and need strong models, so on 6 GB prefer `qwen3.5-9b/iq4xs` or `qwen3.6-35b-a3b/ud-iq3xxs`, and
expect them to be slower and weaker than cloud models.

## Embeddings for RAG and search

```bash
./c3060 launch embeddinggemma-300m/q8
curl http://127.0.0.1:8061/v1/embeddings -H "Content-Type: application/json" \
  -d '{"model":"embeddinggemma-300m","input":["task: search result | query: how much VRAM does a 4B model need?"]}'
```

EmbeddingGemma was trained with task prefixes: `task: search result | query: …` for queries and `title: none | text: …`
for documents. Use them for better retrieval. The slug runs on the CPU on purpose, so the chat model keeps the whole GPU.

## One endpoint for every model: the router

```bash
./c3060 router                    # port 8060: every downloaded chat model
./c3060 router --with-helpers     # also the FIM and embedding models
./c3060 router --dry-run          # show the generated preset file
```

The router is llama-server's own multi-model mode. config-3060 writes a preset with one section per downloaded slug, each
with that slug's fully merged settings, and starts llama-server with `--models-preset` and `--models-max 1`. A request
for a model loads it; with `--max 1`, the previous model is unloaded first, so a 6 GB card is never shared. `/v1/models`
lists everything, and Open WebUI shows it all in its picker. Switching costs a model load, a few seconds from a warm
page cache.

## LAN access

By default every server listens on `127.0.0.1`, this machine only. To use it from a phone, a tablet or another PC:

```bash
./c3060 settings set C3_BIND=0.0.0.0 LLAMA_API_KEY=$(openssl rand -hex 24)
./c3060 stop --all && ./c3060 launch
```

Clients then use `http://<laptop-ip>:8060/v1` with the key as the API key (`Authorization: Bearer …`). Without a key,
anyone on the network could use your GPU, and the launcher warns about that. Allow the port in the firewall
(Windows asks once). Do **not** forward it to the internet. For access away from home, use a VPN such as WireGuard or
Tailscale. On WSL2, see [WSL2.md](WSL2.md#5-reaching-the-server) for LAN access.

## Monitoring

- `./c3060 status` shows the servers, their readiness and context size, and live GPU memory, temperature and power.
- `http://127.0.0.1:8060/metrics` serves Prometheus metrics (tokens per second, queue, KV usage). Every profile enables it.
- `./c3060 logs -f` follows the llama-server log.
