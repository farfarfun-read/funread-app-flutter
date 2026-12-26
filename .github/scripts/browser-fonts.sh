#!/usr/bin/env bash
set -euo pipefail
# Vue uses system fonts. Install the same families on every Chrome and Flutter Web runner.
sudo apt-get update -qq
sudo apt-get install -y fonts-noto-cjk fonts-noto-color-emoji fonts-noto-core
