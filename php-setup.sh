#!/usr/bin/env bash
set -euo pipefail

export LC_ALL=C

readonly REPOSITORY_URL="https://packages.sury.org/php"
readonly KEYRING_URL="https://packages.sury.org/debsuryorg-archive-keyring.deb"
readonly KEYRING_PATH="/usr/share/keyrings/debsuryorg-archive-keyring.gpg"
readonly SOURCE_PATH="/etc/apt/sources.list.d/php-sury.list"

temporary_file=""
selected_versions=()

log() {
	printf '\n%s\n' "$*"
}

fail() {
	printf 'Error: %s\n' "$*" >&2
	exit 1
}

cleanup() {
	if [[ -n "$temporary_file" ]]; then
		rm -f -- "$temporary_file"
	fi
}

run_as_root() {
	if (( EUID == 0 )); then
		"$@"
	else
		command -v sudo >/dev/null 2>&1 || fail "Root privileges are required. Run as root or install sudo."
		sudo "$@"
	fi
}

usage() {
	cat <<'EOF'
Usage: ./php-setup.sh [OPTION]

Configure the Sury PHP repository and select PHP versions to install.

Options:
  --list    List installed PHP versions without changing the system
  --help    Show this help message
EOF
}

require_base_commands() {
	local command_name

	for command_name in apt-get apt-cache dpkg dpkg-query dpkg-deb awk sort mktemp; do
		command -v "$command_name" >/dev/null 2>&1 || fail "Required command not found: $command_name"
	done
}

get_installed_versions() {
	dpkg-query -W -f='${Package}\t${Status}\n' 2>/dev/null |
		awk -F '\t' '$1 ~ /^php[0-9]+\.[0-9]+($|-)/ && $2 == "install ok installed" {
			version = $1
			sub(/^php/, "", version)
			sub(/-.*$/, "", version)
			print version
		}' |
		sort -V -u
}

