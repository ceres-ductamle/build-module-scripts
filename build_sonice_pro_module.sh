#!/bin/bash

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

MODULE_FOLDER="PrestaShop-Sonice-Pro"
MODULE_DIR="sonicepro"
MODULE_NAME="SoNice Pro"

exec "${SCRIPT_DIR}/build_module.sh" "$MODULE_FOLDER" "$MODULE_DIR" "$MODULE_NAME"
