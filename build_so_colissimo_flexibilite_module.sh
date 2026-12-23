#!/bin/bash

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

MODULE_FOLDER="PrestaShop-Soflexibility"
MODULE_DIR="soflexibilite"
MODULE_NAME="SoFlexibilité"

exec "${SCRIPT_DIR}/build_module.sh" "$MODULE_FOLDER" "$MODULE_DIR" "$MODULE_NAME"
