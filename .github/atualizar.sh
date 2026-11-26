#!/bin/sh
# Confere e copia para esta cópia o que o repositório público brayansdt/segundo-cerebro-nuvem manda. Roda pela Action
# "Atualizar do Segundo Cérebro" (atualizar.yml), da raiz da cópia:
#   sh .github/atualizar.sh <pasta do público> <arquivo onde anotar os caminhos copiados>
#
# Só copia o que vier assinado com a chave das versões do aib (a pública fica fixa aqui embaixo, a mesma de
# scripts/assinar/pub.txt do aib): o manifesto .aib/modelo começa com "aib-modelo v1 <sequência>" e lista o sha256 de
# cada arquivo gerenciado; .aib/modelo.sig é a assinatura Ed25519 dele. O cabeçalho próprio faz uma assinatura do
# modelo nunca valer como a de uma versão do aib (que começa com "aib-release v1"), nem o contrário. Recusa, sem copiar
# nada: a assinatura que não confere, um manifesto mais velho que o desta cópia, um arquivo que não confere, um arquivo
# do público fora do manifesto, um link e qualquer caminho fora de .claude/ e .aib/.
#
# Como o atualizar.yml, este arquivo nunca se atualiza (ele não está no .github/gerenciados.txt): nasce certo na cópia.
# Por isso as cópias ficam presas a esta chave; trocá-la pede mudar este arquivo em cada cópia.
set -eu

origem="${1:?informe a pasta do repositório público}"
anotar="${2:?informe o arquivo onde anotar os caminhos copiados}"
manifesto=.aib/modelo
chave_publica='-----BEGIN PUBLIC KEY-----
MCowBQYDK2VwAyEAdTQxGL4MQW3iHoofq/XwtZ4RR9Dh7INOVntsPxcvOHk=
-----END PUBLIC KEY-----'

recusar() {
  echo "::error::$1; nada foi copiado" >&2
  exit 1
}

soma() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi
}

