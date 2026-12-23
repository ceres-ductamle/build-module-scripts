#!/bin/bash

# =================================================================================
# GENERAL-PURPOSE BUILD AUTOMATION SCRIPT
#
# Packages a PrestaShop marketplace module for distribution: clones source from
# CodeCommit, copies files (excluding dev artifacts), optional shared common/
# integration, optional post-copy steps, then creates a versioned ZIP.
#
# WORKFLOW:
#   1. Clone the module (and optional common / seller_partner repos) from CodeCommit.
#   2. Prepare build dir, copy source with rsync.
#   3. [Inside build dir] Optional steps driven by BUILD_* env flags (see below).
#   4. Extract version from main PHP, create ZIP next to this script, remove work dir.
#
# USAGE:
#   ./build_module.sh <codecommit_repo> <package_directory> <package_name>
#
# Git / clone env:
#   BUILD_REF                 Module branch/tag. Default: latest version branch, else master/main
#   BUILD_COMMON_REF          Common-classes ref. Default: master, else main
#   BUILD_SPAPI_REF           shopify-amazon-spapi-connector ref. Default: master, else main
#   BUILD_GIT_BASE            Default: https://git-codecommit.us-east-1.amazonaws.com/v1/repos
#   BUILD_MODULE_URL          Full module clone URL override
#   BUILD_COMMON_URL          Full common-classes clone URL override
#   BUILD_SPAPI_URL           Full connector clone URL override
#   BUILD_OUTPUT_DIR          ZIP output directory. Default: directory of this script
#
# CodeCommit credentials stay outside this repo (AWS profile / Git credential helper).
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
#   BUILD_REF=master ./build_amazon_module.sh
# =================================================================================

# --- Configuration ---
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_GIT_BASE="${BUILD_GIT_BASE:-https://git-codecommit.us-east-1.amazonaws.com/v1/repos}"
COMMON_REPO_NAME="Prestashop-Marketplaces-Common-Classes"
SPAPI_REPO_NAME="shopify-amazon-spapi-connector"

COMMON_DEPS_PATH=""
SHOPIFY_SPAPI_PATH=""
WORK_DIR=""
CLONE_ROOT=""
OUTPUT_DIR=""
SOURCE_REPO_NAME=""
MODULE_CLONE_REF=""
RESOLVED_REF=""
ZIP_PATH=""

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
ACTIVE_EXCLUDE_SEGMENTS=()

build_rsync_exclude_flags() {
    RSYNC_EXCLUDE_FLAGS=()
    ACTIVE_EXCLUDE_SEGMENTS=()
    local _seg
    for _seg in "${BUILD_EXCLUDE_SEGMENTS[@]}"; do
        if [ "$_seg" = "documentation" ] && [ "${BUILD_INCLUDE_DOCUMENTATION:-0}" = "1" ]; then
            continue
        fi
        ACTIVE_EXCLUDE_SEGMENTS+=( "$_seg" )
        RSYNC_EXCLUDE_FLAGS+=( --exclude="$_seg" )
    done
}

build_rsync_exclude_flags

path_matches_exclude() {
    local name="$1"
    shift
    local pattern=""
    for pattern in "$@"; do
        pattern="${pattern#--exclude=}"
        # shellcheck disable=SC2254
        case "$name" in
            $pattern) return 0 ;;
        esac
    done
    return 1
}

prune_excluded_paths() {
    local root="$1"
    shift
    local path=""
    local base=""
    [ -d "$root" ] || return 0
    while IFS= read -r -d '' path; do
        base="$(basename "$path")"
        if [ -e "$path" ] && path_matches_exclude "$base" "$@"; then
            rm -rf "$path"
        fi
    done < <(find "$root" -mindepth 1 -print0)
}

sync_tree() {
    local src="$1"
    local dest="$2"
    shift 2
    mkdir -p "$dest" || handle_error "Failed to create '${dest}'."
    if command -v rsync &> /dev/null; then
        rsync -a "${RSYNC_EXCLUDE_FLAGS[@]}" "$@" "${src}/" "${dest}/" \
            || handle_error "rsync failed to copy files from '${src}'."
        return
    fi
    cp -a "${src}/." "${dest}/" || handle_error "Failed to copy files from '${src}'."
    prune_excluded_paths "$dest" "${ACTIVE_EXCLUDE_SEGMENTS[@]}" "$@"
}

