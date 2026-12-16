#!/usr/bin/env bash
# Use only Ubuntu's signed sources on hosted runners. Unrelated vendor feeds
# can return 403 even when every requested package is available from Ubuntu.
set -euo pipefail
source_list=/etc/apt/sources.list.d/ubuntu.sources
test -s "$source_list"
options=(-o "Dir::Etc::sourcelist=$source_list" -o Dir::Etc::sourceparts=-
         -o Acquire::Retries=3 -o APT::Update::Error-Mode=any)
sudo apt-get "${options[@]}" update
sudo apt-get "${options[@]}" install --no-install-recommends -y "$@"
