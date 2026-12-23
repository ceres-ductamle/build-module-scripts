#!/bin/bash

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

MODULE_FOLDER="PrestaShop-SoNice-Suivi"
MODULE_DIR="sonice_suivicolis"
MODULE_NAME="SoNice Suivi de Colis"

export BUILD_INCLUDE_DOCUMENTATION=1
exec "${SCRIPT_DIR}/build_module.sh" "$MODULE_FOLDER" "$MODULE_DIR" "$MODULE_NAME"
