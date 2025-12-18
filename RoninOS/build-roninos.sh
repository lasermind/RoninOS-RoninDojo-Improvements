#!/bin/bash

# Use set -e to stop script if any command returns non-zero status which usually indicates error
# This behavior can be temporarily disabled for specific commands by using || true
set -e

# Set global variable for cloning/work
export WORKING_DIR="${HOME}"

# Source defaults and functions to use in this script
. "${WORKING_DIR}/RoninOS/scripts/defaults/defaults.sh"
. "${WORKING_DIR}/RoninOS/scripts/functions/functions.sh"

# Check for board argument when user runs ./build-roninos.sh
_assert_board_argument "$1"

# Verify board argument is supported and set board global variable based on argument
_assert_board_support "$1"

# Change global variable for repo branches to develop if user inputs the develop argument
_assert_board_develop "$1" "$2"

# Set global variable by using function to detect if machine building RoninOS image is x86 or ARM architecture
export ARCH="$(_detect_architecture)"

# Display info relevant to image build and output errors if unsupported arch or a reboot still required
_assert_build_settings

# Execute initial x86 or ARM setup if running ./build-roninos.sh for the first time otherwise skip this for all future runs
_setup_for_detected_arch

# Check tor status
_assert_tor_running

# Check docker status for x86 machines
_assert_docker_running

# Configure git to use clearnet temporarily for armbian clone
_unset_git_tor_proxy

# Delete and clone armbian over clearnet ensuring a fresh clone each time
_reclone_armbian

# Configure git to use tor for RoninOS RoninDojo Dojo repo clone
_set_git_tor_proxy

# Clone/fetch lastest RoninOS over tor
_clone_roninos

# Clone/fetch latest RoninDojo over tor
_clone_ronindojo

# Clone/fetch latest Dojo over tor
_clone_dojo

# Copy OS customization files to necessary paths for build
_customize_os

# Build RoninOS image
cd "${ARMBIAN_PATH}" || exit
./compile.sh "HOST=RoninDojo" "BOARD=${BUILD_BOARD}" "BRANCH=${BUILD_BRANCH}" "BUILD_DESKTOP=${BUILD_DESKTOP}" "BUILD_MINIMAL=${BUILD_MINIMAL}" "KERNEL_CONFIGURE=${BUILD_CONFIGURE}" "RELEASE=${BUILD_RELEASE}" "PREFER_DOCKER=${BUILD_DOCKER}" "SHARE_LOG=${BUILD_LOG}"