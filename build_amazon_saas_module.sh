#!/bin/bash

# =================================================================================
# Amazon SaaS module build — profile for build_module.sh
#
# Vendor is installed during the build (composer.json is pruned from the ZIP).
#
# classes/seller_partner/ is NOT module-owned business logic:
#   BUILD_INTEGRATE_SELLER_PARTNER=1 replaces it from shopify-amazon-spapi-connector
#   (see SHOPIFY_SPAPI_PATH / SHOPIFY_SPAPI_CANDIDATES in build_module.sh).
# Do not put marketplace-module fixes under classes/seller_partner/ — they are wiped
# on build. Put listing/feed product logic in module files such as:
#   classes/AmazonJsonFeedsSending.php, functions/products_json.php,
#   classes/amazon.wine.volume.class.php, etc.
#
# Exceptions restored after rsync by build_module.sh when present in this module:
#   - namespaced IAmazonSellerPartnerLogger.php (SaaS PS8 logger pair)
#   - platform_connector/prestashop/{AmazonSPConnectorPSMkp,AmazonSPConnectorPSRegion,AmazonSPAuthPS}.php
#     when they contain `use Amazonsaas\Classes\...` (Plus Configure ClassNotFound fix)
# Amazonsaas builds FAIL if fewer than those 3 Prestashop adapters are restored.
# Legacy amazon builds skip these restores (no Amazonsaas use in their source copies).
# Shared connector (shopify-amazon-spapi-connector) must NOT get Amazonsaas use lines.# =================================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

MODULE_FOLDER="Prestashop-SAAS-Module"
MODULE_DIR="amazonsaas"
MODULE_NAME="Amazon SaaS"

# Build options consumed by build_module.sh (1 = enabled, 0 = disabled).
export BUILD_INTEGRATE_COMMON_DEPS=0
export BUILD_INTEGRATE_SELLER_PARTNER=1
export BUILD_INSTALL_COMPOSER_VENDOR=1
export BUILD_AMAZON_PRUNE=1
export BUILD_ENSURE_RUNTIME_SCAFFOLD=1
export BUILD_AMAZON_ENSURE_INDEX=1
export BUILD_AMAZON_DOWNLOAD_CARRIERS=1

exec "${SCRIPT_DIR}/build_module.sh" "$MODULE_FOLDER" "$MODULE_DIR" "$MODULE_NAME"
