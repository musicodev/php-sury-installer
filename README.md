# PHP Sury Installer

`php-setup.sh` is an interactive Bash script that configures the official [Sury PHP repository](https://packages.sury.org/php/) on Debian-based distributions and installs selected PHP versions. It supports multiple coinstallable PHP versions and detects the versions already present on the system.

This is an independent project and is not affiliated with or endorsed by Ondrej Sury or DEB.SURY.ORG.

## Features

- Detects Debian, Ubuntu, Linux Mint, and other Debian-based distributions through `/etc/os-release`.
- Uses `UBUNTU_CODENAME` or `DEBIAN_CODENAME` on derivatives such as Linux Mint and LMDE so that packages match the upstream release.
- Installs the official `debsuryorg-archive-keyring` package and configures APT with a dedicated signing key.
- Checks that Sury provides packages for the detected distribution release and native architecture before changing the repository configuration.
- Restricts the APT source to the native architecture, preventing requests for unsupported foreign architectures such as `i386`.
- Lists installed PHP versions by inspecting installed `phpX.Y` and `phpX.Y-*` packages.
- Discovers available versions from APT instead of using a fixed version list.
- Accepts multiple version numbers, comma-separated selections, or `all`.
- Can list installed versions without root privileges or system changes.

## Requirements

- A Debian-based distribution using APT and DPKG.
- A release supported by the [Sury PHP repository](https://sury.org/). Sury supports selected Debian releases and Ubuntu LTS releases; derivatives must identify a compatible upstream codename.
- Bash 4 or newer.
- Root access directly or through `sudo`.
- Network access to `packages.sury.org` and the configured APT repositories.

The script installs `ca-certificates` and `curl` when it configures the repository. Other required tools are provided by the base APT and DPKG installation on supported systems.

## Installation

Clone the repository and make the script executable:

```bash
git clone https://github.com/musicodev/php-sury-installer.git
cd php-sury-installer
chmod +x php-setup.sh
```

Review the script before running it. A normal run updates APT metadata, installs prerequisite packages and the Sury keyring, writes an APT source file, and can install or upgrade PHP packages. Administrative commands require root access directly or through `sudo`.

The `--list` option is read-only and does not require elevated privileges.

## Usage

List installed PHP versions without changing the system:

```bash
./php-setup.sh --list
```

Configure the repository and choose versions to install:

```bash
./php-setup.sh
```

The script does not need to be started with `sudo`. It invokes `sudo` for individual administrative commands when it is not running as root.

The selection prompt accepts one or more menu numbers:

```text
Enter version numbers separated by spaces or commas, 'all', or 'q' to quit: 2, 4
```

Enter `all` to select every version advertised by APT or `q` to exit. The script displays the corresponding package names and asks for confirmation before installing them. Quitting or declining the installation leaves the configured repository in place.

Display command-line help:

```bash
./php-setup.sh --help
```

## Operation

A normal installation run performs these steps:

1. Displays versioned PHP packages already installed on the system.
2. Detects the distribution and its Debian or Ubuntu upstream codename.
3. Updates APT metadata and installs the download prerequisites.
4. Verifies that the repository has a release file for the detected codename and supports the native architecture reported by DPKG.
5. Downloads and validates the official keyring package over HTTPS, then installs it with `dpkg`.
6. Writes `/etc/apt/sources.list.d/php-sury.list` with this repository format:

   ```text
   deb [arch=ARCHITECTURE signed-by=/usr/share/keyrings/debsuryorg-archive-keyring.gpg] https://packages.sury.org/php/ CODENAME main
   ```

7. Refreshes APT metadata and builds the menu from packages named `phpX.Y`.
8. Installs the selected `phpX.Y` metapackages.
9. Displays the installed PHP versions again.

The source file can safely be written again on later runs. Each run also downloads and installs the current keyring package from Sury.

## Installed version detection

The `--list` option reads the DPKG package database. A version is reported when at least one installed package has a name such as `php8.3` or `php8.3-cli`. Packages that only remain in a configuration-files state are not reported.

This list is independent of the active `php` command. Installing several Sury PHP versions does not change which version is selected by system alternatives. To inspect or change the default CLI version, use:

```bash
php --version
sudo update-alternatives --config php
```

Web servers can also use a different PHP version from the CLI. Apache modules, PHP-FPM services, and virtual host settings must be configured separately.

## Packages and extensions

For each selected version, the script installs its `phpX.Y` metapackage. Version-specific extensions can be installed afterward with APT. For example:

```bash
sudo apt-get install php8.3-cli php8.3-mbstring php8.3-xml
```

Installing a PHP version can add or upgrade dependencies and related web server packages. Review the package plan shown by APT when managing a production system.

## Contributing

Bug reports and pull requests are welcome. For distribution-specific problems, include the contents of `/etc/os-release`, the output of `dpkg --print-architecture`, and the relevant error message. Do not include credentials or other sensitive information.

## License

This project is released under the [MIT License](LICENSE).
