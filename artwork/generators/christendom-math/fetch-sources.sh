#!/bin/sh
# Fetch the public-domain source image used by sinai_voronoi.py and verify it.
# Source: Christ Pantocrator, 6th c., Saint Catherine's Monastery, Mount Sinai.
# Wikimedia Commons, PD-Art: https://commons.wikimedia.org/wiki/File:Spas_vsederzhitel_sinay.jpg
# SPDX-License-Identifier: BSD-2-Clause
set -eu
cd "$(dirname "$0")"
mkdir -p sources
URL="https://upload.wikimedia.org/wikipedia/commons/4/4a/Spas_vsederzhitel_sinay.jpg"
SUM="fbd62b3d21150e672f00701b39df304a3d5b9efa648f7bbc95d73fd55afb427b"
[ -f sources/sinai-pantocrator.jpg ] || curl -fL --proto '=https' -o sources/sinai-pantocrator.jpg "$URL"
echo "$SUM  sources/sinai-pantocrator.jpg" | sha256sum -c -