sync_runtime_scaffold_dir() {
    local src="$1"
    local dest="$2"
    mkdir -p "$dest" || handle_error "Failed to create '${dest}'."
    if command -v rsync &> /dev/null; then
        rsync -a \
            --include='*/' --include='index.php' --include='.htaccess' --exclude='*' \
            "${src}/" "${dest}/" \
            || handle_error "Failed to copy runtime scaffold from '${src}'."
        return
    fi
    local file=""
    local rel=""
    while IFS= read -r -d '' file; do
        rel="${file#${src}/}"
        mkdir -p "${dest}/$(dirname "$rel")" || handle_error "Failed to create scaffold path for '${rel}'."
        cp "$file" "${dest}/${rel}" || handle_error "Failed to copy scaffold file '${file}'."
    done < <(find "$src" \( -name 'index.php' -o -name '.htaccess' \) -type f -print0)
}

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

cleanup_work_dir() {
    if [ -n "${WORK_DIR:-}" ] && [ -d "$WORK_DIR" ]; then
        rm -rf "$WORK_DIR"
    fi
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
    : "${BUILD_REF:=latest}"
    : "${BUILD_COMMON_REF:=}"
    : "${BUILD_SPAPI_REF:=}"
}

is_build_enabled() {
    [ "${!1:-0}" = "1" ]
}

log_build_options() {
    log_info "Build options: common_deps=${BUILD_INTEGRATE_COMMON_DEPS} seller_partner=${BUILD_INTEGRATE_SELLER_PARTNER} composer_vendor=${BUILD_INSTALL_COMPOSER_VENDOR} prune=${BUILD_AMAZON_PRUNE} runtime_scaffold=${BUILD_ENSURE_RUNTIME_SCAFFOLD} index_php=${BUILD_AMAZON_ENSURE_INDEX} carriers=${BUILD_AMAZON_DOWNLOAD_CARRIERS} documentation=${BUILD_INCLUDE_DOCUMENTATION}"
}

canonical_repo_name() {
    case "$1" in
        PrestaShop-Cdiscount|Prestashop-Cdiscount)
            echo "Prestashop-Cdiscount"
            ;;
        PrestaShop-Sonice-Retour|PrestaShop-SoNice-Retour)
            echo "PrestaShop-SoNice-Retour"
            ;;
        *)
            echo "$1"
            ;;
    esac
}

repo_clone_url() {
    local repo_name="$1"
    local override_url="$2"
    if [ -n "$override_url" ]; then
        echo "$override_url"
        return
    fi
    echo "${BUILD_GIT_BASE%/}/${repo_name}"
}

REMOTE_BRANCH_NAMES=()

load_remote_branch_names() {
    local url="$1"
    local heads=""
    REMOTE_BRANCH_NAMES=()
    heads="$(GIT_TERMINAL_PROMPT=0 git ls-remote --heads "$url")" \
        || handle_error "Cannot list branches for '${url}'. Check CodeCommit credentials and repository name."
    local line=""
    local ref=""
    while IFS= read -r line; do
        [ -n "$line" ] || continue
        ref="${line#*$'\t'}"
        ref="${ref#refs/heads/}"
        [ -n "$ref" ] && REMOTE_BRANCH_NAMES+=( "$ref" )
    done <<< "$heads"
    [ "${#REMOTE_BRANCH_NAMES[@]}" -gt 0 ] || handle_error "No branches found on '${url}'."
}

remote_has_branch() {
    local branch="$1"
    local name=""
    for name in "${REMOTE_BRANCH_NAMES[@]}"; do
        [ "$name" = "$branch" ] && return 0
    done
    return 1
}

resolve_default_branch() {
    if remote_has_branch "master"; then
        RESOLVED_REF="master"
        return
    fi
    if remote_has_branch "main"; then
        RESOLVED_REF="main"
        return
    fi
    handle_error "Neither master nor main exists on the remote."
}

is_pure_version_branch() {
    [[ "$1" =~ ^v?[0-9]+(\.[0-9]+){1,3}$ ]]
}

resolve_latest_version_branch() {
    local name=""
    local key=""
    local best_name=""
    local best_key=""
    local higher=""

    for name in "${REMOTE_BRANCH_NAMES[@]}"; do
        is_pure_version_branch "$name" || continue
        key="${name#v}"
        if [ -z "$best_name" ]; then
            best_name="$name"
            best_key="$key"
            continue
        fi
        higher="$(printf '%s\n%s\n' "$best_key" "$key" | sort -V | tail -n 1)"
        if [ "$higher" = "$key" ] && [ "$key" != "$best_key" ]; then
            best_name="$name"
            best_key="$key"
        elif [ "$key" = "$best_key" ] && [[ "$name" == v* ]] && [[ "$best_name" != v* ]]; then
            best_name="$name"
        fi
    done

    RESOLVED_REF="$best_name"
}

resolve_module_ref() {
    local requested="${BUILD_REF:-latest}"
    if [ "$requested" != "latest" ]; then
        remote_has_branch "$requested" || handle_error "Requested BUILD_REF '${requested}' was not found on the module remote."
        RESOLVED_REF="$requested"
        return
    fi
    resolve_latest_version_branch
    if [ -n "$RESOLVED_REF" ]; then
        return
    fi
    resolve_default_branch
}

