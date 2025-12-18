#!/bin/bash

# Source defaults to use in this script
. "${WORKING_DIR}/RoninOS/scripts/defaults/defaults.sh"

#
# Function to print message for user and adds red or no color variable with terminal variable set to TERM=xterm
# Usage: _print_message "The message here" ["extra lines below the billboard here" [..]]
#
_print_message() {
    cat <<EOF
${RED}$1${NC}
EOF
}

#
# Function to print error message for user and adds red or no color variable with terminal variable set to TERM=xterm
# Usage: _print_error_message "The error message here" ["extra lines below the billboard here" [..]]
#
_print_error_message() {
    cat >&2 <<EOF
${RED}ERROR: $1${NC}
EOF
}

#
# Function to check for board argument and inform user of error if they do not provide it
#
_assert_board_argument() {
    if [ $# -lt 1 ]; then
        _print_error_message "Board argument is required!"
        _print_message "Usage:     ./build-roninos.sh <board> [develop]"
        _print_message "Example:   ./build-roninos.sh rock-5b-plus"
        _print_message "Example:   ./build-roninos.sh rock-5b-plus develop"
        _print_message "Options: rock-5b-plus, rockpro64, rpi4b"
        return 1
    fi
}

#
# Function to verify board argument is supported and inform user of error if board is unsupported
#
_assert_board_support() {
    local board="$1"
    if [[ ! "${board}" =~ ^(rockpro64|rock-5b-plus|rpi4b|uefi-x86)$ ]]; then
        _print_error_message "Unsupported argument ${board}, the supported arguments are rock-5b-plus, rockpro64, rpi4b!"
        return 1
    fi
    # Set global variable based on argument
    export BUILD_BOARD="$board"
}

#
# Function to change global variable for repo branches to develop if user inputs the develop argument
#
_assert_board_develop() {
    # Check for developers flag
    if [ "$2" = "develop" ]; then
        _print_message "Using develop branches for RoninOS, RoninDojo, and Dojo..."
        # Set branches to develop
        export OS_BRANCH="origin/develop"
        export RD_BRANCH="origin/develop"
        export DOJO_BRANCH="origin/develop"
    fi
}

#
# Function to detect architecture and set the global variable ARCH= using local variable
#
_detect_architecture() {
    local arch_output=$(uname -m)
    case "$arch_output" in
        x86_64|amd64)
            echo "x86_64"
            ;;
        aarch64|arm64)
            echo "arm64"
            ;;
        armv7*|armhf)
            echo "arm"
            ;;
        i386|i686)
            echo "32bit"
            ;;
        *)
            echo "unknown"
            ;;
    esac
}

#
# Function to prevent running build-roninos.sh twice before a reboot to apply changes has occurred
#
_assert_reboot_complete() {
    [[ -f "${REBOOT_MARKER}" ]]
}

#
# Function to display info relevant to image build and output errors if unsupported arch or a reboot still required
#
_assert_build_settings() {
    # Informational output about board, detected architecture, and working directory set by script
    _print_message "Building For Board:    ${BUILD_BOARD}"
    _print_message "Detected Architecture: ${ARCH}"
    _print_message "Set Work Directory:    ${WORKING_DIR}"

    # Check for unsupported architecture and exit with error if found
    if [[ "${ARCH}" == "32bit" ]]; then
        _print_error_message "32bit not supported!"
        return 1
    elif [[ "${ARCH}" == "unknown" ]]; then
        _print_error_message "Unknown architecture not supported!"
        return 1
    fi

    # Check if reboot marker still exists and exit with error to inform user they still need to reboot
    if _assert_reboot_complete; then
        _print_error_message "Reboot to apply changes first, then run ./build-roninos again!"
        return 1
    fi
}

#
# Function to check if initial x86 or ARM setup setup has been completed
#
_assert_setup_complete() {
    [[ -f "${SETUP_MARKER}" ]]
}

#
# Function to create marker file to prevent user from executing ./build-roninos.sh again without rebooting first
# This marker file is deleted after reboot because it is stored inside the /tmp/ directory
#
_mark_reboot() {
    touch "${REBOOT_MARKER}"
}

#
# Function to create marker file to signal initial setup complete then exit script and inform user to reboot
#
_mark_setup() {
    touch "${SETUP_MARKER}"

    # Tell user to reboot
    _print_message "=========================================="
    _print_message "Initial setup complete!"
    _print_message "Please reboot system to apply changes."
    _print_message "After reboot, run ./build-roninos.sh again to build the image."
    _print_message "=========================================="
    exit 0
}

