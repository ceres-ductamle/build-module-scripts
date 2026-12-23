#!/bin/bash

# =================================================================================
# GENERAL-PURPOSE BUILD AUTOMATION SCRIPT
#
# Packages a PrestaShop marketplace module for distribution: copies source files
# (excluding dev artifacts), optional shared common/ integration, optional
# post-copy steps, then creates a versioned ZIP.
#
# WORKFLOW:
#   1. Prepare build dir, copy source with rsync.
#   2. [Inside build dir] Optional steps driven by BUILD_* env flags (see below).
#   3. Extract version from main PHP, create ZIP, remove build dir.
#
# USAGE:
#   ./build_module.sh <source_folder> <package_directory> <package_name>
#
# Optional build flags (export before calling; 1 = enabled, 0 = disabled):
#   BUILD_INTEGRATE_COMMON_DEPS      Copy Prestashop-Marketplaces-Common-Classes → common/
#   BUILD_INTEGRATE_SELLER_PARTNER   Replace classes/seller_partner/ from shopify-amazon-spapi-connector
#                                    (wipes any local edits under that tree — do not put module-specific
#                                    product/feed business logic there; use AmazonJsonFeedsSending etc.)
#                                    SaaS-only post-rsync restores (when source has Amazonsaas markers):
#                                    IAmazonSellerPartnerLogger + Prestashop PSMkp/PSRegion/AuthPS.
#   BUILD_INSTALL_COMPOSER_VENDOR    Run composer install --no-dev in the package (before prune)
#   BUILD_AMAZON_PRUNE               Remove dev files (composer.json, tests, …)
#   BUILD_ENSURE_RUNTIME_SCAFFOLD    Restore logs/, vidr/ stubs excluded from source copy
#   BUILD_AMAZON_ENSURE_INDEX        Copy index.php into subdirectories missing it
#   BUILD_AMAZON_DOWNLOAD_CARRIERS   Download carrier INI files from S3
#   BUILD_INCLUDE_DOCUMENTATION      Copy documentation/ into the package (default: exclude)
#
# Defaults (generic marketplace module): integrate common deps only.
# Module-specific profiles: see build_amazon_saas_module.sh, build_amazon_module.sh.
#
# EXAMPLES:
#   ./build_module.sh Prestashop-Cdiscount cdiscount "PrestaShop Cdiscount"
#   ./build_amazon_saas_module.sh
#   ./build_amazon_module.sh
# =================================================================================

# --- Configuration ---
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Shared dependency folder (used when BUILD_INTEGRATE_COMMON_DEPS=1).
COMMON_DEPS_PATH="../Prestashop-Marketplaces-Common-Classes"

# shopify-amazon-spapi-connector (used when BUILD_INTEGRATE_SELLER_PARTNER=1).
# Override with env: SHOPIFY_SPAPI_PATH=/path
SHOPIFY_SPAPI_PATH="${SHOPIFY_SPAPI_PATH:-}"
SHOPIFY_SPAPI_CANDIDATES=(
    "/c/Users/Windows 10/projects/shopify/shopify-amazon-spapi-connector"
    "/mnt/c/Users/Windows 10/projects/shopify/shopify-amazon-spapi-connector"
    "C:/Users/Windows 10/projects/shopify/shopify-amazon-spapi-connector"
)

# Paths excluded from the build (copy and sync). Add/remove here only.
BUILD_EXCLUDE_SEGMENTS=(
    ".cursor"
    ".git"
    ".gitignore"
    ".idea"
    ".php-cs-fixer.cache"
    ".php-cs-fixer.dist.php"
    ".phpstan_cache"
    ".vscode"
    "composer.lock"
    "demo"
    "documentation"
    "node_modules"
    "package-lock.json"
    "phpstan.neon*"
    "phpunit.xml*"
    "scripts"
    "tests"
    "vendor"
)
RSYNC_EXCLUDE_FLAGS=()

build_rsync_exclude_flags() {
    RSYNC_EXCLUDE_FLAGS=()
    local _seg
    for _seg in "${BUILD_EXCLUDE_SEGMENTS[@]}"; do
        if [ "$_seg" = "documentation" ] && [ "${BUILD_INCLUDE_DOCUMENTATION:-0}" = "1" ]; then
            continue
        fi
        RSYNC_EXCLUDE_FLAGS+=( --exclude="$_seg" )
    done
}

