#!/bin/bash

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

MODULE_FOLDER="Prestashop-Spartoo"
MODULE_DIRECTORY="spartoo"
MODULE_NAME="Spartoo"

exec "${SCRIPT_DIR}/build_module.sh" "$MODULE_FOLDER" "$MODULE_DIRECTORY" "$MODULE_NAME"
