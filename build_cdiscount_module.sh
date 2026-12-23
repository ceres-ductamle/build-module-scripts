#!/bin/bash

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

MODULE_FOLDER="Prestashop-Cdiscount"
MODULE_DIR="cdiscount"
MODULE_NAME="Cdiscount"

exec "${SCRIPT_DIR}/build_module.sh" "$MODULE_FOLDER" "$MODULE_DIR" "$MODULE_NAME"
