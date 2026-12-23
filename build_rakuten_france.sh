#!/bin/bash

# Color definitions for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'  # No Color

# Log functions
log_info() {
    echo -e "[INFO]    $(date +'%Y-%m-%d %H:%M:%S') ${YELLOW}$1${NC}"
}

log_success() {
    echo -e "[SUCCESS] $(date +'%Y-%m-%d %H:%M:%S') ${GREEN}$1${NC}"
}

log_error() {
    echo -e "[ERROR]   $(date +'%Y-%m-%d %H:%M:%S') ${RED}$1${NC}"
}

# Script parameters
SOURCE_FOLDER="Prestashop-Priceminister"
MODULE_DIRECTORY="priceminister"
MODULE_NAME="Rakuten France"

# ======================================================================
# Step 1: Start the build process
# ======================================================================
log_info "Starting the build process for module '${MODULE_NAME}'..."
log_info "Source folder: '${SOURCE_FOLDER}'"
log_info "Build target folder: '${MODULE_DIRECTORY}'"

# ======================================================================
# Step 2: Clean up the target directory
# ======================================================================
log_info "Clearing any existing build folder '${MODULE_DIRECTORY}'..."
rm -rf "./$MODULE_DIRECTORY" || handle_error "Unable to remove old build folder '${MODULE_DIRECTORY}'."
mkdir "$MODULE_DIRECTORY" || handle_error "Failed to create target build folder '${MODULE_DIRECTORY}'."
log_success "Cleaned and prepared target folder '${MODULE_DIRECTORY}'."

# ======================================================================
# Step 3: Copy source files to the target directory
# ======================================================================
log_info "Copying module source files (excluding unnecessary items)..."
if command -v rsync &> /dev/null; then
    log_info "Using rsync for optimized file synchronization..."
    rsync -av --exclude=".git" --exclude="vendor" --exclude="sh" --exclude=".idea" \
          --exclude=".gitignore" --exclude=".php_cs.cache" --exclude=".php-cs-fixer.dist.php" \
          --exclude=".php-cs-fixer.cache" --exclude=".dropbox" --exclude="desktop.ini" \
          "./$SOURCE_FOLDER/" "./$MODULE_DIRECTORY/" | sort || handle_error "Failed to copy files from '${SOURCE_FOLDER}'."
else
    log_info "Using standard cp for file copying..."
    find "./$SOURCE_FOLDER/" -type f ! -path "*/.git/*" ! -path "*/vendor/*" ! -path "*/sh/*" \
         ! -path "*/.idea/*" ! -name ".gitignore" ! -name ".php_cs.cache" ! -name ".php-cs-fixer.dist.php" \
         ! -name ".php-cs-fixer.cache" ! -name ".dropbox" ! -name "desktop.ini" | sort | while read -r file; do
        target="./$MODULE_DIRECTORY/${file#./$SOURCE_FOLDER/}"
        mkdir -p "$(dirname "$target")" || handle_error "Failed to create directory for '$target'."
        cp "$file" "$target" || handle_error "Failed to copy '$file' to '$target'."
        log_info "Copying: $file -> $target"
    done
fi
log_success "Source files successfully copied to '${MODULE_DIRECTORY}'."

# ======================================================================
# Step 4: Set up common dependencies
# ======================================================================
log_info "Adding common dependencies for shared functionalities..."
cd "./$MODULE_DIRECTORY" || handle_error "Unable to access '${MODULE_DIRECTORY}'."
rm -rf "./common" || handle_error "Failed to clean up the existing 'common' folder."
mkdir "common" || handle_error "Failed to create 'common' dependencies folder."
cp ../Prestashop-Marketplaces-Common-Classes/*.php "common/" || handle_error "Failed to copy common PHP files."
cp ../Prestashop-Marketplaces-Common-Classes/*.txt "common/" || handle_error "Failed to copy common text files."
log_success "Common dependencies set up successfully in the 'common' folder."

# ======================================================================
# Step 5: Handle presence of .htaccess file
# ======================================================================
log_info "Checking for '.htaccess' file in the source directory..."
if [ -f "./$SOURCE_FOLDER/.htaccess" ]; then
    cp "./$SOURCE_FOLDER/.htaccess" "./$MODULE_DIRECTORY/" || handle_error "Failed to copy '.htaccess' file."
    log_success ".htaccess file copied successfully."
else
    log_info "No '.htaccess' file found in the source directory. Skipping this step."
fi

# ======================================================================
# Step 6: Validate the target directory
# ======================================================================
log_info "Verifying contents of the target build folder..."
cd .. || handle_error "Failed to return to the parent directory."
if [ ! -d "./$MODULE_DIRECTORY" ]; then
    handle_error "Expected target directory '${MODULE_DIRECTORY}' is missing."
fi
ls -l "./$MODULE_DIRECTORY" | sort || handle_error "Could not list the contents of '${MODULE_DIRECTORY}'."
log_success "Build folder verification complete."

# ======================================================================
# Step 7: Extract module version information
# ======================================================================
log_info "Extracting module version from '${MODULE_DIRECTORY}/${MODULE_DIRECTORY}.php'..."
module_main_file="${MODULE_DIRECTORY}/${MODULE_DIRECTORY}.php"
if [[ -f "$module_main_file" ]]; then
    version=$(sed -n "s/.*\$this->version\s*=\s*'\([^']*\)'.*/\1/p" "$module_main_file" | tr -d '\r')
    if [[ -z "$version" ]]; then
        handle_error "Version information not found. Ensure 'this->version' is defined in '${module_main_file}'."
    fi
else
    handle_error "Main module file '${module_main_file}' is missing."
fi
zip_file="rakuten-v${version}.zip"
log_success "Module version '${version}' extracted from the source file."

# ======================================================================
# Step 8: Archive the directory
# ======================================================================
log_info "Archiving the module directory into '${zip_file}'..."
if command -v 7z &> /dev/null; then
    7z a "$zip_file" "$MODULE_DIRECTORY/*" || handle_error "Archiving with 7z failed."
elif [ -x "c:\\Program Files\\WinRAR\\WinRAR.exe" ]; then
    "c:\\Program Files\\WinRAR\\WinRAR.exe" a -afzip "$zip_file" "$MODULE_DIRECTORY\\*" || handle_error "Archiving with WinRAR failed."
elif command -v zip &> /dev/null; then
    zip -r "$zip_file" "$MODULE_DIRECTORY" || handle_error "Archiving with zip failed."
else
    handle_error "No compression tools available. Install 7z, WinRAR, or zip to proceed."
fi
log_success "Module successfully archived into '${zip_file}'."

# ======================================================================
# Final Cleanup
# ======================================================================
log_info "Cleaning up temporary build folder '${MODULE_DIRECTORY}'..."
rm -rf "./$MODULE_DIRECTORY" || handle_error "Failed to remove temporary build directory."
log_success "Temporary files removed. Build process for '${MODULE_NAME}' completed successfully."
