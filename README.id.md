<p align="center">
  <img src="docs/assets/banner.svg" alt="config-3060: LLM lokal di GPU RTX 3060, disetel untuk Lenovo Legion 5" width="100%">
</p>

<p align="center">
  <a href="README.md">English</a> ·
  <b>Bahasa Indonesia</b> ·
  <a href="README.zh-CN.md">简体中文</a> ·
  <a href="README.es.md">Español</a>
</p>

<p align="center">
  <a href="https://github.com/andikaprasetyaaa/config-3060/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/andikaprasetyaaa/config-3060/actions/workflows/ci.yml/badge.svg"></a>
  <img alt="llama.cpp b12977" src="https://img.shields.io/badge/llama.cpp-b12977-34d399">
  <img alt="Windows, Linux, WSL2" src="https://img.shields.io/badge/runs%20on-Windows%20%7C%20Linux%20%7C%20WSL2-0ea5e9">
  <img alt="GPU: RTX 3060 6/8/12 GB" src="https://img.shields.io/badge/GPU-RTX%203060%206%20%7C%208%20%7C%2012%20GB-76b900">
  <a href="LICENSE"><img alt="Lisensi: Apache-2.0" src="https://img.shields.io/badge/license-Apache--2.0-blue"></a>
</p>

# config-3060

**Jalankan LLM yang mumpuni di RTX 3060, dimulai dari GPU laptop 6 GB di Lenovo Legion 5.**
config-3060 berisi resep yang sudah dihitung dan sebuah launcher satu perintah. Launcher ini mengenali
mesin Anda, termasuk semua generasi Legion 5. Ia memilih pengaturan model yang muat di VRAM dan RAM Anda,
mengunduh bobot GGUF yang diverifikasi SHA-256, lalu menyajikannya lewat **llama.cpp** sebagai
**API yang kompatibel dengan OpenAI**. Berjalan langsung di **Windows** (PowerShell, tanpa WSL atau Docker)
dan di **Linux**, atau lewat Docker.

