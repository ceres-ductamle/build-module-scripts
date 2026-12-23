#!/bin/bash

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

MODULE_FOLDER="PrestaShop-SoNice-Retour"
MODULE_DIR="sonice_retour"
MODULE_NAME="SoNice Retour"

exec "${SCRIPT_DIR}/build_module.sh" "$MODULE_FOLDER" "$MODULE_DIR" "$MODULE_NAME"
