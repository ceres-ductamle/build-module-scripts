# PrestaShop module build scripts

Package PrestaShop marketplace modules into release ZIP files. The scripts clone source from AWS CodeCommit, drop development files, integrate shared dependencies when needed, and write the ZIP next to the build scripts.

You can run a build from any working directory. A local checkout of the module source is not required.

Vietnamese guide: [README.vi.md](README.vi.md)

## Requirements

- `bash` (Git Bash on Windows)
- `git`
- Permission to clone CodeCommit (`us-east-1`)
- `7z`, `zip`, or WinRAR
- `rsync` if available; otherwise the scripts copy with `cp`
- `composer` for Amazon SaaS builds
- `curl` for Amazon SaaS builds (carrier INI download)

On Windows, use **Git Bash**. WSL works only when WSL also has CodeCommit credentials.

## CodeCommit credentials

Do not store access keys in this repository.

The build machine must be able to clone:

```text
https://git-codecommit.us-east-1.amazonaws.com/v1/repos/<repo>
```

Typical Windows setup:

1. Install Git for Windows (includes Git Credential Manager).
2. Store AWS credentials on the machine, for example `%USERPROFILE%\.aws\credentials`.
3. Use a Git credential helper if it is not already configured:

```bash
git config --global credential.helper manager
```

Or the AWS helper:

```bash
git config --global credential.helper "!aws codecommit credential-helper $@"
git config --global credential.UseHttpPath true
```

Quick check:

```bash
git ls-remote --heads https://git-codecommit.us-east-1.amazonaws.com/v1/repos/Prestashop-Cdiscount
```

If that command asks for a username/password or fails with a permission error, the build will stop at clone time.

## Build from a module checkout

Each supported module repository contains the same `scripts/build.sh` bootstrap.
From the module root, in Git Bash:

```bash
./scripts/build.sh              # latest version branch
./scripts/build.sh v5.4.47      # a specific branch already pushed to CodeCommit
./scripts/build.sh --help
```

The bootstrap finds this repository in this order:

1. `$BUILD_SCRIPTS_DIR`, if set
2. `../build-module-scripts`, next to the module repository
3. `${XDG_CACHE_HOME:-$HOME/.cache}/build-module-scripts`, cloned from GitHub

It then runs `module_build.sh`, which always updates this checkout with
`git pull --ff-only` and maps the module folder name to the matching
`build_*_module.sh` profile. The shared checkout must have no uncommitted
changes to tracked files.

The ZIP is written to the current directory. The build clones the module from
CodeCommit, so commit and push local changes first. The `scripts/` folder is
excluded from the ZIP.

## Build from this repository

Open Git Bash and run the matching wrapper. You do not need to `cd` into the script directory.

```bash
"/c/Users/Windows 10/projects/prestashop/build-module-scripts/build_cdiscount_module.sh"
"/c/Users/Windows 10/projects/prestashop/build-module-scripts/build_amazon_module.sh"
"/c/Users/Windows 10/projects/prestashop/build-module-scripts/build_amazon_saas_module.sh"
```

If you are already in the script directory:

```bash
./build_cdiscount_module.sh
./build_rakuten_france_module.sh
```

The ZIP is written to the directory that contains `build_module.sh`, for example:

```text
priceminister-v4.4.60.zip
amazon-v5.4.47.zip
```

`*.zip` is listed in `.gitignore`.

## Scripts by module

| Script | CodeCommit repo | ZIP |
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

Shared dependencies:

| Repo | When it is cloned | Default ref |
|---|---|---|
| `Prestashop-Marketplaces-Common-Classes` | Most modules, except Amazon SaaS | `master`, otherwise `main` |
| `shopify-amazon-spapi-connector` | Amazon and Amazon SaaS | `master`, otherwise `main` |

The older scripts `build_cdiscount.sh`, `build_mirakl.sh`, `build_rakuten.sh`, and `build_rakuten_france.sh` are no longer the main build path.

## Cloned branch

By default a module is cloned from the **latest version branch**, for example `v5.4.47`, `v4.5.55`, or `v1.4.92`.

Only plain version names are accepted:

- `v5.4.47`
- `4.5.54.2`
- `2.7.3`

Branches such as `v4.5.55-fix-...` or `feature/...` are ignored.

If the repository has no version branch, the script uses `master`, otherwise `main`.

Force a different branch:

```bash
BUILD_REF=master ./build_amazon_module.sh
BUILD_REF=v5.4.47 ./build_amazon_module.sh
```

The version in the ZIP file name comes from `$this->version` in the module main PHP file, not from the branch name.

## Environment variables

| Variable | Meaning |
|---|---|
| `BUILD_REF` | Module branch/tag. Default: latest version |
| `BUILD_COMMON_REF` | Common-classes ref. Default: `master`/`main` |
| `BUILD_SPAPI_REF` | SP-API connector ref. Default: `master`/`main` |
| `BUILD_OUTPUT_DIR` | ZIP output directory. Default: script directory |
| `BUILD_GIT_BASE` | CodeCommit base URL |
| `BUILD_MODULE_URL` | Full module clone URL |
| `BUILD_COMMON_URL` | Full common-classes clone URL |
| `BUILD_SPAPI_URL` | Full connector clone URL |

Write the ZIP somewhere else:

```bash
BUILD_OUTPUT_DIR="/c/Users/Windows 10/Downloads" ./build_fnac_module.sh
```

## Amazon and Amazon SaaS

`classes/seller_partner/` is overwritten from `shopify-amazon-spapi-connector`. Do not put module-specific listing/feed logic in that tree.

Amazon SaaS also:

- runs `composer install --no-dev`
- restores `logs/` and `vidr/`
- downloads carrier INI files from S3
- requires `use Amazonsaas\Classes\...` in the 3 Prestashop connector files

## Common errors

**`could not read Username` / clone failed**  
Git has no CodeCommit credentials. Check with `git ls-remote` as shown above.

**`Neither master nor main exists`**  
The repository has neither a default branch nor a version branch. Pass `BUILD_REF=...`.

**`Main module file not found`**  
The ZIP directory name (`cdiscount`, `amazon`, …) must match the main PHP file (`cdiscount.php`, `amazon.php`).

**`composer not found`**  
Install Composer. This applies to Amazon SaaS builds.

**Works in Git Bash but fails in WSL**  
WSL uses its own Git/credential setup. Configure credentials in WSL, or build with Git Bash.