resolve_dependency_ref() {
    local requested="$1"
    if [ -n "$requested" ] && [ "$requested" != "latest" ]; then
        remote_has_branch "$requested" || handle_error "Requested dependency ref '${requested}' was not found on the remote."
        RESOLVED_REF="$requested"
        return
    fi
    if [ "$requested" = "latest" ]; then
        resolve_latest_version_branch
        if [ -n "$RESOLVED_REF" ]; then
            return
        fi
    fi
    resolve_default_branch
}

clone_repo() {
    local url="$1"
    local ref="$2"
    local dest="$3"
    log_info "Cloning ${url} @ ${ref}..."
    GIT_TERMINAL_PROMPT=0 git clone --depth 1 --branch "$ref" --single-branch "$url" "$dest" \
        || handle_error "git clone failed for '${url}' (ref '${ref}'). Check CodeCommit credentials and branch name."
    log_success "Cloned ${url} @ ${ref} ($(git -C "$dest" rev-parse --short HEAD))."
}

prepare_work_dir() {
    command -v git &> /dev/null || handle_error "git is required."
    WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/prestashop-module-build.XXXXXX")" \
        || handle_error "Failed to create temporary work directory."
    CLONE_ROOT="${WORK_DIR}/clones"
    mkdir -p "$CLONE_ROOT" || handle_error "Failed to create clone directory."
    trap cleanup_work_dir EXIT
    log_info "Work directory: ${WORK_DIR}"
}

fetch_sources() {
    local module_url=""
    local common_url=""
    local spapi_url=""
    local common_ref=""
    local spapi_ref=""

    SOURCE_REPO_NAME="$(canonical_repo_name "$SOURCE_FOLDER")"
    module_url="$(repo_clone_url "$SOURCE_REPO_NAME" "${BUILD_MODULE_URL:-}")"
    load_remote_branch_names "$module_url"
    resolve_module_ref
    MODULE_CLONE_REF="$RESOLVED_REF"
    log_info "Module repo '${SOURCE_REPO_NAME}' → ref '${MODULE_CLONE_REF}'"
    clone_repo "$module_url" "$MODULE_CLONE_REF" "${CLONE_ROOT}/${SOURCE_REPO_NAME}"
    SOURCE_FOLDER="${CLONE_ROOT}/${SOURCE_REPO_NAME}"

    if is_build_enabled BUILD_INTEGRATE_COMMON_DEPS; then
        common_url="$(repo_clone_url "$COMMON_REPO_NAME" "${BUILD_COMMON_URL:-}")"
        load_remote_branch_names "$common_url"
        resolve_dependency_ref "${BUILD_COMMON_REF:-}"
        common_ref="$RESOLVED_REF"
        clone_repo "$common_url" "$common_ref" "${CLONE_ROOT}/${COMMON_REPO_NAME}"
        COMMON_DEPS_PATH="${CLONE_ROOT}/${COMMON_REPO_NAME}"
    fi

    if is_build_enabled BUILD_INTEGRATE_SELLER_PARTNER; then
        spapi_url="$(repo_clone_url "$SPAPI_REPO_NAME" "${BUILD_SPAPI_URL:-}")"
        load_remote_branch_names "$spapi_url"
        resolve_dependency_ref "${BUILD_SPAPI_REF:-}"
        spapi_ref="$RESOLVED_REF"
        clone_repo "$spapi_url" "$spapi_ref" "${CLONE_ROOT}/${SPAPI_REPO_NAME}"
        SHOPIFY_SPAPI_PATH="${CLONE_ROOT}/${SPAPI_REPO_NAME}"
    fi
}

prepare_directory() {
    log_info "Preparing build directory '${PACKAGE_DIRECTORY}'..."
    rm -rf "./$PACKAGE_DIRECTORY" || handle_error "Failed to remove '${PACKAGE_DIRECTORY}'. Check permissions."
    mkdir "$PACKAGE_DIRECTORY" || handle_error "Failed to create '${PACKAGE_DIRECTORY}'. Check permissions."
    log_success "Build directory ready."
}