> **Terinspirasi oleh [club-3090](https://github.com/noonghunna/club-3090)** dan idenya: *slug* yang dikurasi,
> satu perintah untuk menjalankan model, dan angka yang jujur. config-3060 adalah proyek independen dengan kode
> sendiri, dirancang untuk kartu dengan seperempat memori 3090, terutama GPU laptop 6 GB. Proyek ini tidak
> berafiliasi dengan, maupun didukung oleh, club-3090 atau pembuatnya.

> [!IMPORTANT]
> **Status apa adanya (v0.1.0).** Ke-18 slug ditandai 🧪. Pengaturannya berasal dari kartu model,
> llama.cpp b12977, dan kalkulator VRAM di repo ini. **Belum ada satu pun yang diukur di RTX 3060 sungguhan.**
> Semua angka kecepatan dan VRAM di bawah ini adalah *perkiraan* dari [`tools/vram_calc.py`](tools/vram_calc.py),
> bukan hasil benchmark. Jalankan `c3060 bench` dan tambahkan hasilnya ke [`BENCHMARKS.md`](BENCHMARKS.md).
> Hasil ukur pertama akan menggantikan perkiraan ini.

## Kenapa RTX 3060 butuh resep sendiri

- **6 GB itu sempit.** Di 6 GB, selisih 300 MiB menentukan model "muat semua di GPU" atau "sepertiga lebih lambat".
  Profil di sini menyisakan margin 512 MiB, bukan 1 GiB bawaan llama.cpp. Profil juga memakai KV cache q8_0,
  menaruh model embedding di CPU, dan menurunkan `ubatch` bila buffer logits menjadi penentu.
- **Laptop punya perilaku sendiri.** Mode Hybrid atau dGPU, mode daya Lenovo (Fn+Q), batas daya saat
  pakai baterai, dan Dynamic Boost semuanya memengaruhi hasil. `c3060 detect` dan `c3060 tune` memeriksanya untuk Anda.
- **RAM 16 GB adalah batas nyata untuk model besar.** Model mixture-of-experts (MoE) menaruh sebagian
  expert-nya di RAM. Katalog hanya menawarkan model yang masih menyisakan ruang untuk sistem operasi.
- **Kecepatan RAM berpengaruh.** Legion 5 Gen 7 memakai DDR5-4800 dan Gen 6 memakai DDR4-3200, jadi model MoE
  yang sama berjalan sekitar sepertiga lebih cepat di Gen 7. Profil dan perkiraan di sini memperhitungkannya.

## Pilih jalur Anda

| Anda punya / ingin | Mulai dari sini |
|---|---|
| **Lenovo Legion 5 / 5 Pro** dengan RTX 3060 (Gen 6 2021, Gen 7 2022) | [`docs/LEGION5.md`](docs/LEGION5.md): deteksi, mode Hybrid, mode daya, upgrade RAM |
| **Windows** langsung (tanpa WSL, tanpa Docker) | [`docs/WINDOWS.md`](docs/WINDOWS.md) |
| **Linux** (Ubuntu, Fedora, Arch, …) | [`docs/LINUX.md`](docs/LINUX.md) |
| **WSL2** di Windows | [`docs/WSL2.md`](docs/WSL2.md) |
| RTX 3060 **desktop** 8 GB / 12 GB atau **3060 Ti** | [`docs/HARDWARE.md`](docs/HARDWARE.md) |
| **Baru pertama kali** | [`docs/GETTING_STARTED.md`](docs/GETTING_STARTED.md): dari nol sampai jawaban pertama |
| **Model mana yang cocok?** | [`docs/MODELS.md`](docs/MODELS.md): katalog lengkap dengan perkiraan VRAM dan kecepatan |
| Pakai dari **Open WebUI, VS Code, skrip** | [`docs/INTEGRATIONS.md`](docs/INTEGRATIONS.md) |
| **Lebih cepat atau konteks lebih panjang** | [`docs/TUNING.md`](docs/TUNING.md) dan [`docs/VRAM_MATH.md`](docs/VRAM_MATH.md) |
| **Ada yang rusak** | [`docs/TROUBLESHOOTING.md`](docs/TROUBLESHOOTING.md) dan [`FAQ`](docs/FAQ.md) |

Istilah seperti KV cache, MoE, GGUF, atau ubatch dijelaskan di [`GLOSSARY`](docs/GLOSSARY.md).
Dokumentasi lengkap (bahasa Inggris) ada di [`docs/README.md`](docs/README.md).

## Mulai cepat

Yang dibutuhkan: driver NVIDIA, unduhan llama.cpp sekitar 0,8 GB (atau pakai Docker), dan ruang disk
untuk model pilihan Anda (3,5 GB untuk model bawaan). Python 3 opsional; dipakai oleh `verify`, `bench`, dan `calc`.

**Linux atau WSL2**

```bash
git clone https://github.com/andikaprasetyaaa/config-3060.git && cd config-3060
./c3060 setup      # cek driver, deteksi mesin, tawarkan llama.cpp dan model bawaan
./c3060 launch     # jalankan model terbaik untuk mesin ini di http://127.0.0.1:8060
./c3060 verify     # uji chat, streaming, dan tool call ke server yang berjalan
```

**Windows** (PowerShell atau Command Prompt)

```powershell
git clone https://github.com/andikaprasetyaaa/config-3060.git
cd config-3060
.\c3060.cmd setup
.\c3060.cmd launch
.\c3060.cmd verify
```

Tidak punya git? Unduh [ZIP-nya](https://github.com/andikaprasetyaaa/config-3060/archive/refs/heads/main.zip),
ekstrak, lalu jalankan perintah yang sama di folder itu. `c3060.cmd` tidak terhalang execution policy
PowerShell, jadi tidak ada pengaturan yang perlu diubah.

Setelah itu, coba ajak bicara. Buka **http://127.0.0.1:8060** untuk halaman chat bawaan llama-server, atau panggil API-nya:

```bash
curl http://127.0.0.1:8060/v1/chat/completions -H "Content-Type: application/json" \
  -d '{"model":"qwen3.5-4b/q6k","messages":[{"role":"user","content":"Halo dari Legion saya!"}]}'
```

Klien OpenAI apa pun bisa dipakai dengan `base_url = http://127.0.0.1:8060/v1`. Untuk aplikasi chat lengkap,
jalankan `./c3060 webui` (Open WebUI di Docker) atau lihat [`docs/INTEGRATIONS.md`](docs/INTEGRATIONS.md).

## Yang bisa jalan di Legion 5 (VRAM 6 GB + RAM 16 GB)

Pilihan cepat untuk GPU laptop 6 GB. `./c3060 list` menampilkan model yang muat di mesin *Anda*.
`./c3060 list --pick fast` (atau `vision`, `reasoning`, `bigbrain`, `battery`, …) menyaring berdasarkan kegunaan.

| Anda ingin | Slug | Konteks | Lokasi (perkiraan) | Kecepatan (perkiraan) |
|---|---|---:|---|---:|
| Chat harian, menulis, tool **(bawaan)** | `qwen3.5-4b/q6k` | 64K | seluruhnya di GPU | 44–64 tok/s |
| Model terpintar yang tetap muat di GPU | `qwen3.5-9b/iq4xs` | 24K | seluruhnya di GPU (pas-pasan) | 34–50 tok/s |
| Dokumen panjang | `gemma-4-e4b/qat` | 128K | seluruhnya di GPU | 58–85 tok/s |
| Gambar (screenshot, foto, OCR) | `qwen3.5-4b/q5kxl-vision` | 32K | seluruhnya di GPU | 47–69 tok/s |
| Kecepatan | `lfm2.5-8b-a1b/q4km` | 64K | 0,4 GiB expert di RAM | 93–154 tok/s |
| Penalaran langkah demi langkah | `qwen3.5-4b/q6k-think` · `gpt-oss-20b/mxfp4` | 64K · 32K | GPU · 6,7 GiB expert di RAM | 44–64 · 17–35 tok/s |
| Model terbesar yang masih muat di RAM 16 GB | `qwen3.6-35b-a3b/ud-iq3xxs` | 32K | 7,9 GiB expert di RAM | 35–63 tok/s |
| Pakai baterai atau mode Quiet | `gemma-4-e2b/q4kxl` | 128K | 2,5 GiB di GPU | 92–137 tok/s |
| Autocomplete kode di VS Code (port 8012) | `qwen2.5-coder-1.5b/fim` | 8K | 2,4 GiB di GPU | 86–128 tok/s |
| Embedding untuk RAG (port 8061) | `embeddinggemma-300m/q8` | 2K | hanya CPU | n/a |

Kalau rentang angkanya mencakup Gen 6 dan Gen 7, batas atas berlaku untuk Gen 7 karena RAM-nya lebih cepat.
Pemilik RTX 3060 desktop 12 GB mendapat `qwen3.5-9b/q6k` dengan konteks 128K, seluruhnya di GPU, sebagai bawaan.
[`docs/MODELS.md`](docs/MODELS.md) berisi semua slug untuk semua kartu.

## Cara kerjanya

```mermaid
flowchart LR
  A[profiles/base.env] --> B[profil hardware<br/>dipilih c3060 detect]
  B --> C[hardware.env<br/>hasil deteksi]
  C --> D[slug<br/>models/model/variant.env]
  D --> E[settings.env<br/>c3060 settings set]
  E --> F[shell Anda<br/>override sekali pakai]
  F --> G((llama-server<br/>env LLAMA_ARG_*))
```

- Sebuah **slug** seperti `qwen3.5-4b/q6k` adalah satu file: `models/qwen3.5-4b/q6k.env`. File ini menyebut
  file GGUF-nya (dikunci ke satu commit Hugging Face, lengkap dengan ukuran dan SHA-256) dan menyimpan
  pengaturan llama-server sebagai variabel `LLAMA_ARG_*` yang dibaca langsung oleh llama-server.
- Pengaturan **berlapis**: bawaan global, lalu profil hardware, lalu hasil `detect`, lalu slug,
  lalu pengaturan yang Anda simpan, lalu shell. Lapisan yang lebih belakang menang.
  `./c3060 config <slug>` menampilkan setiap nilai beserta asalnya.
- Apa pun yang dibiarkan terbuka oleh slug, misalnya jumlah layer di GPU atau expert MoE mana yang tinggal
  di RAM, diatur oleh **`--fit`** milik llama.cpp sesuai VRAM yang benar-benar kosong saat model dimulai.
- Dua engine menjalankan pengaturan yang sama. Engine **native** adalah build CUDA resmi llama.cpp b12977,
  dipasang dengan `c3060 install`. Engine **Docker** adalah image resmi
  `ghcr.io/ggml-org/llama.cpp:server-cuda12-v1.1.1`. Bila keduanya tersedia, build native yang dipakai;
  `--docker` memilih image.

Detail: [`docs/SLUGS.md`](docs/SLUGS.md) (format slug, menambah model) · [`docs/VRAM_MATH.md`](docs/VRAM_MATH.md) (cara menghitung perkiraan).

## Perintah

| Perintah | Fungsinya |
|---|---|
| `setup` | Cek driver, deteksi mesin, lalu tawarkan pemasangan llama.cpp dan unduhan model bawaan |
| `detect` | Mengenali GPU, generasi Legion, RAM, dan status daya, lalu memilih profil hardware |
| `list [--all] [--pick P]` | Katalog, disaring sesuai GPU dan RAM ini |
| `show <slug>` | Penjelasan slug, file dan pengaturannya, serta perkiraan VRAM dan kecepatan |
| `download <slug>…` | Mengunduh dari Hugging Face. Bisa dilanjutkan dan dicek SHA-256 |
| `launch [slug]` | Menjalankan model. Menerima `--ctx`, `--port`, `--set KEY=VALUE`, `--native/--docker`, `--dry-run` |
| `verify [--long]` | Menguji server yang berjalan: chat, streaming, dan tool call, plus vision, FIM, atau embedding |
| `status` / `logs [-f]` | Server, kesiapan, ukuran konteks, serta memori, suhu, dan daya GPU |
| `bench` | Mengukur kecepatan prefill dan generate, lalu mencetak satu baris untuk `BENCHMARKS.md` |
| `router` | Satu endpoint untuk semua model yang sudah diunduh, ditukar sesuai permintaan (satu model di VRAM) |
| `webui [up\|down]` | Open WebUI di http://127.0.0.1:3000 (Docker) |
| `tune [--apply]` | Pemeriksaan laptop: charger, mode daya, mode Hybrid, Dynamic Boost, swap, memori WSL |
| `calc [slug\|--all]` | Memperkirakan VRAM, RAM, dan kecepatan sebelum mengunduh |
| `settings` / `config` | Override yang disimpan, dan tampilan gabungan beserta asal setiap nilai |
| `install [--cuda 12\|13]` | Memasang build CUDA resmi llama.cpp (tanpa Docker) |
| `models` / `rm <slug>` | Isi disk, atau menghapus file sebuah slug |
| `stop [--all]` / `report` | Menghentikan server, atau menulis file diagnostik untuk laporan bug (rahasia disembunyikan) |

Di Linux pakai `./c3060 <perintah>`. Di Windows pakai `.\c3060.cmd <perintah>` atau `.\c3060.ps1 <perintah>`.
Setiap perintah punya `--help`.

## Lokasi file

| | Linux / WSL2 | Windows |
|---|---|---|
| Pengaturan Anda (`settings.env`, `hardware.env`) | `~/.config/config-3060/` | `%APPDATA%\config-3060\` |
| Model dan build llama.cpp | `~/.local/share/config-3060/` | `%LOCALAPPDATA%\config-3060\` |
| Log dan status server | `.run/` di folder ini | `.run\` di folder ini |

Pindahkan model ke disk lain dengan `c3060 settings set C3_MODEL_DIR=/path/ke/disk/besar`.
Tidak ada yang dipasang ke seluruh sistem, jadi menghapus folder-folder tersebut membersihkan config-3060 sepenuhnya.

## Berkontribusi

Kontribusi paling berharga saat ini adalah **hasil ukur**. Jalankan `./c3060 bench` di mesin Anda dan
buka pull request berisi baris yang dicetaknya. Profil Legion 6 GB, desktop 8 GB dan 12 GB, maupun 3060 Ti
semuanya dibutuhkan. Slug baru, perbaikan untuk merek laptop lain, dan terjemahan juga diterima.
Lihat [`CONTRIBUTING.md`](CONTRIBUTING.md).

## Kredit

- **Terinspirasi oleh [club-3090](https://github.com/noonghunna/club-3090)** karya noonghunna: slug, satu perintah
  untuk menjalankan, dan angka hasil ukur alih-alih tebakan. config-3060 adalah proyek terpisah dengan kode sendiri
  dan tidak berafiliasi dengan club-3090.
- [llama.cpp](https://github.com/ggml-org/llama.cpp) (ggml-org), yang mengerjakan semua pekerjaan sebenarnya.
  `--fit`, mode router, dan variabel `LLAMA_ARG_*`-nya membuat launcher untuk VRAM kecil jadi sederhana.
- Bobot model berasal dari pembuat dan quantizer-nya: Qwen, Google (Gemma), OpenAI (gpt-oss),
  Liquid AI (LFM), [Unsloth](https://huggingface.co/unsloth), dan [ggml-org](https://huggingface.co/ggml-org).
  Setiap model memakai lisensinya sendiri, tercantum di [`docs/MODELS.md`](docs/MODELS.md).
- [Open WebUI](https://github.com/open-webui/open-webui) untuk antarmuka chat opsional.

## Lisensi

Kode dan dokumentasi di repo ini memakai [Apache License 2.0](LICENSE). Bobot model bukan bagian dari repo ini.
Bobot diunduh dari Hugging Face dengan lisensinya masing-masing.

*Tidak berafiliasi dengan NVIDIA, Lenovo, atau vendor model mana pun. RTX, GeForce, Legion, dan nama lain
adalah merek dagang pemiliknya dan dipakai di sini hanya untuk menyebut hardware yang dituju.*