build_rsync_exclude_flags

SOURCE_FOLDER=""
PACKAGE_DIRECTORY=""
PACKAGE_NAME=""
VERSION=""
ZIP_FILE=""

# --- Logging ---
log_info() {
    echo -e "[INFO]    $(date +'%Y-%m-%d %H:%M:%S') ${YELLOW}$1${NC}"
}
log_success() {
    echo -e "[SUCCESS] $(date +'%Y-%m-%d %H:%M:%S') ${GREEN}$1${NC}"
}
log_error() {
    echo -e "[ERROR]   $(date +'%Y-%m-%d %H:%M:%S') ${RED}$1${NC}"
}

handle_error() {
    log_error "$1"
    echo -e "${RED}Build stopped. Fix the error above and retry.${NC}"
    exit 1
}

# --- Build options (defaults for a generic marketplace module) ---
init_build_options() {
    : "${BUILD_INTEGRATE_COMMON_DEPS:=1}"
    : "${BUILD_INTEGRATE_SELLER_PARTNER:=0}"
    : "${BUILD_INSTALL_COMPOSER_VENDOR:=0}"
    : "${BUILD_AMAZON_PRUNE:=0}"
    : "${BUILD_ENSURE_RUNTIME_SCAFFOLD:=0}"
    : "${BUILD_AMAZON_ENSURE_INDEX:=0}"
    : "${BUILD_AMAZON_DOWNLOAD_CARRIERS:=0}"
    : "${BUILD_INCLUDE_DOCUMENTATION:=0}"
}

is_build_enabled() {
    [ "${!1:-0}" = "1" ]
}

log_build_options() {
    log_info "Build options: common_deps=${BUILD_INTEGRATE_COMMON_DEPS} seller_partner=${BUILD_INTEGRATE_SELLER_PARTNER} composer_vendor=${BUILD_INSTALL_COMPOSER_VENDOR} prune=${BUILD_AMAZON_PRUNE} runtime_scaffold=${BUILD_ENSURE_RUNTIME_SCAFFOLD} index_php=${BUILD_AMAZON_ENSURE_INDEX} carriers=${BUILD_AMAZON_DOWNLOAD_CARRIERS} documentation=${BUILD_INCLUDE_DOCUMENTATION}"
}

prepare_directory() {
    log_info "Preparing build directory '${PACKAGE_DIRECTORY}'..."
    rm -rf "./$PACKAGE_DIRECTORY" || handle_error "Failed to remove '${PACKAGE_DIRECTORY}'. Check permissions."
    mkdir "$PACKAGE_DIRECTORY" || handle_error "Failed to create '${PACKAGE_DIRECTORY}'. Check permissions."
    log_success "Build directory ready."
}

copy_source_files() {
    log_info "Copying source files (excluding dev artifacts)..."
    command -v rsync &> /dev/null || handle_error "rsync is required."
    rsync -av "${RSYNC_EXCLUDE_FLAGS[@]}" "${SOURCE_FOLDER}/" "./$PACKAGE_DIRECTORY/" \
        || handle_error "rsync failed to copy files from '${SOURCE_FOLDER}'."
    log_success "Source files copied."
}

integrate_dependencies() {
    log_info "Verifying shared dependencies directory..."
    if [ -d "$COMMON_DEPS_PATH" ]; then
        log_info "Integrating dependencies from '${COMMON_DEPS_PATH}' into ./common..."
        local module_common_backup=""
        if [ -d "common" ]; then
            module_common_backup="common.module_overlay.$$"
            cp -a common "$module_common_backup" || handle_error "Failed to backup module common/."
        fi
        rm -rf "common" || handle_error "Failed to remove pre-existing 'common' folder. Check permissions."
        mkdir "common" || handle_error "Failed to create 'common' folder. Check permissions."
        rsync -av "${RSYNC_EXCLUDE_FLAGS[@]}" "${COMMON_DEPS_PATH}/" "common/" \
            || handle_error "Failed to copy shared dependencies from '${COMMON_DEPS_PATH}'."
        if [ -n "$module_common_backup" ] && [ -d "$module_common_backup" ]; then
            log_info "Overlaying module-specific common/ files..."
            rsync -av "${RSYNC_EXCLUDE_FLAGS[@]}" "${module_common_backup}/" "common/" \
                || handle_error "Failed to overlay module common/ files."
            rm -rf "$module_common_backup"
        fi
        log_success "Shared dependencies integrated."
    else
        handle_error "Dependencies folder not found: '${COMMON_DEPS_PATH}'. Check COMMON_DEPS_PATH."
    fi
}

