#!/bin/bash

##############################
# LOADING VARS AND FUNCTIONS #
##############################

# shellcheck source=./Scripts/defaults.sh
. "/home/ronindojo/RoninDojo/Scripts/defaults.sh"

# shellcheck source=./Scripts/functions.sh
. "${ronin_user_home}/RoninDojo/Scripts/functions.sh"

# shellcheck source=./Scripts/Functions/storage-functions.sh
. "${ronin_user_home}/RoninDojo/Scripts/Functions/storage-functions.sh"

# shellcheck source=./Scripts/Functions/backup-functions.sh
. "${ronin_user_home}/RoninDojo/Scripts/Functions/backup-functions.sh"

# shellcheck source=./Functions/system-functions.sh
. "${ronin_user_home}/RoninDojo/Scripts/Functions/system-functions.sh"

# shellcheck source=./Functions/wipe-functions.sh
. "${ronin_user_home}/RoninDojo/Scripts/Functions/wipe-functions.sh"

_load_user_conf


##############
# ASSERTIONS #
##############

if [ -f "${ronin_data_systeminstall}" ] || [ -f /etc/systemd/system/ronin.network.service ]; then
    _print_error_message "Previous system install detected, please uninstall RoninDojo first!"
    if [ $# -eq 0 ]; then
        _pause return
        bash "${ronin_install_menu}"
    fi
    exit 1
fi


####################
# INSTRUCTING USER #
####################

_print_message "Setting up system and installing dependencies..."
"${ronin_logo}"


####################
# CONFIGURING USER #
####################

_set_sudo_timeout

test -d "${ronin_data_dir}" || mkdir -p "${ronin_data_dir}"
test -d "${ronin_config_dir}" || mkdir -p "${ronin_config_dir}"
test -d "${ronin_updates_data_dir}" || mkdir -p "${ronin_updates_data_dir}"

test -f "${ronin_user_conf}" || cp "${ronin_example_user_conf}" "${ronin_user_conf}"

test -h "${ronin_bin_path}" || sudo ln -sf "${ronin_file}" "${ronin_bin_path}"

echo -e "${ronin_logo}\n" >> "${ronin_user_home}/.bashrc"
echo -e "ronin\n" >> "${ronin_user_home}/.bashrc"
test -f /etc/motd && sudo rm /etc/motd


################################
# INSTALLING REQUIRED PACKAGES #
################################


_install_pkg_if_missing "rsync" "gdisk" "openssh-server" "build-essential" "sysstat" "bc" "netcat-openbsd" "nvme-cli"

sudo systemctl enable sysstat
echo 'ENABLED="false"' | sudo tee "/etc/default/sysstat" > /dev/null
if _is_active sysstat; then
    sudo systemctl stop sysstat
fi

sudo mkdir "${install_dir}/sysstat"
sudo sed -i "\|^SA_DIR=|s|^SA_DIR=.*$|SA_DIR=${install_dir}/sysstat|" /etc/sysstat/sysstat
if [ -d /var/log/sysstat ] && [ "$(ls -A /var/log/sysstat)" ]; then
    sudo mv /var/log/sysstat/* "${install_dir}/sysstat"
else
    _print_message "Directory /var/log/sysstat does not exist or is empty."
fi
sudo systemctl start sysstat

##################################
# DISABLING UNNECESSARY SERVICES #
##################################

if _disable_bluetooth; then
    _print_message "Disabling Bluetooth..."
fi

if _disable_ipv6; then
    _print_message "Disabling Ipv6..."
fi


###############################
# SETTING UP SECURITY PROFILE #
###############################

_disable_autologin

# Configure faillock
# https://man.archlinux.org/man/faillock.conf.5
sudo tee "/etc/security/faillock.conf" <<EOF >/dev/null
deny = 10
fail_interval = 120
unlock_time = 120
EOF

_print_message "Setting up UFW..."

sudo ufw default deny incoming &>/dev/null
sudo ufw default allow outgoing &>/dev/null
sudo ufw --force enable &>/dev/null
sudo ufw reload &>/dev/null

_install_network_check_service

sudo systemctl enable --now --quiet ufw

_print_message "Now that UFW is enabled, any computer connected to the same local network as your RoninDojo can access ports 22 (SSH) and 80 (HTTP)."
_print_message "Leaving this setting default is NOT RECOMMENDED for users who are connecting to something like University, Public Internet, Etc."
_print_message "Firewall rules can be adjusted using the RoninDojo Firewall Menu."
_print_message "All Dojo dependencies installed..."


################################
# STORAGE DEVICES: PREPARATION #
################################

_print_message "Starting the storage device handling procedure..."
_setup_storage_config # exits if device can't be found

assert_installation_storage_not_yet_mounted

##########################
# STORAGE DEVICES: SETUP #
##########################

_print_message "Looking for any potential backup device..."
if _locate_backup_device && [ -b "${backup_storage_partition}" ]; then

    _print_message "Found potential backup device ${backup_storage_device}, mounting ${backup_storage_partition}..."
    _manually_mount_partition "${backup_storage_partition}" "${backup_mount}"

    _print_message "Mounted backup partition ${backup_storage_partition} to ${backup_mount}, looking for usable bitcoin blockdata..."
    if _dojo_component_backup_exists bitcoind; then
        _print_message "Backup device found to have usable IBD data, formatting storage device ${blockdata_storage_device} with partition ${blockdata_storage_partition}..."
       _format_drive "${blockdata_storage_device}" "${blockdata_storage_partition}"
    else
        _print_message "No usable bitcoin blockdata found, unmounting ${backup_mount}"
       _manually_unmount_by_path "${backup_mount}"
    fi
fi

if ! _is_location_or_partition_mounted "${backup_mount}" && [ -b "${blockdata_storage_partition}" ]; then
    _print_message "Backup device not found, looking at ${blockdata_storage_partition} for usable bitcoin blockdata..."

    _manually_mount_partition "${blockdata_storage_partition}" "${install_dir}"
    _print_message "Mounted ${blockdata_storage_partition} to ${install_dir}"

    _create_symbolic_link_for_local_backup
    _print_message "Created symbolic link from ${backup_mount} to ${install_dir}"

    if _dojo_component_data_exists bitcoind; then
        _print_message "Storage device ${blockdata_storage_partition} found to have usable IBD data, prepping it for salvage (deletes any previous backup data first)..."
        _dojo_data_backup_delete storage_components
        _dojo_data_salvage_prep storage_components

        _print_message "Salvage prep complete, wiping off all other fata from storage device ${blockdata_storage_partition}..."
        _wipe_all_except "${install_dir}" "backup"

    elif _dojo_component_backup_exists bitcoind; then
        _print_message "Storage device found to have data prepped for salvage, removing all other data ..."
        _wipe_all_except "${install_dir}" "backup"

    else
        _print_message "No usable bitcoin blockdata data found on ${blockdata_storage_partition}, removing symbolic link ${backup_mount}..."
        _delete_symbolic_link_for_local_backup
    fi

    _print_message "Unmounting ${install_dir} (will be remounted through systemd)"
    _manually_unmount_by_path "${install_dir}"
fi

if ! _is_location_or_partition_mounted "${backup_mount}" && ! _is_location_a_symbolic_link "${backup_mount}"; then
    _print_message "No usable bitcoin blockdata found anywhere, formatting storage device ..."
    _format_drive "${blockdata_storage_device}" "${blockdata_storage_partition}"
fi

_print_message "Mounting storage device using systemd ..."
_install_partition_mount_in_systemd "${blockdata_storage_partition}" "${install_dir}"


# At this point, one of the following scenario's is the case
# - 1: blockdata_storage_partition is cleaned by formatting and mounted to /mnt/usb, backup_storage_partition is not mounted
# - 2: blockdata_storage_partition is cleaned by formatting and mounted to /mnt/usb, backup_storage_partition is mounted to /mnt/backup
# - 3: blockdata_storage_partition is not cleaned and is mounted to /mnt/usb and to /mnt/backup, backup_storage_partition is not mounted
# Scenario's 2 (backup) and 3 (salvage) are recovery scenarios

###########################################
# STORAGE DEVICES SETUP: USER INTERACTION #
###########################################

_print_message "Displaying the name on the external disk..."
lsblk -o NAME,SIZE,LABEL "${blockdata_storage_partition}"

_print_message "Check output for ${blockdata_storage_partition} and make sure everything looks ok..."
df -h "${blockdata_storage_partition}"


#########################################
# STORAGE DEVICES SETUP: SYSTEMS CONFIG #
#########################################

create_swap "${install_dir_swap}" &
# Note that this happens as a background procedure, install-dojo.sh will wait for it right before installing dojo

_setup_tor
_docker_datadir_setup


########################
# Docker and tor setup #
########################

sudo groupadd docker 2&>/dev/null
sudo gpasswd -a "${ronindojo_user}" docker 2&>/dev/null

_set_RequiresMountsFor_necessary_services


#######################
# INSTALLING FINALIZE #
#######################

_create_dir "${ronin_data_dir}"

_skip_update_scripts

touch "${ronin_data_systeminstall}"
_print_message "Dojo is ready to be installed!"
if [ $# -eq 0 ]; then
  _pause continue
fi
