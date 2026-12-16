<p align="center">
  <img src="docs/assets/banner.svg" alt="config-3060: LLM locales en GPU RTX 3060, ajustados para el Lenovo Legion 5" width="100%">
</p>

<p align="center">
  <a href="README.md">English</a> ·
  <a href="README.id.md">Bahasa Indonesia</a> ·
  <a href="README.zh-CN.md">简体中文</a> ·
  <b>Español</b>
</p>

<p align="center">
  <a href="https://github.com/andikaprasetyaaa/config-3060/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/andikaprasetyaaa/config-3060/actions/workflows/ci.yml/badge.svg"></a>
  <img alt="llama.cpp b12977" src="https://img.shields.io/badge/llama.cpp-b12977-34d399">
  <img alt="Windows, Linux, WSL2" src="https://img.shields.io/badge/runs%20on-Windows%20%7C%20Linux%20%7C%20WSL2-0ea5e9">
  <img alt="GPU: RTX 3060 6/8/12 GB" src="https://img.shields.io/badge/GPU-RTX%203060%206%20%7C%208%20%7C%2012%20GB-76b900">
  <a href="LICENSE"><img alt="Licencia: Apache-2.0" src="https://img.shields.io/badge/license-Apache--2.0-blue"></a>
</p>

# config-3060

**Ejecuta LLM capaces en una RTX 3060, empezando por la GPU de portátil de 6 GB del Lenovo Legion 5.**
config-3060 reúne recetas verificadas con cálculos y un lanzador de un solo comando. Detecta tu equipo,
incluida cada generación del Legion 5. Elige ajustes de modelo que caben en tu VRAM y tu RAM, descarga
pesos GGUF verificados con SHA-256 y los sirve con **llama.cpp** como una **API compatible con OpenAI**.
Funciona de forma nativa en **Windows** (PowerShell, sin WSL ni Docker) y en **Linux**, o con Docker.

