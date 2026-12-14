#!/data/data/com.termux/files/usr/bin/bash
# acode - Apre file e cartelle in Acode (build F-Droid)
#
#   Storage (/storage/...)      -> file://  (permesso "tutti i file" di Acode)
#   Termux  (/data/data/com.termux/files/...)
#                               -> content://com.termux.documents
#                                  (serve la cartella Termux aggiunta in Acode)
#
#   File senza estensione (es. .bashrc, Makefile) e file di Termux fuori dalla
#   home: vengono aperti tramite un link simbolico ".txt" in ~/.cache/acode.
#   I link sono temporanei: uno per file, riusato, e pulito in automatico
#   (link rotti subito, link inutilizzati dopo CACHE_DAYS giorni).

TERMUX_FILES="/data/data/com.termux/files"
TERMUX_HOME="$TERMUX_FILES/home"
ACODE_ACTIVITY="com.foxdebug.acode/.MainActivity"
PROVIDER="content://com.termux.documents"
CACHE="$TERMUX_HOME/.cache/acode"
CACHE_DAYS=3

usage() {
    cat << 'HLP'
Uso: acode <file|cartella> [altri...]

Apre file e cartelle in Acode, dallo storage o da Termux.

Esempi:
  acode prova.txt
  acode ~/.bashrc
  acode ~/progetti/app/src/main.rs
  acode ~/storage/downloads/note.md
  acode .                       (cartella corrente)

Se Acode mostra "Ci spiace, non è stato possibile aprire il file":
  la cartella non è autorizzata. In Acode:
  pannello laterale -> Apri cartella -> ☰ -> Termux -> Usa questa cartella -> Consenti.
  Da quel momento il comando funziona per tutto ciò che c'è lì dentro.

Le cartelle: se Acode non le apre, aggiungile dal pannello laterale.
Pulizia manuale dei link temporanei: acode --clean
HLP
}

# Controlla che la cartella cache esista, altrimenti la crea
ensure_cache() {
    if [ ! -d "$CACHE" ]; then
        mkdir -p "$CACHE" || {
            echo "acode: impossibile creare la cartella cache '$CACHE'" >&2
            exit 1
        }
    fi
}

# Codifica percentuale completa (anche "/"), per gli indirizzi content://
urlencode_all() {
    local s="$1" out="" c i
    local LC_ALL=C
    for (( i = 0; i < ${#s}; i++ )); do
        c="${s:i:1}"
        case "$c" in
            [a-zA-Z0-9.~_-]) out+="$c" ;;
            *) out+=$(printf '%%%02X' "'$c") ;;
        esac
    done
    printf '%s' "$out"
}

# Codifica leggera (lascia "/"), per gli indirizzi file://
urlencode_path() {
    printf '%s' "$1" | sed 's/%/%25/g; s/ /%20/g; s/#/%23/g; s/?/%3F/g'
}

open_uri() {
    local uri="$1" type="$2"
    local args=(--activity-single-top -a android.intent.action.VIEW -d "$uri")
    [ -n "$type" ] && args+=(-t "$type")
    am start "${args[@]}" -n "$ACODE_ACTIVITY" 2>&1 \
        | grep -v -e '^Starting:' -e 'brought to the front' -e '^$' >&2
}

open_termux_file() {
    local path="$1"
    local tree doc
    tree="$(urlencode_all "$TERMUX_HOME")"
    doc="$(urlencode_all "$path")"
    open_uri "$PROVIDER/tree/$tree/document/$doc" "text/plain"
}

# Pulizia: link rotti subito, link non usati da più di CACHE_DAYS giorni
clean_cache() {
    find "$CACHE" -maxdepth 1 -xtype l -delete 2>/dev/null
    find "$CACHE" -maxdepth 1 -type l -mtime +"$CACHE_DAYS" -delete 2>/dev/null
}

# true se il nome ha un'estensione (il punto iniziale dei file nascosti non conta)
has_extension() {
    local name="${1##*/}"
    name="${name#.}"
    [[ "$name" == *.* ]]
}

# Crea (o riusa) il link .txt in cache e ne stampa il percorso
make_link() {
    local target="$1" name hash link
    name="${target##*/}"
    name="${name#.}"
    hash="$(printf '%s' "$target" | md5sum | cut -c1-8)"
    link="$CACHE/${hash}-${name}.txt"
    ln -sfn "$target" "$link"     # ricrea il link: aggiorna anche la data d'uso
    printf '%s' "$link"
}

hint() {
    echo "acode: se Acode mostra un errore, autorizza la cartella in Acode" >&2
    echo "       (pannello laterale -> Apri cartella -> Termux). Dettagli: acode -h" >&2
}

ensure_cache

case "$1" in
    -h|--help) usage; exit 0 ;;
    --clean)
        find "$CACHE" -maxdepth 1 -type l -delete 2>/dev/null
        echo "acode: link temporanei rimossi."
        exit 0
        ;;
esac

clean_cache

[ $# -eq 0 ] && set -- "."

status=0
for f in "$@"; do
    if [ ! -e "$f" ]; then
        echo "acode: '$f' non esiste" >&2
        status=1
        continue
    fi

    abs="$(realpath "$f")"
    is_dir=0
    [ -d "$abs" ] && is_dir=1

    case "$abs" in
        /storage/*)
            if [ $is_dir -eq 1 ]; then
                open_uri "file://$(urlencode_path "$abs")" ""
                echo "acode: cartella inviata ad Acode; se non si apre, aggiungila dal pannello laterale." >&2
            else
                open_uri "file://$(urlencode_path "$abs")" "text/plain"
            fi
            ;;
        "$TERMUX_HOME"|"$TERMUX_HOME"/*)
            if [ $is_dir -eq 1 ]; then
                open_uri "$PROVIDER/tree/$(urlencode_all "$abs")" ""
                echo "acode: cartella inviata ad Acode; se non si apre, aggiungila dal pannello laterale." >&2
            elif has_extension "$abs"; then
                open_termux_file "$abs"
            else
                open_termux_file "$(make_link "$abs")"
            fi
            ;;
        "$TERMUX_FILES"/*)
            # Fuori dalla home (es. $PREFIX/etc): passa sempre da un link in home
            if [ $is_dir -eq 1 ]; then
                echo "acode: cartelle fuori dalla home non supportate, usa il pannello laterale." >&2
                status=1
            else
                open_termux_file "$(make_link "$abs")"
                hint
            fi
            ;;
        *)
            echo "acode: '$abs' non è né nello storage né in Termux, Acode non può raggiungerlo." >&2
            status=1
            ;;
    esac
done
exit $status
