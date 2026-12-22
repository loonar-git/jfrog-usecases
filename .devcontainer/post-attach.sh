#!/usr/bin/env bash
# .devcontainer/post-attach.sh — empacota e instala a extensão local .devcontainer/codespace-guide,
# que abre o preview de docs/preparar-maquina.md no passo atual da configuração do Codespaces
# ou nas instruções do app. Roda no attach porque só então a CLI do servidor do VS Code existe
# (Codespaces: ~/.vscode-remote; Dev Containers: ~/.vscode-server). Nunca falha: o guia é só uma ajuda.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 0

src=.devcontainer/codespace-guide
if ! vsix="$(mktemp --suffix=.vsix)"; then
  echo "AVISO: não foi possível criar o pacote temporário do guia." >&2
  exit 0
fi
trap 'rm -f -- "$vsix"' EXIT

if ! extension="$(python3 - "$src" "$vsix" <<'EOF'
import json, sys, zipfile
from pathlib import Path
from xml.sax.saxutils import escape

src, out = Path(sys.argv[1]), sys.argv[2]
pkg = json.loads((src / "package.json").read_text(encoding="utf-8"))
manifest = f"""<?xml version="1.0" encoding="utf-8"?>
<PackageManifest Version="2.0.0" xmlns="http://schemas.microsoft.com/developer/vsx-schema/2011">
  <Metadata>
    <Identity Language="en-US" Id="{pkg['name']}" Version="{pkg['version']}" Publisher="{pkg['publisher']}"/>
    <DisplayName>{escape(pkg['displayName'])}</DisplayName>
    <Description xml:space="preserve">{escape(pkg['description'])}</Description>
    <Properties>
      <Property Id="Microsoft.VisualStudio.Code.Engine" Value="{pkg['engines']['vscode']}"/>
      <Property Id="Microsoft.VisualStudio.Code.ExtensionKind" Value="workspace"/>
    </Properties>
  </Metadata>
  <Installation><InstallationTarget Id="Microsoft.VisualStudio.Code"/></Installation>
  <Dependencies/>
  <Assets>
    <Asset Type="Microsoft.VisualStudio.Code.Manifest" Path="extension/package.json" Addressable="true"/>
  </Assets>
</PackageManifest>
"""
content_types = """<?xml version="1.0" encoding="utf-8"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension=".json" ContentType="application/json"/>
  <Default Extension=".js" ContentType="application/javascript"/>
  <Default Extension=".vsixmanifest" ContentType="text/xml"/>
</Types>
"""
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    z.writestr("[Content_Types].xml", content_types)
    z.writestr("extension.vsixmanifest", manifest)
    for name in ("package.json", "extension.js", "progress.js"):
        z.write(src / name, f"extension/{name}")
print(f"{pkg['publisher']}.{pkg['name']}@{pkg['version']}")
EOF
)"; then
  echo "AVISO: não foi possível empacotar $src." >&2
  exit 0
fi

found=0
for data_dir in "$HOME/.vscode-remote" "$HOME/.vscode-server"; do
  cli=""
  for candidate in "$data_dir"/bin/*/bin/code-server; do
    [ -x "$candidate" ] || continue
    if [ -z "$cli" ] || [ "$candidate" -nt "$cli" ]; then cli="$candidate"; fi
  done
  [ -n "$cli" ] || continue
  found=1
  # Sem isso, a CLI usa ~/.vscode-server por padrão, mesmo quando roda a partir de ~/.vscode-remote.
  export VSCODE_AGENT_FOLDER="$data_dir"

  # O VS Code reformata o package.json e adiciona __metadata durante a instalação.
  installed="$data_dir/extensions/${extension/@/-}"
  if cmp -s "$src/extension.js" "$installed/extension.js" \
    && cmp -s "$src/progress.js" "$installed/progress.js" \
    && jq -es '.[0] == (.[1] | del(.__metadata))' "$src/package.json" "$installed/package.json" >/dev/null \
    && "$cli" --list-extensions --show-versions | grep -Fx "$extension" >/dev/null; then
    continue
  fi

  "$cli" --install-extension "$vsix" --force >/dev/null \
    || echo "AVISO: falha ao instalar a extensão do guia com $cli." >&2
done

[ "$found" = 1 ] || echo "AVISO: CLI do servidor do VS Code não encontrada; a extensão do guia não foi instalada." >&2
exit 0