> **Inspirado en [club-3090](https://github.com/noonghunna/club-3090)** y su idea de *slugs* seleccionados,
> un comando para arrancar y cifras honestas. config-3060 es un proyecto independiente con código propio, pensado
> para una tarjeta con una cuarta parte de la memoria de una 3090, sobre todo la GPU de portátil de 6 GB.
> No está afiliado a club-3090 ni a sus autores, ni cuenta con su respaldo.

> [!IMPORTANT]
> **Estado real (v0.1.0).** Los 18 slugs están marcados con 🧪. Sus ajustes vienen de las fichas de los modelos,
> de llama.cpp b12977 y de la calculadora de VRAM de este repositorio. **Ninguno se ha medido todavía en una RTX 3060 real.**
> Todas las cifras de velocidad y VRAM de abajo son *estimaciones* de [`tools/vram_calc.py`](tools/vram_calc.py),
> no resultados de benchmark. Ejecuta `c3060 bench` y añade tu fila a [`BENCHMARKS.md`](BENCHMARKS.md).
> Las primeras mediciones reales sustituirán estas estimaciones.

## Por qué una 3060 necesita sus propias recetas

- **6 GB es muy justo.** En 6 GB, 300 MiB desperdiciados deciden entre "todo en la GPU" y "un tercio más lento".
  Los perfiles dejan un margen de 512 MiB en lugar del 1 GiB que llama.cpp usa por defecto. Además usan caché KV q8_0,
  mantienen los modelos de embeddings en la CPU y bajan `ubatch` cuando el búfer de logits marca la diferencia.
- **Los portátiles se comportan distinto.** El modo híbrido frente al modo solo dGPU, los modos de energía de Lenovo (Fn+Q),
  los límites con batería y Dynamic Boost cambian el rendimiento. `c3060 detect` y `c3060 tune` lo comprueban por ti.
- **16 GB de RAM son el límite real para modelos grandes.** Los modelos mixture-of-experts (MoE) dejan parte de sus
  expertos en la RAM. El catálogo solo ofrece lo que aún deja espacio al sistema operativo.
- **La velocidad de la RAM importa.** Un Legion 5 Gen 7 lleva DDR5-4800 y un Gen 6 DDR4-3200, así que el mismo modelo MoE
  va alrededor de un tercio más rápido en Gen 7. Los perfiles y las estimaciones lo tienen en cuenta.

## Elige tu camino

| Tienes / quieres | Empieza aquí |
|---|---|
| **Lenovo Legion 5 / 5 Pro** con RTX 3060 (Gen 6 de 2021, Gen 7 de 2022) | [`docs/LEGION5.md`](docs/LEGION5.md): detección, modo híbrido, modos de energía, ampliar la RAM |
| **Windows** nativo (sin WSL ni Docker) | [`docs/WINDOWS.md`](docs/WINDOWS.md) |
| **Linux** (Ubuntu, Fedora, Arch…) | [`docs/LINUX.md`](docs/LINUX.md) |
| **WSL2** en Windows | [`docs/WSL2.md`](docs/WSL2.md) |
| Una RTX 3060 de **sobremesa** de 8 GB / 12 GB o una **3060 Ti** | [`docs/HARDWARE.md`](docs/HARDWARE.md) |
| **Primera vez** | [`docs/GETTING_STARTED.md`](docs/GETTING_STARTED.md): de cero a la primera respuesta |
| **¿Qué modelo?** | [`docs/MODELS.md`](docs/MODELS.md): el catálogo con estimaciones de VRAM y velocidad por tarjeta |
| Usarlo desde **Open WebUI, VS Code o scripts** | [`docs/INTEGRATIONS.md`](docs/INTEGRATIONS.md) |
| **Más velocidad o más contexto** | [`docs/TUNING.md`](docs/TUNING.md) y [`docs/VRAM_MATH.md`](docs/VRAM_MATH.md) |
| **Algo falla** | [`docs/TROUBLESHOOTING.md`](docs/TROUBLESHOOTING.md) y las [`FAQ`](docs/FAQ.md) |

Términos como caché KV, MoE, GGUF o ubatch se explican en el [`GLOSSARY`](docs/GLOSSARY.md).
El índice completo de la documentación (en inglés) está en [`docs/README.md`](docs/README.md).

## Inicio rápido

Necesitas un driver de NVIDIA, una descarga de unos 0,8 GB para llama.cpp (o Docker en su lugar) y espacio para el
modelo que elijas (3,5 GB el predeterminado). Python 3 es opcional; lo usan `verify`, `bench` y `calc`.

**Linux o WSL2**

```bash
git clone https://github.com/andikaprasetyaaa/config-3060.git && cd config-3060
./c3060 setup      # revisa el driver, detecta el equipo y ofrece llama.cpp y el modelo predeterminado
./c3060 launch     # arranca el mejor modelo para este equipo en http://127.0.0.1:8060
./c3060 verify     # prueba chat, streaming y una llamada a herramienta contra el servidor
```

**Windows** (PowerShell o Símbolo del sistema)

```powershell
git clone https://github.com/andikaprasetyaaa/config-3060.git
cd config-3060
.\c3060.cmd setup
.\c3060.cmd launch
.\c3060.cmd verify
```

¿No tienes git? Descarga el [ZIP](https://github.com/andikaprasetyaaa/config-3060/archive/refs/heads/main.zip),
descomprímelo y ejecuta los mismos comandos en esa carpeta. `c3060.cmd` no se ve afectado por la política de ejecución
de PowerShell, así que no hay que cambiar ninguna configuración.

Después, habla con él. Abre **http://127.0.0.1:8060** para usar la página de chat integrada de llama-server, o llama a la API:

```bash
curl http://127.0.0.1:8060/v1/chat/completions -H "Content-Type: application/json" \
  -d '{"model":"qwen3.5-4b/q6k","messages":[{"role":"user","content":"¡Hola desde mi Legion!"}]}'
```

Cualquier cliente de OpenAI funciona con `base_url = http://127.0.0.1:8060/v1`. Para una aplicación de chat completa,
ejecuta `./c3060 webui` (Open WebUI en Docker) o consulta [`docs/INTEGRATIONS.md`](docs/INTEGRATIONS.md).

## Qué funciona en un Legion 5 (6 GB de VRAM + 16 GB de RAM)

Recomendaciones para la GPU de portátil de 6 GB. `./c3060 list` muestra lo que cabe en *tu* equipo, y
`./c3060 list --pick fast` (o `vision`, `reasoning`, `bigbrain`, `battery`…) filtra por uso.

| Quieres | Slug | Contexto | Dónde se ejecuta (estimación) | Generación (estimación) |
|---|---|---:|---|---:|
| Chat diario, redacción, herramientas **(predeterminado)** | `qwen3.5-4b/q6k` | 64K | todo en la GPU | 44–64 tok/s |
| El modelo más listo que sigue cabiendo en la GPU | `qwen3.5-9b/iq4xs` | 24K | todo en la GPU (justo) | 34–50 tok/s |
| Documentos largos | `gemma-4-e4b/qat` | 128K | todo en la GPU | 58–85 tok/s |
| Imágenes (capturas, fotos, OCR) | `qwen3.5-4b/q5kxl-vision` | 32K | todo en la GPU | 47–69 tok/s |
| Velocidad | `lfm2.5-8b-a1b/q4km` | 64K | 0,4 GiB de expertos en RAM | 93–154 tok/s |
| Razonamiento paso a paso | `qwen3.5-4b/q6k-think` · `gpt-oss-20b/mxfp4` | 64K · 32K | GPU · 6,7 GiB de expertos en RAM | 44–64 · 17–35 tok/s |
| El modelo más grande que permiten 16 GB de RAM | `qwen3.6-35b-a3b/ud-iq3xxs` | 32K | 7,9 GiB de expertos en RAM | 35–63 tok/s |
| Con batería o en modo silencioso | `gemma-4-e2b/q4kxl` | 128K | 2,5 GiB en la GPU | 92–137 tok/s |
| Autocompletado de código en VS Code (puerto 8012) | `qwen2.5-coder-1.5b/fim` | 8K | 2,4 GiB en la GPU | 86–128 tok/s |
| Embeddings para RAG (puerto 8061) | `embeddinggemma-300m/q8` | 2K | solo CPU | n/a |

Cuando un rango abarca Gen 6 y Gen 7, el extremo superior corresponde a Gen 7, que tiene la RAM más rápida.
Las RTX 3060 de sobremesa de 12 GB usan por defecto `qwen3.5-9b/q6k` con 128K de contexto, todo en la GPU.
[`docs/MODELS.md`](docs/MODELS.md) tiene todos los slugs para todas las tarjetas.

## Cómo funciona

```mermaid
flowchart LR
  A[profiles/base.env] --> B[perfil de hardware<br/>elegido por c3060 detect]
  B --> C[hardware.env<br/>datos medidos]
  C --> D[slug<br/>models/model/variant.env]
  D --> E[settings.env<br/>c3060 settings set]
  E --> F[tu shell<br/>ajustes puntuales]
  F --> G((llama-server<br/>variables LLAMA_ARG_*))
```

- Un **slug** como `qwen3.5-4b/q6k` es un solo archivo: `models/qwen3.5-4b/q6k.env`. Indica el archivo GGUF
  (fijado a un commit de Hugging Face, con su tamaño y SHA-256) y guarda los ajustes de llama-server como
  variables `LLAMA_ARG_*`, que llama-server lee directamente.
- Los ajustes van **por capas**: los valores globales, luego tu perfil de hardware, luego lo que midió `detect`,
  luego el slug, luego tus ajustes guardados y por último la shell. Las capas posteriores ganan.
  `./c3060 config <slug>` muestra cada valor y de dónde viene.
- Lo que un slug deja abierto, como cuántas capas van a la GPU o qué expertos MoE se quedan en la RAM, lo coloca
  **`--fit`** de llama.cpp según la VRAM realmente libre al arrancar el modelo.
- Dos motores ejecutan los mismos ajustes. El motor **nativo** es la compilación CUDA oficial de llama.cpp b12977,
  que se instala con `c3060 install`. El motor **Docker** es la imagen oficial
  `ghcr.io/ggml-org/llama.cpp:server-cuda12-v1.1.1`. Si ambos están disponibles se usa el nativo,
  y `--docker` elige la imagen.

Detalles: [`docs/SLUGS.md`](docs/SLUGS.md) (formato de slug, añadir un modelo) · [`docs/VRAM_MATH.md`](docs/VRAM_MATH.md) (cómo se calculan las estimaciones).

## Comandos

| Comando | Qué hace |
|---|---|
| `setup` | Revisa el driver, detecta el equipo y luego ofrece instalar llama.cpp y descargar el modelo predeterminado |
| `detect` | Identifica la GPU, la generación del Legion, la RAM y el estado de energía, y elige un perfil de hardware |
| `list [--all] [--pick P]` | El catálogo, filtrado según esta GPU y esta RAM |
| `show <slug>` | Qué es un slug, sus archivos y ajustes, y una estimación de VRAM y velocidad |
| `download <slug>…` | Descarga desde Hugging Face. Se puede reanudar y verifica SHA-256 |
| `launch [slug]` | Arranca un modelo. Acepta `--ctx`, `--port`, `--set KEY=VALUE`, `--native/--docker`, `--dry-run` |
| `verify [--long]` | Prueba el servidor en marcha: chat, streaming y llamadas a herramientas, más visión, FIM o embeddings |
| `status` / `logs [-f]` | Servidores, disponibilidad, tamaño de contexto, y memoria, temperatura y consumo de la GPU |
| `bench` | Mide la velocidad de prefill y de generación e imprime una fila para `BENCHMARKS.md` |
| `router` | Un único endpoint para todos los modelos descargados, que se cambian bajo demanda (uno en VRAM a la vez) |
| `webui [up\|down]` | Open WebUI en http://127.0.0.1:3000 (Docker) |
| `tune [--apply]` | Comprobaciones del portátil: cargador, modo de energía, modo híbrido, Dynamic Boost, swap, memoria de WSL |
| `calc [slug\|--all]` | Estima VRAM, RAM y velocidad antes de descargar |
| `settings` / `config` | Ajustes guardados, y la vista combinada con el origen de cada valor |
| `install [--cuda 12\|13]` | Instala la compilación CUDA oficial de llama.cpp (sin Docker) |
| `models` / `rm <slug>` | Lo que hay en disco, o borrar los archivos de un slug |
| `stop [--all]` / `report` | Detiene servidores, o genera un archivo de diagnóstico para reportar errores (sin secretos) |

En Linux usa `./c3060 <comando>`. En Windows usa `.\c3060.cmd <comando>` o `.\c3060.ps1 <comando>`.
Todos los comandos aceptan `--help`.

## Dónde se guarda todo

| | Linux / WSL2 | Windows |
|---|---|---|
| Tus ajustes (`settings.env`, `hardware.env`) | `~/.config/config-3060/` | `%APPDATA%\config-3060\` |
| Modelos y la compilación de llama.cpp | `~/.local/share/config-3060/` | `%LOCALAPPDATA%\config-3060\` |
| Registros y estado de los servidores | `.run/` en esta carpeta | `.run\` en esta carpeta |

Mueve los modelos a otro disco con `c3060 settings set C3_MODEL_DIR=/ruta/a/disco/grande`.
No se instala nada en el sistema, así que borrar esas carpetas elimina config-3060 por completo.

## Contribuir

Lo más valioso ahora mismo es una **medición**. Ejecuta `./c3060 bench` en tu equipo y abre un pull request
con la fila que imprime. Sirven los perfiles Legion de 6 GB, las de sobremesa de 8 GB y 12 GB, y la 3060 Ti.
También son bienvenidos slugs nuevos, arreglos para otras marcas de portátiles y traducciones.
Consulta [`CONTRIBUTING.md`](CONTRIBUTING.md).

## Créditos

- **Inspirado en [club-3090](https://github.com/noonghunna/club-3090)**, de noonghunna: slugs, arranque con un
  comando y cifras medidas en lugar de suposiciones. config-3060 es un proyecto aparte con código propio y no está
  afiliado a club-3090.
- [llama.cpp](https://github.com/ggml-org/llama.cpp) (ggml-org), que hace todo el trabajo real. Su `--fit`,
  el modo router y las variables `LLAMA_ARG_*` hacen que un lanzador para poca VRAM sea sencillo.
- Los pesos vienen de sus autores y cuantizadores: Qwen, Google (Gemma), OpenAI (gpt-oss),
  Liquid AI (LFM), [Unsloth](https://huggingface.co/unsloth) y [ggml-org](https://huggingface.co/ggml-org).
  Cada modelo conserva su propia licencia, indicada en [`docs/MODELS.md`](docs/MODELS.md).
- [Open WebUI](https://github.com/open-webui/open-webui) por la interfaz de chat opcional.

## Licencia

El código y la documentación de este repositorio están bajo la [Apache License 2.0](LICENSE). Los pesos de los modelos
no forman parte del repositorio. Se descargan de Hugging Face con sus propias licencias.

*Sin afiliación con NVIDIA, Lenovo ni ningún proveedor de modelos. RTX, GeForce, Legion y los demás nombres son
marcas de sus respectivos dueños y se usan aquí solo para indicar a qué hardware va dirigido.*
