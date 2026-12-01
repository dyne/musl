#!/bin/sh
# An empty URL selects MANIFEST_KEY from URL_MANIFEST.
# Usage: sh download.sh URL DESTINATION SHA256_MANIFEST [MANIFEST_KEY [URL_MANIFEST]]
# Verify cached files too. Never publish an incomplete or unverified download.
set -eu
if [ "$#" -lt 3 ] || [ "$#" -gt 5 ]; then
    echo 'Usage: download.sh URL DESTINATION SHA256_MANIFEST [MANIFEST_KEY [URL_MANIFEST]]' >&2
    exit 2
fi
url=$1
destination=$2
manifest=$3
key=${4:-${destination##*/}}
expected=$(awk -v key="$key" '$2 == key { hash=$1; count++ } END {
    if (count != 1 || length(hash) != 64 || hash ~ /[^0-9a-f]/) exit 1;
    print hash
}' "$manifest") || { echo "Missing or invalid SHA-256 entry: $key" >&2; exit 1; }

verify() {
    actual=$(sha256sum "$1") || return 1
    [ "${actual%% *}" = "$expected" ]
}

if [ -e "$destination" ]; then
    verify "$destination" || {
        echo "Cached source failed SHA-256 verification: $destination" >&2
        exit 1
    }
    exit 0
fi
if [ -z "$url" ]; then
    url_manifest=${5:?An empty URL requires a URL manifest}
    urls=$(awk -v key="$key" '$1 == key {
        count++
        if (NF < 2) exit 1;
        if ($2 ~ /^git\+https:\/\// && NF != 2) exit 1;
        for (i = 2; i <= NF; i++) {
            if ($i !~ /^https?:\/\// && !(i == 2 && $i ~ /^git\+https:\/\//)) exit 1;
            print $i
        }
    } END {
        if (count != 1) exit 1;
    }' "$url_manifest") || { echo "Missing or invalid source URL entry: $key" >&2; exit 1; }
    # URL lists use whitespace separators. Disable pathname expansion.
    set -f
    # shellcheck disable=SC2086
    set -- $urls
    set +f
else
    set -- "$url"
fi
url=$1
mkdir -p "$(dirname "$destination")"
temporary_dir=$(mktemp -d "$destination.tmp.XXXXXX")
temporary="$temporary_dir/source"
cleanup() {
    rm -rf "$temporary_dir"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
case "$url" in
    git+*)
        # git+https://REPOSITORY#FULL_COMMIT:PATH avoids fragile web frontends.
        repository=${url#git+}
        object=${repository#*#}
        repository=${repository%%#*}
        revision=${object%%:*}
        source_path=${object#*:}
        case "$repository" in https://*|file://*) ;; *) echo 'Unsupported Git transport' >&2; exit 2;; esac
        case "$revision" in ''|*[!0-9a-f]*) echo 'Git source requires a full commit ID' >&2; exit 2;; esac
        if [ "${#revision}" -ne 40 ] || [ "$source_path" = "$object" ]; then
            echo 'Git source requires FULL_COMMIT:PATH' >&2; exit 2;
        fi
        case "$source_path" in ''|/*|..|../*|*/../*|*/..|*[!a-zA-Z0-9_./-]*)
            echo 'Invalid Git source path' >&2; exit 2;;
        esac
        command -v git >/dev/null
        command -v timeout >/dev/null
        git_temporary="$temporary_dir/git"
        git init --bare --quiet "$git_temporary"
        attempt=1
        until GIT_TERMINAL_PROMPT=0 timeout 120 git -C "$git_temporary" \
            -c http.lowSpeedLimit=1000 -c http.lowSpeedTime=30 \
            fetch --quiet --no-tags --depth=1 "$repository" "$revision"; do
            if [ "$attempt" -eq 3 ]; then echo "Git source fetch failed: $key" >&2; exit 1; fi
            sleep "$attempt"
            attempt=$((attempt + 1))
        done
        [ "$(git -C "$git_temporary" cat-file -t "$revision:$source_path")" = blob ] || {
            echo 'Git source is not a file' >&2; exit 1;
        }
        git -C "$git_temporary" cat-file blob "$revision:$source_path" > "$temporary"
        ;;
    *)
        command -v aria2c >/dev/null || { echo "aria2c is required to download $key" >&2; exit 1; }
        # A unique query on GitHub release URLs avoids a cached, expired signed redirect.
        for source do
            shift
            case "$source" in
                */releases/download/*)
                    separator='?'
                    case "$source" in *\?*) separator='&';; esac
                    source="${source}${separator}source_request=${temporary_dir##*.}"
                    ;;
            esac
            set -- "$@" "$source"
        done
        timeout 900 aria2c --no-conf --dir="$temporary_dir" --out=source \
            --continue=true --always-resume=false --max-resume-failure-tries=1 \
            --auto-file-renaming=false --file-allocation=none \
            --max-tries=4 --retry-wait=3 --connect-timeout=20 --timeout=45 \
            --uri-selector=inorder --split=1 --summary-interval=0 --download-result=hide --console-log-level=error \
            --follow-torrent=false --follow-metalink=false \
            --check-integrity=true --checksum="sha-256=$expected" -- "$@" || {
                status=$?
                echo "Source download failed: $key" >&2
                exit "$status"
        }
        ;;
esac
verify "$temporary" || { echo "Downloaded source failed SHA-256 verification: $key" >&2; exit 1; }
chmod 644 "$temporary"
mv -f "$temporary" "$destination"