copy_source_files() {
    log_info "Copying source files (excluding dev artifacts)..."
    sync_tree "${SOURCE_FOLDER}" "./$PACKAGE_DIRECTORY"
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
        sync_tree "${COMMON_DEPS_PATH}" "common"
        if [ -n "$module_common_backup" ] && [ -d "$module_common_backup" ]; then
            log_info "Overlaying module-specific common/ files..."
            sync_tree "${module_common_backup}" "common"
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
        handle_error "shopify-amazon-spapi-connector clone not found at '${SHOPIFY_SPAPI_PATH}'."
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
    sync_tree "${SHOPIFY_SPAPI_PATH}" "./classes/seller_partner" "${seller_partner_exclude[@]}"
    log_success "seller_partner integrated (connector overwrite complete)."

    # Connector ships a global IAmazonSellerPartnerLogger. SaaS AmazonLogger (PS8) requires
    # Amazonsaas\Classes\SellerPartner\IAmazonSellerPartnerLogger — restore that pairing from
    # module source when present, otherwise the ZIP reintroduces the ClassNotFoundError.
    local module_logger_iface="${SOURCE_FOLDER}/classes/seller_partner/IAmazonSellerPartnerLogger.php"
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
    local saas_ps_connector_dir="${SOURCE_FOLDER}/classes/seller_partner/platform_connector/prestashop"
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
            handle_error "SaaS build requires restore of all 3 Prestashop connectors with 'use Amazonsaas\\Classes\\' (got ${restored_ps_connectors}/3). Keep Amazonsaas imports in ${SOURCE_REPO_NAME}/classes/seller_partner/platform_connector/prestashop/{AmazonSPConnectorPSMkp,AmazonSPConnectorPSRegion,AmazonSPAuthPS}.php — do not rely on the shared connector for those use lines."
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
    if [ -f "${SOURCE_FOLDER}/.htaccess" ]; then
        cp "${SOURCE_FOLDER}/.htaccess" "./" || handle_error "Failed to copy .htaccess. Check permissions."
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
    local src="$SOURCE_FOLDER"
    log_info "Ensuring runtime scaffold (logs/, vidr/invoices/)..."
    for runtime_dir in logs vidr; do
        if [ -d "$src/$runtime_dir" ]; then
            mkdir -p "./$runtime_dir"
            sync_runtime_scaffold_dir "$src/$runtime_dir" "./$runtime_dir"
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
    ZIP_PATH="${OUTPUT_DIR}/${ZIP_FILE}"
    log_success "Version '${VERSION}'. Archive: '${ZIP_PATH}'."
}

create_archive() {
    log_info "Creating archive '${ZIP_PATH}'..."
    rm -f "$ZIP_PATH"
    local archiver_tool=""
    if command -v 7z &> /dev/null; then
        archiver_tool="7z"
    elif command -v zip &> /dev/null; then
        archiver_tool="zip"
    elif [ -x "c:\\Program Files\\WinRAR\\WinRAR.exe" ]; then
        archiver_tool="winrar"
    fi
    if [[ -z "$archiver_tool" ]]; then
        handle_error "No compression tool found (7z, zip, or WinRAR)."
    fi
    case "$archiver_tool" in
        "7z")
            7z a "$ZIP_PATH" "$PACKAGE_DIRECTORY/*" > /dev/null || handle_error "7z failed."
            ;;
        "zip")
            zip -r -q "$ZIP_PATH" "$PACKAGE_DIRECTORY" || handle_error "zip failed."
            ;;
        "winrar")
            "c:\\Program Files\\WinRAR\\WinRAR.exe" a -afzip "$ZIP_PATH" "$PACKAGE_DIRECTORY\\*" > /dev/null || handle_error "WinRAR failed."
            ;;
        *)
            handle_error "No archiver selected."
            ;;
    esac
    log_success "Archive created: ${ZIP_PATH}"
}

final_cleanup() {
    log_info "Removing build directory '${PACKAGE_DIRECTORY}'..."
    rm -rf "./$PACKAGE_DIRECTORY" || handle_error "Failed to remove '${PACKAGE_DIRECTORY}'."
    log_success "Cleanup done."
}

main() {
    if [ "$#" -ne 3 ]; then
        log_error "Incorrect number of arguments (expected 3)."
        log_error "Usage: $0 <codecommit_repo> <package_directory> <package_name>"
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
    OUTPUT_DIR="${BUILD_OUTPUT_DIR:-$SCRIPT_DIR}"
    mkdir -p "$OUTPUT_DIR" || handle_error "Failed to create output directory '${OUTPUT_DIR}'."
    OUTPUT_DIR="$(cd "$OUTPUT_DIR" && pwd)"

    log_info "Build: ${PACKAGE_NAME} (repo: ${SOURCE_FOLDER} → ${PACKAGE_DIRECTORY})"
    log_info "ZIP output directory: ${OUTPUT_DIR}"
    log_build_options

    prepare_work_dir
    fetch_sources

    cd "$WORK_DIR" || handle_error "Cannot enter work directory '${WORK_DIR}'."
    prepare_directory
    copy_source_files

    cd "./$PACKAGE_DIRECTORY" || handle_error "Cannot enter build directory '${PACKAGE_DIRECTORY}'."
    run_post_copy_steps
    cd .. || handle_error "Cannot leave build directory."

    verify_build_directory
    extract_package_version
    create_archive
    final_cleanup

    log_success "Build finished: ${ZIP_PATH}"
}

main "$@"
