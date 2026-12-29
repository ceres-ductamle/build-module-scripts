echo "Building CDiscount in"
pwd;
rm -rf ./cdiscount
mkdir cdiscount

echo "Copying file..."
cp -r ./Prestashop-Cdiscount/* ./cdiscount
cp ./Prestashop-Cdiscount/.htaccess ./cdiscount
cd ./cdiscount
rm -rf ./common
mkdir common
cp ../Prestashop-Marketplaces-Common-Classes/*.php common/
cp ../Prestashop-Marketplaces-Common-Classes/*.txt common/

echo "Prunning file..."
rm -f support/*
find . -name ".php_cs.cache" -or -name ".gitignore" -or -name ".dropbox" -or -name ".idea" -or -name ".git" -or -name "desktop.ini" -or -name "*.chk" -or -name "*.dev.php" -type f | xargs rm -f
find . -mindepth 1 -type d -exec test ! -e "{}/index.php" ';' -exec cp ./index.php {} \; -print

zip="cdiscount-v`grep '\const CDISCOUNT_CURRENT_VERSION\s*=\s*' cdiscount.php | sed \"s/^.*=\s*'\([^']*\)'.*/\1/g\"`.zip";
echo "Building CDiscount: $zip...";
# Remove old file if exist
test -f "../$zip" && rm -f "../$zip";
cd .. && "c:\Program Files\WinRAR\WinRAR.exe" a -afzip -df $zip -DestinationPath cdiscount && echo "$zip successfully created" || "zip $zip failed";
rm -rf ./cdiscount