integrate_seller_partner() {
    log_info "Integrating seller_partner (shopify-amazon-spapi-connector)..."
    log_info "NOTE: This replaces ./classes/seller_partner entirely. Module-specific listing/feed"
    log_info "      logic must live outside that tree (e.g. AmazonJsonFeedsSending.php)."
    if [ -z "$SHOPIFY_SPAPI_PATH" ] || [ ! -d "$SHOPIFY_SPAPI_PATH" ]; then
        SHOPIFY_SPAPI_PATH=""
        for candidate in "${SHOPIFY_SPAPI_CANDIDATES[@]}"; do
            if [ -d "$candidate" ]; then
                SHOPIFY_SPAPI_PATH="$candidate"
                break
            fi
        done
    fi
    if [ -z "$SHOPIFY_SPAPI_PATH" ] || [ ! -d "$SHOPIFY_SPAPI_PATH" ]; then
        handle_error "shopify-amazon-spapi-connector not found. Set SHOPIFY_SPAPI_PATH or edit SHOPIFY_SPAPI_CANDIDATES."
    fi
    log_info "Source: ${SHOPIFY_SPAPI_PATH}"
    rm -rf ./classes/seller_partner
    mkdir -p ./classes/seller_partner
    # Connector dev files. Not used by the PrestaShop module at runtime.
    local seller_partner_exclude=(
        --exclude=vendor
        --exclude=tools
        --exclude=examples
        --exclude=swagger
        --exclude=composer.json
        --exclude=composer.lock
        --exclude=changelog.txt
    )
    rsync -av "${RSYNC_EXCLUDE_FLAGS[@]}" "${seller_partner_exclude[@]}" \
        "${SHOPIFY_SPAPI_PATH}/" "./classes/seller_partner/" \
        || handle_error "Copy of seller_partner failed."
    log_success "seller_partner integrated (connector overwrite complete)."

    # Connector ships a global IAmazonSellerPartnerLogger. SaaS AmazonLogger (PS8) requires
    # Amazonsaas\Classes\SellerPartner\IAmazonSellerPartnerLogger — restore that pairing from
    # module source when present, otherwise the ZIP reintroduces the ClassNotFoundError.
    local module_logger_iface="../${SOURCE_FOLDER}/classes/seller_partner/IAmazonSellerPartnerLogger.php"
    if [ -f "$module_logger_iface" ] && grep -q 'namespace Amazonsaas\\Classes\\SellerPartner' "$module_logger_iface"; then
        cp "$module_logger_iface" "./classes/seller_partner/IAmazonSellerPartnerLogger.php" \
            || handle_error "Failed to restore namespaced IAmazonSellerPartnerLogger from module source."
        log_success "Restored namespaced IAmazonSellerPartnerLogger (SaaS PS8 pairing)."
    fi

    # Connector Prestashop adapters use unqualified AmazonConfiguration / AmazonTools / etc.
    # Amazonsaas keeps consumer-specific `use Amazonsaas\Classes\...` (and SaaS AuthPS hooks)
    # under classes/seller_partner/platform_connector/prestashop/. Restore those three files
    # after rsync when the module source has Amazonsaas imports — Legacy amazon copies do not,
    # so Legacy ZIPs stay free of Amazonsaas\ use statements.
    local saas_ps_connector_dir="../${SOURCE_FOLDER}/classes/seller_partner/platform_connector/prestashop"
    local dest_ps_connector_dir="./classes/seller_partner/platform_connector/prestashop"
    local saas_ps_file=""
    local restored_ps_connectors=0
    if [ -d "$saas_ps_connector_dir" ]; then
        mkdir -p "$dest_ps_connector_dir"
        for saas_ps_file in \
            AmazonSPConnectorPSMkp.php \
            AmazonSPConnectorPSRegion.php \
            AmazonSPAuthPS.php
        do
            if [ -f "${saas_ps_connector_dir}/${saas_ps_file}" ] \
                && grep -q 'use Amazonsaas\\Classes\\' "${saas_ps_connector_dir}/${saas_ps_file}"; then
                cp "${saas_ps_connector_dir}/${saas_ps_file}" "${dest_ps_connector_dir}/${saas_ps_file}" \
                    || handle_error "Failed to restore SaaS Prestashop connector ${saas_ps_file}."
                restored_ps_connectors=$((restored_ps_connectors + 1))
            fi
        done
        if [ "$restored_ps_connectors" -gt 0 ]; then
            log_success "Restored ${restored_ps_connectors} Amazonsaas Prestashop connector file(s) with Amazonsaas class imports."
        fi
    fi

    # SaaS packages must ship all three overlays; otherwise merchants get ClassNotFound on Configure.
    if [ "$PACKAGE_DIRECTORY" = "amazonsaas" ]; then
        if [ "$restored_ps_connectors" -lt 3 ]; then
            handle_error "SaaS build requires restore of all 3 Prestashop connectors with 'use Amazonsaas\\Classes\\' (got ${restored_ps_connectors}/3). Keep Amazonsaas imports in ${SOURCE_FOLDER}/classes/seller_partner/platform_connector/prestashop/{AmazonSPConnectorPSMkp,AmazonSPConnectorPSRegion,AmazonSPAuthPS}.php — do not rely on the shared connector for those use lines."
        fi
        for saas_ps_file in \
            AmazonSPConnectorPSMkp.php \
            AmazonSPConnectorPSRegion.php \
            AmazonSPAuthPS.php
        do
            if ! grep -q 'use Amazonsaas\\Classes\\' "${dest_ps_connector_dir}/${saas_ps_file}"; then
                handle_error "Packaged ${saas_ps_file} is missing Amazonsaas class imports after restore."
            fi
        done
        log_success "Verified all 3 SaaS Prestashop connectors retain Amazonsaas class imports in the package."
    fi

    # Shopify connector classes are not used by the PrestaShop module. UserConfig is not in this package.
    if [ -d "./classes/seller_partner/platform_connector/shopify" ]; then
        rm -rf "./classes/seller_partner/platform_connector/shopify"
        log_success "Removed Shopify platform connector from the package."
    fi

    # PrestaShop validator requires the context guard in every packaged PHP file.
    # Inject it only in the package. The connector source also runs outside PrestaShop.
    local sp_php=""
    local tmp_php=""
    local injected_guards=0
    if [ -d "./classes/seller_partner" ]; then
        while IFS= read -r -d '' sp_php; do
            if grep -q "_PS_VERSION_" "$sp_php"; then
                continue
            fi
            tmp_php=$(mktemp)
            if grep -qE '^namespace[[:space:]]' "$sp_php"; then
                awk '
                    BEGIN { done=0 }
                    {
                        print
                        if (!done && $0 ~ /^namespace[[:space:]]/) {
                            print "if (!defined('\''_PS_VERSION_'\'')) {"
                            print "    exit;"
                            print "}"
                            done=1
                        }
                    }
                ' "$sp_php" > "$tmp_php" || handle_error "Failed to inject PrestaShop guard into ${sp_php}."
            else
                awk '
                    function guard() {
                        print "if (!defined('\''_PS_VERSION_'\'')) {"
                        print "    exit;"
                        print "}"
                    }
                    BEGIN { state=0 }
                    {
                        if (state == 0 && $0 ~ /^<\?php/) {
                            print
                            state=1
                            next
                        }
                        if (state == 1) {
                            if ($0 ~ /^[[:space:]]*$/) {
                                print
                                next
                            }
                            if ($0 ~ /^\/\*/) {
                                print
                                state=2
                                next
                            }
                            guard()
                            print
                            state=3
                            next
                        }
                        if (state == 2) {
                            print
                            if ($0 ~ /\*\//) {
                                guard()
                                state=3
                            }
                            next
                        }
                        print
                    }
                ' "$sp_php" > "$tmp_php" || handle_error "Failed to inject PrestaShop guard into ${sp_php}."
            fi
            mv "$tmp_php" "$sp_php" || handle_error "Failed to write PrestaShop guard into ${sp_php}."
            injected_guards=$((injected_guards + 1))
        done < <(find "./classes/seller_partner" -type f -name "*.php" -print0)
        log_success "Injected PrestaShop context guard into ${injected_guards} seller_partner PHP file(s)."
    fi
}