show_installed_versions() {
	local -a installed_versions=()
	local version

	mapfile -t installed_versions < <(get_installed_versions)

	if (( ${#installed_versions[@]} == 0 )); then
		printf 'No versioned PHP packages are installed.\n'
		return
	fi

	printf 'Installed PHP versions:\n'
	for version in "${installed_versions[@]}"; do
		printf '  PHP %s\n' "$version"
	done
}

load_distribution() {
	local distribution_like

	[[ -r /etc/os-release ]] || fail "Cannot identify the distribution: /etc/os-release is unavailable."

	source /etc/os-release

	distribution_like=" ${ID_LIKE:-} "
	if [[ "${ID:-}" != "debian" && "${ID:-}" != "ubuntu" && "$distribution_like" != *" debian "* && "$distribution_like" != *" ubuntu "* ]]; then
		fail "This script supports Debian-based distributions only."
	fi

	if [[ -n "${UBUNTU_CODENAME:-}" ]]; then
		repository_codename="$UBUNTU_CODENAME"
	elif [[ -n "${DEBIAN_CODENAME:-}" ]]; then
		repository_codename="$DEBIAN_CODENAME"
	else
		repository_codename="${VERSION_CODENAME:-}"
	fi

	if [[ -z "$repository_codename" ]] && command -v lsb_release >/dev/null 2>&1; then
		repository_codename="$(lsb_release -sc)"
	fi

	[[ -n "$repository_codename" ]] || fail "Cannot determine the distribution codename."
	[[ "$repository_codename" =~ ^[a-z0-9][a-z0-9.-]*$ ]] || fail "The distribution codename is invalid: $repository_codename"

	distribution_name="${PRETTY_NAME:-${NAME:-Debian-based distribution}}"
}

configure_repository() {
	local source_entry release_metadata native_architecture

	log "Configuring the Sury PHP repository for $distribution_name ($repository_codename)."

	run_as_root true
	run_as_root apt-get update
	run_as_root apt-get install -y ca-certificates curl

	command -v curl >/dev/null 2>&1 || fail "curl could not be installed."

	native_architecture="$(dpkg --print-architecture)"
	if ! release_metadata="$(curl --fail --silent --show-error --location "$REPOSITORY_URL/dists/$repository_codename/Release")"; then
		fail "The Sury repository does not provide packages for the $repository_codename release."
	fi

	if ! awk -v architecture="$native_architecture" '
		$1 == "Architectures:" {
			for (field_index = 2; field_index <= NF; field_index++) {
				if ($field_index == architecture) {
					supported = 1
				}
			}
		}
		END {
			exit supported ? 0 : 1
		}
	' <<< "$release_metadata"; then
		fail "The Sury repository does not support the $native_architecture architecture for the $repository_codename release."
	fi

	temporary_file="$(mktemp)"
	trap cleanup EXIT

	curl --fail --silent --show-error --location --output "$temporary_file" "$KEYRING_URL"
	dpkg-deb --info "$temporary_file" >/dev/null 2>&1 || fail "The downloaded keyring package is invalid."
	run_as_root dpkg -i "$temporary_file"

	source_entry="deb [arch=$native_architecture signed-by=$KEYRING_PATH] $REPOSITORY_URL/ $repository_codename main"
	printf '%s\n' "$source_entry" | run_as_root tee "$SOURCE_PATH" >/dev/null

	run_as_root apt-get update
}

get_available_versions() {
	apt-cache pkgnames php |
		awk '/^php[0-9]+\.[0-9]+$/ {
			version = $0
			sub(/^php/, "", version)
			print version
		}' |
		sort -V -u
}

is_installed() {
	local wanted_version="$1"
	local installed_version

	while IFS= read -r installed_version; do
		[[ "$installed_version" == "$wanted_version" ]] && return 0
	done < <(get_installed_versions)

	return 1
}

choose_versions() {
	local -a available_versions=("$@")
	local -a options=()
	local -A seen=()
	local selection option index version
	local valid

	while true; do
		printf '\nAvailable PHP versions:\n'
		for index in "${!available_versions[@]}"; do
			version="${available_versions[$index]}"
			if is_installed "$version"; then
				printf '  %d) PHP %s [installed]\n' "$((index + 1))" "$version"
			else
				printf '  %d) PHP %s\n' "$((index + 1))" "$version"
			fi
		done

		printf "\nEnter version numbers separated by spaces or commas, 'all', or 'q' to quit: "
		if ! read -r selection; then
			printf '\n'
			fail "No selection was provided."
		fi

		case "$selection" in
			q|Q|quit|QUIT)
				log "Installation cancelled. The repository remains configured."
				exit 0
				;;
			all|ALL)
				selected_versions=("${available_versions[@]}")
				return
				;;
		esac

		selection="${selection//,/ }"
		read -r -a options <<< "$selection"
		selected_versions=()
		seen=()
		valid=true

		for option in "${options[@]}"; do
			if [[ ! "$option" =~ ^[0-9]+$ ]]; then
				printf 'Invalid option: %s\n' "$option" >&2
				valid=false
				break
			fi

			option=$((10#$option))
			if (( option < 1 || option > ${#available_versions[@]} )); then
				printf 'Option is out of range: %d\n' "$option" >&2
				valid=false
				break
			fi

			if [[ -z "${seen[$option]:-}" ]]; then
				selected_versions+=("${available_versions[$((option - 1))]}")
				seen[$option]=1
			fi
		done

		if [[ "$valid" == true && ${#selected_versions[@]} -gt 0 ]]; then
			return
		fi

		if [[ "$valid" == true ]]; then
			printf 'Select at least one version.\n' >&2
		fi
	done
}

install_selected_versions() {
	local -a packages=()
	local version answer

	for version in "${selected_versions[@]}"; do
		packages+=("php$version")
	done

	printf '\nSelected packages:'
	printf ' %s' "${packages[@]}"
	printf '\n'

	printf 'Install these packages? [y/N] '
	if ! read -r answer; then
		printf '\n'
		fail "No confirmation was provided."
	fi

	if [[ ! "$answer" =~ ^[Yy]([Ee][Ss])?$ ]]; then
		log "Installation cancelled. The repository remains configured."
		exit 0
	fi

	run_as_root apt-get install -y "${packages[@]}"
}

main() {
	local -a available_versions=()

	case "${1:-}" in
		--help|-h)
			usage
			return
			;;
		--list|-l)
			shift
			(( $# == 0 )) || fail "--list does not accept additional arguments."
			command -v dpkg-query >/dev/null 2>&1 || fail "Required command not found: dpkg-query"
			show_installed_versions
			return
			;;
		"")
			;;
		*)
			usage >&2
			fail "Unknown option: $1"
			;;
	esac

	(( $# == 0 )) || fail "Too many arguments."

	require_base_commands

	log "Detecting installed PHP versions."
	show_installed_versions

	load_distribution
	configure_repository

	mapfile -t available_versions < <(get_available_versions)
	(( ${#available_versions[@]} > 0 )) || fail "No versioned PHP packages were found in the configured repositories."

	choose_versions "${available_versions[@]}"
	install_selected_versions

	log "Installed PHP versions after package installation."
	show_installed_versions
}

main "$@"
