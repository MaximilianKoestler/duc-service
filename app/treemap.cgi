#!/bin/bash
# Emit JSON tree for a path from the duc index.
# Query: path=<absolute path under /scan>&levels=<1..5>
#
# Returns visible entries up to `levels` deep, plus per-dir extension-category
# breakdown (computed from the full subtree) so that truncated dirs can be
# colored by what they actually contain.

set -eu

urldecode() {
    s=${1//+/ }
    printf '%b' "${s//%/\\x}"
}

qs=${QUERY_STRING:-}
raw_path=$(printf '%s' "$qs" | sed -n 's/.*\(^\|&\)path=\([^&]*\).*/\2/p')
raw_lvls=$(printf '%s' "$qs" | sed -n 's/.*\(^\|&\)levels=\([0-9]*\).*/\2/p')

target=${raw_path:+$(urldecode "$raw_path")}
target=${target:-/scan}
levels=${raw_lvls:-3}

case "$levels" in
    1|2|3|4|5) ;;
    *) levels=3 ;;
esac

case "$target" in
    /scan|/scan/*) ;;
    *)  printf 'Status: 400 Bad Request\r\nContent-Type: application/json\r\n\r\n'
        printf '{"error":"path must be under /scan"}\n'
        exit 0 ;;
esac

BREAKDOWN_LEVELS=15

printf 'Content-Type: application/json\r\n\r\n'

info_line=$(duc info -b 2>/dev/null | awk '$NF=="/scan"{print; exit}')
info_date=$(printf '%s' "$info_line" | awk '{print $1}')
info_time=$(printf '%s' "$info_line" | awk '{print $2}')
info_files=$(printf '%s' "$info_line" | awk '{print $3}')
info_dirs=$(printf '%s' "$info_line" | awk '{print $4}')
info_size=$(printf '%s' "$info_line" | awk '{print $5}')

duc ls -R --levels="$BREAKDOWN_LEVELS" --full-path --classify -b -- "$target" 2>/dev/null | awk \
    -v p="$target" -v render_lv="$levels" \
    -v info_d="${info_date:-}" -v info_t="${info_time:-}" \
    -v info_f="${info_files:-0}" -v info_di="${info_dirs:-0}" -v info_sz="${info_size:-0}" '
function jsesc(x,   r) {
    r = x
    gsub(/\\/, "\\\\\\\\", r)
    gsub(/"/,  "\\\"", r)
    gsub(/\t/, "\\t",  r)
    gsub(/\r/, "\\r",  r)
    gsub(/\n/, "\\n",  r)
    return r
}
function add_cats(list, cat,    a, n, i) {
    n = split(list, a, " ")
    for (i = 1; i <= n; i++) ext_cat[a[i]] = cat
}
function category_of(name,    lower, n, dot, ext) {
    lower = tolower(name)
    n = length(lower)
    # multi-part extensions
    if (n > 7  && substr(lower, n - 6) == ".tar.gz")  return "archive"
    if (n > 8  && substr(lower, n - 7) == ".tar.bz2") return "archive"
    if (n > 7  && substr(lower, n - 6) == ".tar.xz")  return "archive"
    if (n > 8  && substr(lower, n - 7) == ".tar.zst") return "archive"
    # last extension
    if (match(lower, /\.[a-z0-9]+$/)) {
        ext = substr(lower, RSTART + 1)
        if (ext_cat[ext] != "") return ext_cat[ext]
    }
    return "other"
}
BEGIN {
    add_cats("mp4 mov mkv avi m4v mpg mpeg m2v webm wmv flv m2ts mts m2t ts vob 3gp asf rm rmvb f4v ogv braw lrv zoom divx p4b fcpevent", "video")
    add_cats("mp3 flac wav m4a m4b ogg opus aac alac wma aiff aif aifc dsf dff ape mid midi mpc dts", "audio")
    add_cats("jpg jpeg png gif bmp tiff tif raw heic heif webp psd psb dng arw cr2 cr3 nef rw2 rwl raf srw orf pef sr2 x3f 3fr erf kdc rwz nrw mrw xmp thm svg ico bif lrprev lrmprev lrfprev lrcat", "image")
    add_cats("pdf doc docx xls xlsx ppt pptx odt ods odp rtf txt md log epub mobi azw3 key indd lit cbr cbz srt sub kmz", "document")
    add_cats("zip tar gz tgz bz2 tbz tbz2 xz 7z rar zst",                      "archive")
    add_cats("py js ts jsx tsx c cpp cc h hpp java go rs rb sh bash zsh php pl swift kt html htm css scss sass less json xml yaml yml toml ini conf cfg sql vim lua dart r", "code")
    add_cats("iso img vmdk vdi ova ovf qcow2 dmg vhd vhdx",                "diskimage")
    add_cats("db sqlite sqlite3 mdb accdb",                                 "database")
    add_cats("exe dll so dylib o a lib class jar war deb rpm msi pkg app",  "binary")
    add_cats("ttf otf woff woff2 eot",                                      "font")

    visible_count = 0
}
{
    if (!match($0, /^[ ]*[0-9]+[ ]/)) next
    bs  = substr($0, 1, RLENGTH - 1)
    rel = substr($0, RLENGTH + 1)
    sub(/^[ ]+/, "", bs)

    last = substr(rel, length(rel), 1)
    type = "file"
    if      (last == "/") { type = "dir";  rel = substr(rel, 1, length(rel) - 1) }
    else if (last == ">" || last == "@") { type = "link"; rel = substr(rel, 1, length(rel) - 1) }
    else if (last == "*") { rel = substr(rel, 1, length(rel) - 1) }
    else if (last == " ") { rel = substr(rel, 1, length(rel) - 1) }

    n_parts = split(rel, parts, "/")

    # Accumulate file bytes into all ancestor dirs that we might emit
    # (depth 1..min(n_parts-1, render_lv)). Dirs themselves are skipped
    # because their value already aggregates their files.
    if (type == "file") {
        cat = category_of(parts[n_parts])
        anc = parts[1]
        if (1 <= render_lv) breakdown[anc SUBSEP cat] += bs
        for (i = 2; i < n_parts && i <= render_lv; i++) {
            anc = anc "/" parts[i]
            breakdown[anc SUBSEP cat] += bs
        }
    }

    if (n_parts <= render_lv) {
        visible_count++
        v_path[visible_count]  = rel
        v_value[visible_count] = bs
        v_type[visible_count]  = type
    }
}
END {
    printf "{\"path\":\"%s\",\"levels\":%d,",   jsesc(p), render_lv
    printf "\"info\":{\"date\":\"%s\",\"time\":\"%s\",\"files\":%s,\"dirs\":%s,\"size\":%s},",
        info_d, info_t, info_f, info_di, info_sz
    printf "\"entries\":["

    cat_list = "video audio image document archive code diskimage database binary font other"
    n_cats   = split(cat_list, cats, " ")

    for (i = 1; i <= visible_count; i++) {
        if (i > 1) printf ","
        printf "{\"path\":\"%s\",\"value\":%s,\"type\":\"%s\"",
            jsesc(v_path[i]), v_value[i], v_type[i]
        if (v_type[i] == "dir") {
            printf ",\"breakdown\":{"
            first_b = 1
            for (c = 1; c <= n_cats; c++) {
                v = breakdown[v_path[i] SUBSEP cats[c]]
                if (v > 0) {
                    if (!first_b) printf ","
                    printf "\"%s\":%s", cats[c], v
                    first_b = 0
                }
            }
            printf "}"
        }
        printf "}"
    }
    print "]}"
}
'
