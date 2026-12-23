#!/bin/bash

# =================================================================================
# Legacy Amazon module build — profile for build_module.sh
#
# Integrates shared common classes and shopify-amazon-spapi-connector cloned from CodeCommit.
# BUILD_INTEGRATE_SELLER_PARTNER=1 replaces classes/seller_partner/ from the connector —
# do not put module-specific listing/feed logic there (use AmazonJsonFeedsSending etc.).
# The copy leaves out connector vendor/, tools/, examples/, swagger/, and Composer files.
# Amazonsaas Prestashop `use` restores do not apply here (no Amazonsaas\ imports in this tree).
# =================================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

MODULE_FOLDER="Prestashop-Amazon"
MODULE_DIR="amazon"
MODULE_NAME="Amazon"

export BUILD_INTEGRATE_COMMON_DEPS=1
export BUILD_INTEGRATE_SELLER_PARTNER=1
export BUILD_INSTALL_COMPOSER_VENDOR=0
export BUILD_AMAZON_PRUNE=1
export BUILD_ENSURE_RUNTIME_SCAFFOLD=0
export BUILD_AMAZON_ENSURE_INDEX=1
export BUILD_AMAZON_DOWNLOAD_CARRIERS=0

exec "${SCRIPT_DIR}/build_module.sh" "$MODULE_FOLDER" "$MODULE_DIR" "$MODULE_NAME"