install_composer_vendor() {
    log_info "Installing Composer dependencies..."
    if ! command -v composer &> /dev/null; then
        handle_error "composer not found. Install Composer or disable BUILD_INSTALL_COMPOSER_VENDOR."
    fi
    if [ ! -f "./composer.json" ]; then
        handle_error "composer.json not found in build directory."
    fi
    composer install --no-dev --optimize-autoloader \
        || handle_error "composer install failed."
    log_success "Composer vendor installed."
}

copy_htaccess_file() {
    log_info "Checking for .htaccess in source..."
    if [ -f "../$SOURCE_FOLDER/.htaccess" ]; then
        cp "../$SOURCE_FOLDER/.htaccess" "./" || handle_error "Failed to copy .htaccess. Check permissions."
        log_success ".htaccess copied into build."
    else
        log_info "No .htaccess in source; skipping (optional)."
    fi
}

AMAZON_PRUNE_FILES=(
    "*.php_cs.cache"
    "composer.json"
    "composer.lock"
    "desktop.ini"
    "*.chk"
    "*.dev.php"
)
AMAZON_PRUNE_DIRS_FULL=(
    ".git"
    ".gitignore"
    ".dropbox"
    ".idea"
    "demo"
    "documentation"
    "tests"
    "tools"
)
AMAZON_PRUNE_DIRS_EMPTY_KEEP=(
    "logs"
    "import"
    "labels"
    "vidr"
    "reports"
)

