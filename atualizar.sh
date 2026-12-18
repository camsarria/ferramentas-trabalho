#!/usr/bin/env bash
set -euo pipefail

# =============================================================================
# atualizar.sh — Sincroniza os artefactos dist/ mais recentes para downloads/
# e regenera versões, datas, tamanhos e checksums SHA-256 em index.html.
# =============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SIMULADOR_DIST="${SIMULADOR_DIST:-/mnt/disks/hdd2/projetos/simulador-tv/dist}"
DESPISTE_DIST="${DESPISTE_DIST:-/mnt/disks/hdd2/projetos/despiste-digi/dist}"
DOWNLOADS_DIR="$SCRIPT_DIR/downloads"
INDEX_HTML="$SCRIPT_DIR/index.html"

if [[ ! -f "$INDEX_HTML" ]]; then
  echo "ERRO: ficheiro $INDEX_HTML não encontrado." >&2
  exit 1
fi

for cmd in python3 sha256sum cp; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "ERRO: comando obrigatório em falta: $cmd" >&2
    exit 1
  fi
done

SIMULADOR_FILES=(
  "SimuladorTV-extensao-chrome-edge.zip"
  "SimuladorTV.exe"
  "SimuladorTV-linux-x86_64"
  "index.html"
)

DESPISTE_FILES=(
  "AssistenteDespisteDIGI-extensao-chrome-edge.zip"
  "AssistenteDespisteDIGI.exe"
  "AssistenteDespisteDIGI-linux-x86_64"
  "index.html"
)

# 1. Validar origens antes de alterar downloads/
for f in "${SIMULADOR_FILES[@]}"; do
  if [[ ! -f "$SIMULADOR_DIST/$f" ]]; then
    echo "ERRO: ficheiro em falta em $SIMULADOR_DIST: $f" >&2
    exit 1
  fi
done

for f in "${DESPISTE_FILES[@]}"; do
  if [[ ! -f "$DESPISTE_DIST/$f" ]]; then
    echo "ERRO: ficheiro em falta em $DESPISTE_DIST: $f" >&2
    exit 1
  fi
done

# 2. Copiar artefactos preservando timestamps (mtime)
mkdir -p "$DOWNLOADS_DIR/simulador-tv" "$DOWNLOADS_DIR/despiste-digi"

for f in "${SIMULADOR_FILES[@]}"; do
  cp -p "$SIMULADOR_DIST/$f" "$DOWNLOADS_DIR/simulador-tv/$f"
done

for f in "${DESPISTE_FILES[@]}"; do
  cp -p "$DESPISTE_DIST/$f" "$DOWNLOADS_DIR/despiste-digi/$f"
done

# 3. Gerar ficheiros SHA256SUMS.txt (por ferramenta e global)
(
  cd "$DOWNLOADS_DIR/simulador-tv"
  sha256sum "${SIMULADOR_FILES[@]}" > SHA256SUMS.txt
)

(
  cd "$DOWNLOADS_DIR/despiste-digi"
  sha256sum "${DESPISTE_FILES[@]}" > SHA256SUMS.txt
)

(
  cd "$DOWNLOADS_DIR"
  {
    for f in "${SIMULADOR_FILES[@]}"; do
      sha256sum "simulador-tv/$f"
    done
    for f in "${DESPISTE_FILES[@]}"; do
      sha256sum "despiste-digi/$f"
    done
  } > SHA256SUMS.txt
)

# 4. Atualizar versões, datas, tamanhos e SHA-256 em index.html
python3 - "$INDEX_HTML" "$DOWNLOADS_DIR" "$SIMULADOR_DIST" "$DESPISTE_DIST" <<'PYEOF'
import datetime
import hashlib
import json
import os
import re
import sys
import zipfile
from pathlib import Path

index_path = Path(sys.argv[1])
downloads_dir = Path(sys.argv[2])
simulador_dist = Path(sys.argv[3])
despiste_dist = Path(sys.argv[4])

