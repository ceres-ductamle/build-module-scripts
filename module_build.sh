#!/usr/bin/env bash
# Shared entry point for module repositories.
# Invoked by each module's scripts/build.sh as:
#   bash module_build.sh <module-repo-root> [branch]
# Run with --help for usage.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

die() {
    echo "Error: $*" >&2
    exit 1
}

usage() {
    cat <<EOF
Usage: ./scripts/build.sh [branch]

Builds this PrestaShop module ZIP with the shared build-module-scripts tool.
The module source is cloned from CodeCommit. Local uncommitted or unpushed
changes are not included.

  [branch]                 Branch to build (overrides BUILD_REF).
                           Default: BUILD_REF, else latest version branch.
  -h, --help               Show this help and exit.

Environment:
  BUILD_REF                Branch/tag to build when no [branch] argument is given.
                           Default: latest.
  BUILD_OUTPUT_DIR         Directory for the ZIP (default: current directory).
  BUILD_SCRIPTS_DIR        Path to a local build-module-scripts checkout.

Before a build, build-module-scripts is updated with git pull --ff-only.
The checkout must be clean (no uncommitted changes to tracked files).
EOF
}

resolve_target_script() {
    case "$1" in
        Prestashop-Amazon)
            TARGET_SCRIPT="build_amazon_module.sh"
            MODULE_LABEL="PrestaShop Amazon"
            ;;
        Prestashop-SAAS-Module)
            TARGET_SCRIPT="build_amazon_saas_module.sh"
            MODULE_LABEL="PrestaShop Amazon SaaS (Marketplace Plus)"
            ;;
        Prestashop-Cdiscount|PrestaShop-Cdiscount)
            TARGET_SCRIPT="build_cdiscount_module.sh"
            MODULE_LABEL="PrestaShop Cdiscount"
            ;;
        PrestaShop-Fnac)
            TARGET_SCRIPT="build_fnac_module.sh"
            MODULE_LABEL="PrestaShop Fnac"
            ;;
        Prestashop-Mirakl-v2)
            TARGET_SCRIPT="build_mirakl_module.sh"
            MODULE_LABEL="PrestaShop Mirakl"
            ;;
        Prestashop-Spartoo)
            TARGET_SCRIPT="build_spartoo_module.sh"
            MODULE_LABEL="PrestaShop Spartoo"
            ;;
        Prestashop-Priceminister)
            TARGET_SCRIPT="build_rakuten_france_module.sh"
            MODULE_LABEL="PrestaShop Rakuten France"
            ;;
        PrestaShop-Sonice-Pro)
            TARGET_SCRIPT="build_sonice_pro_module.sh"
            MODULE_LABEL="PrestaShop SoNice Pro"
            ;;
        PrestaShop-SoNice-Etiquetage)
            TARGET_SCRIPT="build_sonice_etiquetage_module.sh"
            MODULE_LABEL="PrestaShop SoNice Etiquetage"
            ;;
        PrestaShop-SoNice-Retour|PrestaShop-Sonice-Retour)
            TARGET_SCRIPT="build_sonice_retour_module.sh"
            MODULE_LABEL="PrestaShop SoNice Retour"
            ;;
        PrestaShop-SoNice-Suivi)
            TARGET_SCRIPT="build_sonice_suivi_de_colis_module.sh"
            MODULE_LABEL="PrestaShop SoNice Suivi de Colis"
            ;;
        PrestaShop-Soliberte)
            TARGET_SCRIPT="build_so_colissimo_liberte_module.sh"
            MODULE_LABEL="PrestaShop So Colissimo Liberte"
            ;;
        PrestaShop-Soflexibility)
            TARGET_SCRIPT="build_so_colissimo_flexibilite_module.sh"
            MODULE_LABEL="PrestaShop So Colissimo Flexibilite"
            ;;
        *)
            die "Unknown module repository folder '$1'. Expected a supported module checkout name."
            ;;
    esac
}

update_shared_scripts() {
    [ -d "${SCRIPT_DIR}/.git" ] \
        || die "${SCRIPT_DIR} is not a git checkout of build-module-scripts."

    if [ -n "$(git -C "${SCRIPT_DIR}" status --porcelain --untracked-files=no)" ]; then
        die "${SCRIPT_DIR} has uncommitted changes to tracked files. Commit or stash them before building."
    fi

    echo "Updating build-module-scripts in ${SCRIPT_DIR}..."
    GIT_TERMINAL_PROMPT=0 git -C "${SCRIPT_DIR}" pull --ff-only \
        || die "Could not update ${SCRIPT_DIR} (git pull --ff-only failed)."
}

[ "$#" -ge 1 ] || die "Missing module repository root. Run this through ./scripts/build.sh."

REPO_ROOT="$1"
shift
[ -d "${REPO_ROOT}" ] || die "Module repository root not found: ${REPO_ROOT}"
REPO_ROOT="$(cd "${REPO_ROOT}" && pwd)"

BRANCH_ARG=""
if [ "$#" -gt 0 ]; then
    case "$1" in
        -h|--help)
            usage
            exit 0
            ;;
        -*)
            usage >&2
            die "Unknown option '$1'."
            ;;
        *)
            BRANCH_ARG="$1"
            ;;
    esac
    [ "$#" -le 1 ] || die "Too many arguments. Run ./scripts/build.sh --help."
fi

resolve_target_script "$(basename "${REPO_ROOT}")"

if [ "${MODULE_BUILD_UPDATED:-0}" != "1" ]; then
    update_shared_scripts
    export MODULE_BUILD_UPDATED=1
    exec bash "${SCRIPT_DIR}/module_build.sh" "${REPO_ROOT}" ${BRANCH_ARG:+"${BRANCH_ARG}"}
fi

if [ -n "${BRANCH_ARG}" ]; then
    REF="${BRANCH_ARG}"
elif [ -n "${BUILD_REF:-}" ]; then
    REF="${BUILD_REF}"
else
    REF="latest"
fi

export BUILD_REF="${REF}"
BUILD_OUTPUT_DIR="${BUILD_OUTPUT_DIR:-$(pwd)}"
mkdir -p "${BUILD_OUTPUT_DIR}"
BUILD_OUTPUT_DIR="$(cd "${BUILD_OUTPUT_DIR}" && pwd)"
export BUILD_OUTPUT_DIR

for f in "${TARGET_SCRIPT}" build_module.sh; do
    [ -f "${SCRIPT_DIR}/${f}" ] || die "${SCRIPT_DIR}/${f} not found."
done

echo "Building ${MODULE_LABEL}: BUILD_REF=${BUILD_REF}, output=${BUILD_OUTPUT_DIR}"
echo "Using build-module-scripts: ${SCRIPT_DIR}"
exec bash "${SCRIPT_DIR}/${TARGET_SCRIPT}"