amazon_prune_empty_keep_dir() {
    local root="$1"
    [ -d "./$root" ] || return 0
    find "./$root" -type f ! -name "index.php" ! -name ".htaccess" -exec rm -f {} \; 2>/dev/null || true
    find "./$root" -depth -type d -empty -exec rmdir {} \; 2>/dev/null || true
}

amazon_prune() {
    log_info "Pruning dev files..."
    local name
    local find_or=()
    for name in "${AMAZON_PRUNE_FILES[@]}"; do
        [ ${#find_or[@]} -eq 0 ] && find_or=( -name "$name" ) || find_or+=( -o -name "$name" )
    done
    if [ ${#find_or[@]} -gt 0 ]; then
        find . -type f \( "${find_or[@]}" \) -exec rm -f {} \; 2>/dev/null || true
    fi
    for d in "${AMAZON_PRUNE_DIRS_FULL[@]}"; do
        [ -d "./$d" ] || [ -f "./$d" ] && rm -rf "./$d" 2>/dev/null || true
    done
    find . -name ".git*" -exec rm -rf {} \; 2>/dev/null || true
    find . -name ".idea" -type d -exec rm -rf {} + 2>/dev/null || true
    for d in "${AMAZON_PRUNE_DIRS_EMPTY_KEEP[@]}"; do
        amazon_prune_empty_keep_dir "$d"
    done
    if [ -d "./validate/xsd" ]; then
        find ./validate/xsd -name "*.xsd.gz" ! -name "amzn-base.xsd.gz" ! -name "Product.xsd.gz" -exec rm -f {} \; 2>/dev/null || true
        find ./validate/xsd -name "*.xsd" -type f -exec rm -f {} \; 2>/dev/null || true
    fi
    log_success "Pruning complete."
}

ensure_runtime_scaffold() {
    local src="../$SOURCE_FOLDER"
    log_info "Ensuring runtime scaffold (logs/, vidr/invoices/)..."
    for runtime_dir in logs vidr; do
        if [ -d "$src/$runtime_dir" ]; then
            mkdir -p "./$runtime_dir"
            rsync -av \
                --include='*/' --include='index.php' --include='.htaccess' --exclude='*' \
                "$src/$runtime_dir/" "./$runtime_dir/" \
                || handle_error "Failed to copy ${runtime_dir}/ scaffold."
        fi
    done
    if [ ! -d "./vidr/invoices" ]; then
        mkdir -p "./vidr/invoices"
        if [ -f "$src/vidr/invoices/index.php" ]; then
            cp "$src/vidr/invoices/index.php" "./vidr/invoices/" \
                || handle_error "Failed to copy vidr/invoices/index.php."
        elif [ -f "./index.php" ]; then
            cp ./index.php "./vidr/invoices/" || true
        fi
        if [ -f "$src/vidr/invoices/.htaccess" ]; then
            cp "$src/vidr/invoices/.htaccess" "./vidr/invoices/" || true
        fi
    fi
    if [ ! -f "./vidr/invoices/index.php" ]; then
        handle_error "Package is missing vidr/invoices/index.php after scaffold step."
    fi
    log_success "Runtime scaffold ready."
}

amazon_ensure_index_php() {
    if [ ! -f "./index.php" ]; then
        log_info "No index.php in package root; skipping index.php distribution."
        return
    fi
    log_info "Ensuring index.php in all subdirectories..."
    local count=0
    while IFS= read -r -d '' dir; do
        [ -f "$dir/index.php" ] && continue
        cp ./index.php "$dir/" 2>/dev/null && count=$((count + 1)) || true
    done < <(find . -mindepth 1 -type d ! -path "*/.git*" -print0 2>/dev/null)
    log_success "index.php ensured in ${count} directories."
}

amazon_download_carriers() {
    log_info "Downloading Amazon carrier settings..."
    mkdir -p ./settings/carriers
    local base_url="https://common-services-public.s3.amazonaws.com/amazon/settings/carriers"
    curl -fsS -o ./settings/carriers/amazon_codes_carriers.ini "${base_url}/amazon_codes_carriers.ini" \
        || handle_error "Failed to download amazon_codes_carriers.ini."
    curl -fsS -o ./settings/carriers/amazon_express_carriers.ini "${base_url}/amazon_express_carriers.ini" \
        || handle_error "Failed to download amazon_express_carriers.ini."
    curl -fsS -o ./settings/carriers/amazon_standard_carriers.ini "${base_url}/amazon_standard_carriers.ini" \
        || handle_error "Failed to download amazon_standard_carriers.ini."
    log_success "Carrier settings downloaded."
}

run_post_copy_steps() {
    if is_build_enabled BUILD_INTEGRATE_COMMON_DEPS; then
        integrate_dependencies
    fi

    copy_htaccess_file

    if is_build_enabled BUILD_INSTALL_COMPOSER_VENDOR; then
        install_composer_vendor
    fi

    if is_build_enabled BUILD_INTEGRATE_SELLER_PARTNER; then
        integrate_seller_partner
    fi

    if is_build_enabled BUILD_AMAZON_PRUNE; then
        amazon_prune
    fi

    if is_build_enabled BUILD_ENSURE_RUNTIME_SCAFFOLD; then
        ensure_runtime_scaffold
    fi

    if is_build_enabled BUILD_AMAZON_ENSURE_INDEX; then
        amazon_ensure_index_php
    fi

    if is_build_enabled BUILD_AMAZON_DOWNLOAD_CARRIERS; then
        amazon_download_carriers
    fi
}

verify_build_directory() {
    log_info "Verifying build directory..."
    if [ ! -d "./$PACKAGE_DIRECTORY" ]; then
        handle_error "Build directory '${PACKAGE_DIRECTORY}' is missing."
    fi
    ls -l "./$PACKAGE_DIRECTORY" | sort > /dev/null || handle_error "Cannot list '${PACKAGE_DIRECTORY}'. Check permissions."
    log_success "Build directory verified."
}

extract_package_version() {
    log_info "Reading version from main module file..."
    local main_project_file="${PACKAGE_DIRECTORY}/${PACKAGE_DIRECTORY}.php"
    if [[ ! -f "$main_project_file" ]]; then
        handle_error "Main module file not found: '${main_project_file}'."
    fi
    VERSION=$(sed -n "s/.*\$this->version\s*=\s*'\([^']*\)'.*/\1/p" "$main_project_file" | tr -d '\r')
    if [[ -z "$VERSION" ]]; then
        handle_error "Version not found in '${main_project_file}'. Set \$this->version = 'x.y.z';"
    fi
    ZIP_FILE="${PACKAGE_DIRECTORY,,}-v${VERSION}.zip"
    log_success "Version '${VERSION}'. Archive: '${ZIP_FILE}'."
}

create_archive() {
    log_info "Creating archive '${ZIP_FILE}'..."
    rm -f "$ZIP_FILE"
    local archiver_tool=""
    if command -v 7z &> /dev/null; then
        archiver_tool="7z"
    elif command -v zip &> /dev/null; then
        archiver_tool="zip"
    elif [ -x "c:\\Program Files\\WinRAR\\WinRAR.exe" ]; then
        archiver_tool="winrar"
    fi
    if [[ -z "$archiver_tool" ]]; then
        log_error "No compression tool found (7z, zip, or WinRAR)."
        read -p "Install 7z now? [y/N]: " choice
        case "$choice" in
            y|Y)
                log_info "Installing p7zip..."
                if command -v apt-get &> /dev/null; then
                    sudo apt-get update && sudo apt-get install -y p7zip-full
                elif command -v dnf &> /dev/null; then
                    sudo dnf install -y p7zip p7zip-plugins
                elif command -v yum &> /dev/null; then
                    sudo yum install -y p7zip p7zip-plugins
                elif command -v pacman &> /dev/null; then
                    sudo pacman -S --noconfirm p7zip
                elif command -v brew &> /dev/null; then
                    brew install p7zip
                else
                    handle_error "Unknown package manager. Install 7z or zip manually."
                fi
                if command -v 7z &> /dev/null; then
                    archiver_tool="7z"
                    log_success "7z installed."
                else
                    handle_error "7z still not available after install. Install manually."
                fi
                ;;
            *)
                handle_error "Install 7z, zip, or WinRAR to create the archive."
                ;;
        esac
    fi
    case "$archiver_tool" in
        "7z")
            7z a "$ZIP_FILE" "$PACKAGE_DIRECTORY/*" > /dev/null || handle_error "7z failed."
            ;;
        "zip")
            zip -r -q "$ZIP_FILE" "$PACKAGE_DIRECTORY" || handle_error "zip failed."
            ;;
        "winrar")
            "c:\\Program Files\\WinRAR\\WinRAR.exe" a -afzip "$ZIP_FILE" "$PACKAGE_DIRECTORY\\*" > /dev/null || handle_error "WinRAR failed."
            ;;
        *)
            handle_error "No archiver selected."
            ;;
    esac
    log_success "Archive created: ${ZIP_FILE}"
}