TOOLS = [
    {
        "id": "simulador-tv",
        "label": "Simulador de TVs",
        "src_dist": simulador_dist,
        "dst_dir": downloads_dir / "simulador-tv",
        "files": {
            "ext": "SimuladorTV-extensao-chrome-edge.zip",
            "win": "SimuladorTV.exe",
            "linux": "SimuladorTV-linux-x86_64",
            "html": "index.html",
        },
    },
    {
        "id": "despiste-digi",
        "label": "Assistente de Despiste DIGI",
        "src_dist": despiste_dist,
        "dst_dir": downloads_dir / "despiste-digi",
        "files": {
            "ext": "AssistenteDespisteDIGI-extensao-chrome-edge.zip",
            "win": "AssistenteDespisteDIGI.exe",
            "linux": "AssistenteDespisteDIGI-linux-x86_64",
            "html": "index.html",
        },
    },
]


def fmt_size(num_bytes: int) -> str:
    if num_bytes < 1024:
        return f"{num_bytes} B"
    if num_bytes < 1024 * 1024:
        return f"{round(num_bytes / 1024)} KB"
    mb = num_bytes / (1024 * 1024)
    return f"{mb:.2f} MB".replace(".", ",")


def fmt_mtime(ts: float) -> str:
    return datetime.datetime.fromtimestamp(ts).strftime("%Y-%m-%d %H:%M")


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def read_version(src_dist: Path, zip_path: Path) -> str:
    manifest_file = src_dist / "extensao-chrome-edge" / "manifest.json"
    if manifest_file.is_file():
        try:
            data = json.loads(manifest_file.read_text(encoding="utf-8"))
            ver = str(data.get("version", "")).strip()
            if ver:
                return f"v{ver}" if not ver.startswith("v") else ver
        except Exception:
            pass
    if zip_path.is_file():
        try:
            with zipfile.ZipFile(zip_path, "r") as zf:
                with zf.open("manifest.json") as mf:
                    data = json.loads(mf.read().decode("utf-8"))
                    ver = str(data.get("version", "")).strip()
                    if ver:
                        return f"v{ver}" if not ver.startswith("v") else ver
        except Exception:
            pass
    return "v1.0"


replacements: dict[str, str] = {}
now_str = datetime.datetime.now().strftime("%Y-%m-%d %H:%M")
replacements["GLOBAL_UPDATED"] = now_str

summary_lines = [f"Sincronização concluída em {now_str}"]

for tool in TOOLS:
    tid = tool["id"]
    dst = tool["dst_dir"]
    zip_path = dst / tool["files"]["ext"]
    version = read_version(tool["src_dist"], zip_path)
    replacements[f"{tid}:VERSION"] = version

    newest_mtime = 0.0
    summary_lines.append(f"\n[{tool['label']}] ({version})")

    for kind, fname in tool["files"].items():
        fpath = dst / fname
        st = fpath.stat()
        mtime = st.st_mtime
        if mtime > newest_mtime:
            newest_mtime = mtime
        size_str = fmt_size(st.st_size)
        date_str = fmt_mtime(mtime)
        digest = sha256_file(fpath)

        replacements[f"{tid}:{kind}:SIZE"] = size_str
        replacements[f"{tid}:{kind}:DATE"] = date_str
        replacements[f"{tid}:{kind}:SHA256"] = digest

        summary_lines.append(
            f"  - {fname:<48} {size_str:>8}  {date_str}  {digest[:16]}..."
        )

    replacements[f"{tid}:DATE"] = fmt_mtime(newest_mtime)

html = index_path.read_text(encoding="utf-8")

for key, value in replacements.items():
    pattern = re.compile(
        rf"(<!-- AUTO:{re.escape(key)} -->).*?(<!-- /AUTO:{re.escape(key)} -->)",
        re.DOTALL,
    )
    html, count = pattern.subn(rf"\g<1>{value}\g<2>", html)
    if count == 0:
        raise RuntimeError(f"Marcador em falta no index.html: AUTO:{key}")

tmp_path = index_path.with_suffix(".html.tmp")
tmp_path.write_text(html, encoding="utf-8")
os.replace(tmp_path, index_path)

print("\n".join(summary_lines))
PYEOF
