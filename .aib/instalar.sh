#!/bin/sh
# Instala o aib que vem neste repositório (pasta .aib), sem baixar nada.
# Roda pelo hook de início de sessão do .claude/settings.json, só nas sessões na nuvem.
# Hooks não passam pelo classificador do modo automático: o Claude nunca precisa instalar o aib.
# Este arquivo é gerenciado: a Action "Atualizar do Segundo Cérebro" traz a versão nova todo dia.
# Numa sessão de agente (AIB_AGENTES no ambiente) ele só instala: a rodada e o envio vêm do pedido da rotina.
set -eu

pasta="$(cd "$(dirname "$0")" && pwd)"
log="$HOME/.aib-instalacao.log"

falhar() {
  echo "Cérebro na Nuvem: $1" >&2
  echo "fim 1 $1" >> "$log"
  exit 0
}

# Ambiente de teste (staging): a variável AIB_ORIGEM do ambiente aponta para outro servidor, e o aib deste
# repositório (o de produção) seria recusado por ele. Nesse caso o gancho baixa o aib dessa origem, como antes.
if [ -n "${AIB_ORIGEM:-}" ]; then
  case "$AIB_ORIGEM" in https://*) ;; *) falhar "AIB_ORIGEM precisa começar com https://" ;; esac
  printf '%s\n' "$AIB_ORIGEM" > "$HOME/.aib-instalacao-origem"
  curl -fsSL "$AIB_ORIGEM/install.sh" | AIB_ORIGEM="$AIB_ORIGEM" sh > "$log" 2>&1 || falhar "a instalação de $AIB_ORIGEM falhou"
  echo "fim 0" >> "$log"
  if [ -z "${AIB_AGENTES:-}" ] && [ -f "$HOME/cerebro/CLAUDE.md" ]; then "$HOME/.aib/bin/aib" pull --rapido || true; fi
  exit 0
fi

printf '%s\n' "repositorio" > "$HOME/.aib-instalacao-origem"

case "$(uname -s)" in Linux) os=linux ;; *) falhar "sistema não suportado: $(uname -s)" ;; esac
case "$(uname -m)" in
  x86_64|amd64) arq=amd64 ;;
  arm64|aarch64) arq=arm64 ;;
  *) falhar "processador não suportado: $(uname -m)" ;;
esac

arquivo="aib-$os-$arq.gz"
[ -f "$pasta/$arquivo" ] || falhar "o repositório não traz o $arquivo"
[ -f "$pasta/checksums" ] || falhar "o repositório não traz o arquivo checksums"

esperado="$(awk -v a="$arquivo" '$2 == a { print $1 }' "$pasta/checksums")"
obtido="$(sha256sum "$pasta/$arquivo" | cut -d' ' -f1)"
[ -n "$esperado" ] && [ "$esperado" = "$obtido" ] || falhar "o $arquivo não confere com o checksums; nada foi instalado"

destino="$HOME/.aib/bin"
mkdir -p "$destino"
gunzip -c "$pasta/$arquivo" > "$destino/aib.novo"
chmod 0755 "$destino/aib.novo"
mv -f "$destino/aib.novo" "$destino/aib"

# AIB_SEM_LINK=1 (como no install.sh) só instala, sem ligar o comando: é o que os testes do aib usam.
if [ "${AIB_SEM_LINK:-}" != 1 ]; then
  for p in /usr/local/bin "$HOME/.local/bin"; do
    if mkdir -p "$p" 2>/dev/null && [ -w "$p" ] && ln -sfn "$destino/aib" "$p/aib" 2>/dev/null; then break; fi
  done
fi

versao="$("$destino/aib" --version 2>/dev/null | awk '{print $NF}')"
echo "aib $versao do repositório em $destino/aib" > "$log"
echo "fim 0" >> "$log"

# Se o cérebro já estiver conectado nesta sessão (e ela não for de um agente), traz as notas mais novas.
if [ -z "${AIB_AGENTES:-}" ] && [ -f "$HOME/cerebro/CLAUDE.md" ]; then "$destino/aib" pull --rapido || true; fi
