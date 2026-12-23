echo "Building Mirakl in"
pwd;
rm -rf ./mirakl
mkdir mirakl

echo "Copying file..."
cp -r ./Prestashop-Mirakl-v2/* ./mirakl
cp ./Prestashop-Mirakl-v2/.htaccess ./mirakl
cd ./mirakl
rm -rf ./common
mkdir common
cp ../Prestashop-Marketplaces-Common-Classes/*.php common/
cp ../Prestashop-Marketplaces-Common-Classes/*.txt common/

echo "Prunning file..."
rm -rf resources
find . -name ".php_cs.cache" -or -name ".gitignore" -or -name ".dropbox" -or -name ".idea" -or -name ".git" -or -name "desktop.ini" -or -name "*.chk" -or -name "*.dev.php" -type f | xargs rm -fv 
find . -mindepth 1 -type d -exec test ! -e "{}/index.php" ';' -exec cp ./index.php {} \; -print


zip="mirakl-v`grep '\$this->version\s*=\s*' mirakl.php | sed \"s/^.*=\s*'\([^']*\)'.*/\1/g\"`.zip";
echo "Building mirakl: $zip...";
# Remove old file if exist
test -f "../$zip" && rm -f "../$zip";
cd .. && zip -qr $zip mirakl && echo "$zip successfully created" || "zip $zip failed";
rm -rf ./mirakl
