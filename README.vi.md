# Script build module PrestaShop

Đóng gói module PrestaShop thành file ZIP để phát hành. Script clone source từ AWS CodeCommit, loại file dev, tích hợp dependency khi cần, rồi tạo ZIP cạnh các file build.

Có thể chạy từ bất kỳ thư mục nào. Không cần checkout sẵn source module trên máy.

Hướng dẫn tiếng Anh: [README.md](README.md)

## Yêu cầu

- `bash` (Git Bash trên Windows)
- `git`
- Quyền clone CodeCommit (`us-east-1`)
- `7z`, `zip`, hoặc WinRAR
- `rsync` nếu có; nếu không, script tự copy bằng `cp`
- `composer` khi build Amazon SaaS
- `curl` khi build Amazon SaaS (tải carrier INI)

Trên Windows, dùng **Git Bash**. WSL chỉ chạy được khi WSL cũng có credential CodeCommit.

## Credential CodeCommit

Không ghi access key vào repo này.

Máy build cần clone được:

```text
https://git-codecommit.us-east-1.amazonaws.com/v1/repos/<repo>
```

Cách thường dùng trên Windows:

1. Cài Git for Windows (có Git Credential Manager).
2. Lưu AWS credential trên máy, ví dụ `%USERPROFILE%\.aws\credentials`.
3. Cho Git dùng helper CodeCommit nếu chưa có:

```bash
git config --global credential.helper manager
```

Hoặc helper AWS:

```bash
git config --global credential.helper "!aws codecommit credential-helper $@"
git config --global credential.UseHttpPath true
```

Kiểm tra nhanh:

```bash
git ls-remote --heads https://git-codecommit.us-east-1.amazonaws.com/v1/repos/Prestashop-Cdiscount
```

Nếu lệnh này hỏi username/password hoặc báo lỗi quyền, build sẽ dừng ở bước clone.

## Build từ source module

Mỗi repo module được hỗ trợ có cùng file bootstrap `scripts/build.sh`.
Đứng tại thư mục gốc module, trong Git Bash:

```bash
./scripts/build.sh              # branch version mới nhất
./scripts/build.sh v5.4.47      # branch đã push lên CodeCommit
./scripts/build.sh --help
```

Bootstrap tìm repo này theo thứ tự:

1. `$BUILD_SCRIPTS_DIR`, nếu đã set
2. `../build-module-scripts`, cạnh repo module
3. `${XDG_CACHE_HOME:-$HOME/.cache}/build-module-scripts`, clone từ GitHub

Sau đó chạy `module_build.sh`: luôn cập nhật checkout này bằng
`git pull --ff-only`, rồi map tên thư mục module sang profile
`build_*_module.sh` tương ứng. Checkout script chung không được còn
thay đổi chưa commit trên file đã track.

ZIP được ghi vào thư mục đang đứng. Build clone module từ CodeCommit,
nên phải commit và push thay đổi local trước. Thư mục `scripts/` bị loại khỏi ZIP.

## Build từ repo này

Mở Git Bash, chạy wrapper tương ứng. Không cần `cd` vào thư mục script.

```bash
"/c/Users/Windows 10/projects/prestashop/build-module-scripts/build_cdiscount_module.sh"
"/c/Users/Windows 10/projects/prestashop/build-module-scripts/build_amazon_module.sh"
"/c/Users/Windows 10/projects/prestashop/build-module-scripts/build_amazon_saas_module.sh"
```

Nếu đang đứng trong thư mục script:

```bash
./build_cdiscount_module.sh
./build_rakuten_france_module.sh
```

ZIP được ghi vào thư mục chứa `build_module.sh`, ví dụ:

```text
priceminister-v4.4.60.zip
amazon-v5.4.47.zip
```

File `*.zip` đã nằm trong `.gitignore`.

## Script theo module