final_cleanup() {
    log_info "Removing build directory '${PACKAGE_DIRECTORY}'..."
    rm -rf "./$PACKAGE_DIRECTORY" || handle_error "Failed to remove '${PACKAGE_DIRECTORY}'."
    log_success "Cleanup done."
}

main() {
    if [ "$#" -ne 3 ]; then
        log_error "Incorrect number of arguments (expected 3)."
        log_error "Usage: $0 <source_folder> <package_directory> <package_name>"
        log_error "Example: $0 Prestashop-Cdiscount cdiscount \"PrestaShop Cdiscount\""
        log_error "Amazon SaaS profile: ./build_amazon_saas_module.sh"
        log_error "Legacy Amazon profile: ./build_amazon_module.sh"
        exit 1
    fi

    init_build_options
    build_rsync_exclude_flags

    SOURCE_FOLDER="$1"
    PACKAGE_DIRECTORY="$2"
    PACKAGE_NAME="$3"

    log_info "Build: ${PACKAGE_NAME} (source: ${SOURCE_FOLDER} → ${PACKAGE_DIRECTORY})"
    log_build_options

    prepare_directory
    copy_source_files

    cd "./$PACKAGE_DIRECTORY" || handle_error "Cannot enter build directory '${PACKAGE_DIRECTORY}'."
    run_post_copy_steps
    cd .. || handle_error "Cannot leave build directory."

    verify_build_directory
    extract_package_version
    create_archive
    final_cleanup

    log_success "Build finished: ${ZIP_FILE}"
}

main "$@"