#
# Function to execute initial x86 or ARM setup if running ./build-roninos.sh for the first time otherwise skip this
#
_setup_for_detected_arch() {
    if [[ "${ARCH}" == "x86_64" ]]; then
        # Skip this function on second script run after user reboots
        if _assert_setup_complete; then
            _print_message "Initial x86 setup already completed now continuing to clone and compile phase..."
            return 0
        fi

        # More info on docker install can be found at https://docs.docker.com/engine/install
        _print_message "x86 detected running initial setup for docker build..."

        # Edit /etc/fstab to remove nodev and leading or trailing commas
        _print_message "Checking /etc/fstab for nodev..."
        if grep -q "nodev" /etc/fstab; then
            _print_message "Removing 'nodev' from /etc/fstab..."
            sudo sed -i 's/,nodev//g' /etc/fstab
            cat /etc/fstab
        fi

        # Install dependencies
        _print_message "Installing dependencies..."
        sudo apt-get update
        sudo apt-get install -y ca-certificates curl git qemu-user-static tor

        # Verify all docker related packages are removed
        _print_message "Removing any existing docker packages..."
        for pkg in docker.io docker-doc docker-compose podman-docker containerd runc; do
            sudo apt-get remove -y $pkg
        done

        # Add the docker official GPG key
        _print_message "Adding docker GPG key..."
        sudo install -m 0755 -d /etc/apt/keyrings
        sudo curl -fsSL https://download.docker.com/linux/debian/gpg -o /etc/apt/keyrings/docker.asc
        sudo chmod a+r /etc/apt/keyrings/docker.asc

        # Add the docker repository to apt sources and install docker
        _print_message "Adding docker repository and installing docker..."
        echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/debian \
        $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
        sudo apt-get update
        sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

        # Add $USER to docker and sudo groups
        _print_message "Adding user to docker and sudo groups..."
        sudo usermod -aG docker,sudo "${USER}"
        _print_message "Showing groups..."
        grep -E 'docker|sudo' /etc/group

        # Create marker file to prevent user from executing ./build-roninos.sh again without rebooting first
        _mark_reboot

        # Create marker file to signal initial setup complete then exit script and inform user to reboot
        _mark_setup
elif [[ "${ARCH}" == "arm64" ]] || [[ "${ARCH}" == "arm" ]]; then
        # Skip this function on second script run after user reboots
        if _assert_setup_complete; then
            _print_message "Initial ARM setup already completed now continuing to clone and compile phase..."
            return 0
        fi

        _print_message "ARM detected running initial setup for native build..."

        # Install dependencies
        _print_message "Installing dependencies..."
        sudo apt-get update
        sudo apt-get install -y git tor

        # Set BUILD_DOCKER=no for native build
        sed -i 's/^BUILD_DOCKER=yes$/BUILD_DOCKER=no/' "${WORKING_DIR}/RoninOS/scripts/defaults/defaults.sh"

        # Add $USER to sudo group
        _print_message "Adding user to sudo group..."
        sudo usermod -aG sudo "${USER}"
        grep 'sudo' /etc/group

        # Create marker file to signal reboot is still needed after initial setup and file is deleted after reboot
        _mark_reboot

        # Create marker file to signal intital setup complete and tell user to reboot if they have executed ./build-roninos.sh for the first time otherwise skip this
        _mark_setup
fi
}

#
# Function to check tor status and output error if not running
#
_assert_tor_running() {
    _print_message "Checking tor service status..."
    if systemctl is-active --quiet tor; then
        _print_message "The tor service is running..."
    else
        _print_error_message "The tor service is NOT running..."
        return 1
    fi
}

#
# Function to check docker status for x86 machines and output error if not running
#
_assert_docker_running() {
    if [[ "${ARCH}" == "x86_64" ]]; then
        # Check docker status and exit if not running
        _print_message "Checking docker service status..."
        if systemctl is-active --quiet docker; then
            _print_message "The docker service is running..."
        else
            _print_error_message "The docker service is NOT running..."
        return 1
        fi
    fi
}

#
# Function to configure git to use clearnet temporarily for armbian clone
#
_unset_git_tor_proxy() {
    git config --global --unset http.proxy || true
}

#
# Function to configure git to use tor
#
_set_git_tor_proxy(){
    git config --global http.proxy socks5h://127.0.0.1:9050
}

#
# Function to delete and clone armbian over clearnet ensuring a fresh clone each time
#
_reclone_armbian() {
    sudo rm -fr "${ARMBIAN_PATH}"
    git clone --depth=1 --branch=main "${ARMBIAN_REPO}" "${ARMBIAN_PATH}"
}

#
# Function to clone/fetch latest RoninOS repo over tor
#
_clone_roninos() {
    if [ ! -d "${RONINOS_PATH}" ]; then
        git clone "${OS_REPO}" "${RONINOS_PATH}"
    fi

    cd "${RONINOS_PATH}"
    git fetch
    git checkout "${OS_BRANCH}"
    cd "${WORKING_DIR}" || exit
}

#
# Function to clone/fetch latest RoninDojo repo over tor
#
_clone_ronindojo() {
    if [ ! -d "${RONINDOJO_PATH}" ]; then
        git clone "${RD_REPO}" "${RONINDOJO_PATH}"
    fi

    cd "${RONINDOJO_PATH}"
    git fetch
    git checkout "${RD_BRANCH}"
    cd "${WORKING_DIR}" || exit
}

#
# Function to clone/fetch latest Dojo repo over tor
#
_clone_dojo() {
    if [ ! -d "${DOJO_PATH}" ]; then
        git clone "${DOJO_REPO}" "${DOJO_PATH}"
    fi

    cd "${DOJO_PATH}"
    git fetch
    git checkout "${DOJO_BRANCH}"
    cd "${WORKING_DIR}" || exit
}

#
# Function to copy OS customization files to necessary paths for build
#
_customize_os() {
    mkdir -p "${TARGET_OVERLAY_LOC}"
    cp -R "${RONINOS_PATH}"                                    "${TARGET_OVERLAY_LOC}/${OS_OVERLAY_DIR}"
    cp -R "${RONINDOJO_PATH}"                                  "${TARGET_OVERLAY_LOC}/${RD_OVERLAY_DIR}"
    cp -R "${DOJO_PATH}"                                       "${TARGET_OVERLAY_LOC}/${DOJO_OVERLAY_DIR}"
    cp -v  "${RONINOS_PATH}/scripts/install/customize-image.sh" "${TARGET_USERPATCHES_LOC}/customize-image.sh"

    # Replace rootfs-to-image.sh with example that prevents /home/* being excluded from image making
    cp -v "${RONINOS_PATH}/scripts/examples/example.rootfs-to-image.sh" "${ARMBIAN_PATH}/lib/functions/image/rootfs-to-image.sh"
}
