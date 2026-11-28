#!/bin/sh
# Reassemble a split Axyl Pi image and verify its checksum.
set -eu

if [ $# -lt 1 ] || [ $# -gt 2 ]; then
    echo "usage: $0 <image-name> [directory]" >&2
    exit 2
fi

name=$1
dir=${2:-.}
image="$dir/$name"

if [ ! -f "$image.sha256" ]; then
    echo "missing $image.sha256" >&2
    exit 1
fi
if ! ls "$image".part-* >/dev/null 2>&1; then
    echo "no $name.part-* files in $dir" >&2
    exit 1
fi

cat "$image".part-* > "$image"
( cd "$dir" && sha256sum -c "$name.sha256" )
echo "OK: $image"
