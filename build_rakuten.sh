echo "Building Rakuten France / PriceMinister in"
pwd;
rm -rf ./priceminister
mkdir priceminister

echo "Copying file..."
cp -r ./Prestashop-Priceminister/* ./priceminister

echo "Copying .htaccess file..."
cp ./Prestashop-Priceminister/.htaccess ./priceminister

cd ./priceminister
rm -rf ./common
mkdir common
cp ../Prestashop-Marketplaces-Common-Classes/*.php common/
cp ../Prestashop-Marketplaces-Common-Classes/*.txt common/

echo "Prunning file..."
find . -name ".php_cs.cache" -or -name ".gitignore" -or -name ".dropbox" -or -name ".idea" -or -name ".git" -or -name "desktop.ini" -or -name "*.chk" -or -name "*.dev.php" -type f | xargs rm -fv 
find . -mindepth 1 -type d -exec test ! -e "{}/index.php" ';' -exec cp ./index.php {} \; -print


zip="rakuten-v`grep '\$this->version\s*=\s*' priceminister.php | sed \"s/^.*=\s*'\([^']*\)'.*/\1/g\"`.zip";
echo "Building Rakuten France / PriceMinister: $zip...";
test -f "../$zip" && rm -f "../$zip";
cd .. && "c:\Program Files\WinRAR\WinRAR.exe" a -afzip -df $zip -DestinationPath priceminister && echo "$zip successfully created" || "zip $zip failed";
rm -rf ./priceminister