| Script | Repo CodeCommit | ZIP |
|---|---|---|
| `build_amazon_module.sh` | `Prestashop-Amazon` | `amazon-vX.Y.Z.zip` |
| `build_amazon_saas_module.sh` | `Prestashop-SAAS-Module` | `amazonsaas-vX.Y.Z.zip` |
| `build_cdiscount_module.sh` | `Prestashop-Cdiscount` | `cdiscount-vX.Y.Z.zip` |
| `build_fnac_module.sh` | `PrestaShop-Fnac` | `fnac-vX.Y.Z.zip` |
| `build_mirakl_module.sh` | `Prestashop-Mirakl-v2` | `mirakl-vX.Y.Z.zip` |
| `build_spartoo_module.sh` | `Prestashop-Spartoo` | `spartoo-vX.Y.Z.zip` |
| `build_rakuten_france_module.sh` | `Prestashop-Priceminister` | `priceminister-vX.Y.Z.zip` |
| `build_sonice_pro_module.sh` | `PrestaShop-Sonice-Pro` | `sonicepro-vX.Y.Z.zip` |
| `build_sonice_etiquetage_module.sh` | `PrestaShop-SoNice-Etiquetage` | `sonice_etiquetage-vX.Y.Z.zip` |
| `build_sonice_retour_module.sh` | `PrestaShop-SoNice-Retour` | `sonice_retour-vX.Y.Z.zip` |
| `build_sonice_suivi_de_colis_module.sh` | `PrestaShop-SoNice-Suivi` | `sonice_suivicolis-vX.Y.Z.zip` |
| `build_so_colissimo_liberte_module.sh` | `PrestaShop-Soliberte` | `soliberte-vX.Y.Z.zip` |
| `build_so_colissimo_flexibilite_module.sh` | `PrestaShop-Soflexibility` | `soflexibilite-vX.Y.Z.zip` |

Dependency dùng chung:

| Repo | Khi nào clone | Ref mặc định |
|---|---|---|
| `Prestashop-Marketplaces-Common-Classes` | Hầu hết module, trừ Amazon SaaS | `master`, không có thì `main` |
| `shopify-amazon-spapi-connector` | Amazon và Amazon SaaS | `master`, không có thì `main` |

Các script cũ `build_cdiscount.sh`, `build_mirakl.sh`, `build_rakuten.sh`, `build_rakuten_france.sh` không còn là luồng chính.

## Branch được clone

Mặc định module lấy **branch version mới nhất**, ví dụ `v5.4.47`, `v4.5.55`, `v1.4.92`.

Chỉ nhận tên version thuần:

- `v5.4.47`
- `4.5.54.2`
- `2.7.3`

Bỏ qua branch kiểu `v4.5.55-fix-...` hoặc `feature/...`.

Nếu repo không có branch version, script lấy `master`, không có thì `main`.

Ép branch khác:

```bash
BUILD_REF=master ./build_amazon_module.sh
BUILD_REF=v5.4.47 ./build_amazon_module.sh
```

Version trong tên ZIP lấy từ `$this->version` trong file PHP chính của module, không lấy từ tên branch.

## Biến môi trường

| Biến | Ý nghĩa |
|---|---|
| `BUILD_REF` | Branch/tag module. Mặc định: version mới nhất |
| `BUILD_COMMON_REF` | Ref common classes. Mặc định: `master`/`main` |
| `BUILD_SPAPI_REF` | Ref SP-API connector. Mặc định: `master`/`main` |
| `BUILD_OUTPUT_DIR` | Thư mục ghi ZIP. Mặc định: thư mục script |
| `BUILD_GIT_BASE` | Base URL CodeCommit |
| `BUILD_MODULE_URL` | URL clone module đầy đủ |
| `BUILD_COMMON_URL` | URL clone common đầy đủ |
| `BUILD_SPAPI_URL` | URL clone connector đầy đủ |

Ví dụ ghi ZIP chỗ khác:

```bash
BUILD_OUTPUT_DIR="/c/Users/Windows 10/Downloads" ./build_fnac_module.sh
```

## Amazon và Amazon SaaS

`classes/seller_partner/` bị ghi đè từ `shopify-amazon-spapi-connector`. Không đặt logic listing/feed riêng của module vào thư mục đó.

Amazon SaaS còn:

- chạy `composer install --no-dev`
- khôi phục `logs/`, `vidr/`
- tải carrier INI từ S3
- bắt buộc giữ `use Amazonsaas\Classes\...` trong 3 file Prestashop connector

## Lỗi thường gặp

**`could not read Username` / clone failed**  
Git chưa có credential CodeCommit. Kiểm tra bằng `git ls-remote` như trên.

**`Neither master nor main exists`**  
Repo không có branch mặc định và cũng không có branch version. Truyền `BUILD_REF=...`.

**`Main module file not found`**  
Tên thư mục ZIP (`cdiscount`, `amazon`, …) phải trùng file PHP chính (`cdiscount.php`, `amazon.php`).

**`composer not found`**  
Cài Composer, hoặc chỉ xảy ra với Amazon SaaS.

**Chạy được trên Git Bash nhưng WSL thất bại**  
WSL đang dùng Git/credential riêng. Cấu hình credential trong WSL, hoặc build bằng Git Bash.