# Um caminho relativo seguro: só letras, números, ponto, sublinhado, hífen e barra, sem "..", sem barra dupla, sem
# barra no começo nem no fim.
caminho_seguro() {
  printf '%s\n' "$1" | grep -Eq '^[A-Za-z0-9._-]+(/[A-Za-z0-9._-]+)*$' || return 1
  case "/$1/" in */../*|*/./*) return 1 ;; esac
  return 0
}

# Só se copia para dentro de .claude/ e .aib/ (nunca .github/, .git/ ou a raiz).
gerenciavel() {
  case "$1" in .aib|.aib/*|.claude/*) return 0 ;; *) return 1 ;; esac
}

command -v openssl >/dev/null 2>&1 || recusar "sem o openssl, não dá para conferir a assinatura"
[ -f "$origem/$manifesto" ] && [ ! -L "$origem/$manifesto" ] && [ -f "$origem/$manifesto.sig" ] ||
  recusar "o repositório público não traz o $manifesto assinado"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
printf '%s\n' "$chave_publica" > "$tmp/publica.pem"
tr -d '\r\n' < "$origem/$manifesto.sig" | base64 -d > "$tmp/assinatura" 2>/dev/null || recusar "a assinatura do $manifesto não é base64"
openssl pkeyutl -verify -pubin -inkey "$tmp/publica.pem" -rawin -in "$origem/$manifesto" -sigfile "$tmp/assinatura" >/dev/null 2>&1 ||
  recusar "a assinatura do $manifesto não confere com a chave das versões do aib"

# A partir daqui o manifesto é do dono da chave. A sequência só sobe: um manifesto velho (e bem assinado) traria de
# volta um aib ou um gancho antigo.
cabecalho="$(head -n 1 "$origem/$manifesto")"
case "$cabecalho" in "aib-modelo v1 "*) ;; *) recusar "o $manifesto não começa com aib-modelo v1" ;; esac
sequencia="${cabecalho#aib-modelo v1 }"
case "$sequencia" in '' | *[!0-9]*) recusar "a sequência do $manifesto não é um número" ;; esac
if [ -f "$manifesto" ]; then
  atual="$(head -n 1 "$manifesto")"
  atual="${atual#aib-modelo v1 }"
  case "$atual" in '' | *[!0-9]*) atual=0 ;; esac
  [ "$sequencia" -ge "$atual" ] || recusar "o manifesto do público ($sequencia) é mais velho que o desta cópia ($atual)"
  if [ "$sequencia" -eq "$atual" ] && ! cmp -s "$manifesto" "$origem/$manifesto"; then
    recusar "o manifesto do público tem a mesma sequência que o desta cópia ($atual) e outro conteúdo"
  fi
fi

# As linhas do manifesto: "<sha256>  <caminho>", sem repetição.
tail -n +2 "$origem/$manifesto" > "$tmp/linhas"
[ -s "$tmp/linhas" ] || recusar "o $manifesto não lista nenhum arquivo"
grep -Evq '^[0-9a-f]{64}  [^ ].*$' "$tmp/linhas" && recusar "o $manifesto tem uma linha fora do formato"
cut -c67- "$tmp/linhas" > "$tmp/listados"
[ -z "$(sort "$tmp/listados" | uniq -d)" ] || recusar "o $manifesto lista um caminho duas vezes"
while IFS= read -r linha; do
  esperado="${linha%%  *}"
  c="${linha#*  }"
  caminho_seguro "$c" || recusar "o $manifesto lista um caminho recusado"
  [ "$c" = .github/gerenciados.txt ] || gerenciavel "$c" || recusar "o $manifesto lista um caminho fora de .claude/ e .aib/: $c"
  case "$c" in "$manifesto" | "$manifesto.sig") recusar "o $manifesto lista a si mesmo" ;; esac
  [ -f "$origem/$c" ] && [ ! -L "$origem/$c" ] || recusar "o público não tem o arquivo $c do manifesto"
  [ "$(soma "$origem/$c")" = "$esperado" ] || recusar "o arquivo $c do público não confere com o manifesto"
done < "$tmp/linhas"

# As pastas gerenciadas vêm do .github/gerenciados.txt do público, conferido pelo manifesto. O .aib tem de estar
# nelas: é onde o manifesto fica guardado nesta cópia, para a próxima conferência da sequência.
grep -qx '[0-9a-f]\{64\}  \.github/gerenciados\.txt' "$tmp/linhas" || recusar "o $manifesto não traz o .github/gerenciados.txt"
: > "$tmp/raizes"
while IFS= read -r c || [ -n "$c" ]; do
  c="${c%%#*}"
  c="$(printf '%s' "$c" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
  [ -z "$c" ] && continue
  caminho_seguro "$c" && gerenciavel "$c" || recusar "o .github/gerenciados.txt lista um caminho recusado: $c"
  printf '%s\n' "$c" >> "$tmp/raizes"
done < "$origem/.github/gerenciados.txt"
grep -qx '\.aib' "$tmp/raizes" || recusar "o .github/gerenciados.txt não traz o .aib"

# Cada arquivo listado mora numa pasta gerenciada, e cada arquivo do público numa pasta gerenciada está no manifesto.
while IFS= read -r c; do
  [ "$c" = .github/gerenciados.txt ] && continue
  dentro=0
  while IFS= read -r r; do
    case "$c" in "$r" | "$r"/*) dentro=1 ;; esac
  done < "$tmp/raizes"
  [ "$dentro" = 1 ] || recusar "o $manifesto lista $c, fora das pastas gerenciadas"
done < "$tmp/listados"
while IFS= read -r r; do
  [ -e "$origem/$r" ] || [ -L "$origem/$r" ] || continue
  [ -n "$(find "$origem/$r" -type l | head -n 1)" ] && recusar "o público tem um link em $r"
  (cd "$origem" && find "$r" -type f) | while IFS= read -r f; do
    case "$f" in "$manifesto" | "$manifesto.sig") continue ;; esac
    grep -Fxq -- "$f" "$tmp/listados" || { echo "$f" > "$tmp/fora"; break; }
  done
  [ ! -f "$tmp/fora" ] || recusar "o público tem $(cat "$tmp/fora"), que o manifesto não lista"
done < "$tmp/raizes"

# Tudo conferido: monta a árvore nova só com o que o manifesto lista (e o próprio manifesto) e põe no lugar.
mkdir -p "$tmp/novo"
while IFS= read -r c; do
  [ "$c" = .github/gerenciados.txt ] && continue
  mkdir -p "$tmp/novo/$(dirname "$c")"
  cp "$origem/$c" "$tmp/novo/$c"
done < "$tmp/listados"
cp "$origem/$manifesto" "$origem/$manifesto.sig" "$tmp/novo/.aib/"
: > "$anotar"
while IFS= read -r r; do
  if [ -d "$tmp/novo/$r" ]; then
    rm -rf "./$r"
    mkdir -p "$(dirname "./$r")"
    cp -R "$tmp/novo/$r" "./$r"
  elif [ -f "$tmp/novo/$r" ]; then
    rm -rf "./$r"
    mkdir -p "$(dirname "./$r")"
    cp "$tmp/novo/$r" "./$r"
  else
    rm -rf "./$r"
  fi
  printf '%s\n' "$r" >> "$anotar"
done < "$tmp/raizes"
echo "Conferido e copiado: aib-modelo $sequencia."
