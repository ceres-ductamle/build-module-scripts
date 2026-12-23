#!/bin/bash

MODULE_FOLDER="PrestaShop-SoNice-Suivi"
MODULE_DIR="sonice_suivicolis"
MODULE_NAME="SoNice Suivi de Colis"

export BUILD_INCLUDE_DOCUMENTATION=1
./build_module.sh "$MODULE_FOLDER" "$MODULE_DIR" "$MODULE_NAME"
