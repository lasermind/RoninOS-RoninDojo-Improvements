#!/bin/bash
# shellcheck disable=SC2120,SC2034,SC2155

##############################
# LOADING VARS AND FUNCTIONS #
##############################

# shellcheck source=./Scripts/defaults.sh
. "/home/ronindojo/RoninDojo/Scripts/defaults.sh"

# shellcheck source=./Scripts/functions.sh
. "${ronin_user_home}/RoninDojo/Scripts/functions.sh"

# shellcheck source=./Scripts/Functions/storage-functions.sh
. "${ronin_user_home}/RoninDojo/Scripts/Functions/storage-functions.sh"

# shellcheck source=./Scripts/Functions/system-functions.sh
. "${ronin_user_home}/RoninDojo/Scripts/Functions/system-functions.sh"

_load_user_conf

##################
# UTIL FUNCTIONS #
##################

#
# Convenience method to set the backup device/partition variables based on what's connected
#
# Current pitfalls:
# - adding multiple sdX devices, messing with the expectation it should be the first next increment on the device numbering
#
# New features:
# - absolutely make sure that not the boot drive is chosen as the new backup drive
# - test for whole device, instead of partition, to cover also raw and unformatted backup drives being plugged in
# - added case for two sata devices present (practically remedies above-mentioned pitfall)
# - did the same for case of two nvme drives present; it's not very elegant, but makes the system now pretty much safe to also run on x86 with various drive combinations

_locate_backup_device() {
    backup_storage_device=""
    backup_storage_partition=""
    boot_partition="$(df /boot --output=source | grep /dev)"
    boot_device="/dev/""$(lsblk -no pkname ${boot_partition})"

    if [ "${blockdata_storage_device}" == "/dev/nvme0n1" ]; then
        if [ -b "/dev/nvme0n2" ] && [ "/dev/nvme0n2" != "${boot_device}" ]; then
            backup_storage_device="/dev/nvme0n2"
            backup_storage_partition="/dev/nvme0n2p1"
        elif [ -b "/dev/sda" ] && [ "/dev/sda" != "${boot_device}" ]; then
            backup_storage_device="/dev/sda"
            backup_storage_partition="/dev/sda1"
        elif [ -b "/dev/sdb" ] && [ "/dev/sdb" != "${boot_device}" ]; then
            backup_storage_device="/dev/sdb"
            backup_storage_partition="/dev/sdb1"
        elif [ -b "/dev/sdc" ] && [ "/dev/sdc" != "${boot_device}" ]; then
            backup_storage_device="/dev/sdc"
            backup_storage_partition="/dev/sdc1"
        else
            _print_message "No backup device found after trying nvme0n2, sda, sdb, sdc."
            return 1
        fi
    elif [ "${blockdata_storage_device}" == "/dev/nvme0n2" ]; then
        if [ -b "/dev/nvme0n1" ] && [ "/dev/nvme0n1" != "${boot_device}" ]; then
            backup_storage_device="/dev/nvme0n1"
            backup_storage_partition="/dev/nvme0n1p1"
        elif [ -b "/dev/sda" ] && [ "/dev/sda" != "${boot_device}" ]; then
            backup_storage_device="/dev/sda"
            backup_storage_partition="/dev/sda1"
        elif [ -b "/dev/sdb" ] && [ "/dev/sdb" != "${boot_device}" ]; then
            backup_storage_device="/dev/sdb"
            backup_storage_partition="/dev/sdb1"
        elif [ -b "/dev/sdc" ] && [ "/dev/sdc" != "${boot_device}" ]; then
            backup_storage_device="/dev/sdc"
            backup_storage_partition="/dev/sdc1"
        else
            _print_message "No backup device found after trying nvme0n1, sda, sdb, sdc."
            return 1
        fi        
    elif [ "${blockdata_storage_device}" == "/dev/sda" ]; then
        if [ -b "/dev/nvme0n1" ] && [ "/dev/nvme0n1" != "${boot_device}" ]; then
            backup_storage_device="/dev/nvme0n1"
            backup_storage_partition="/dev/nvme0n1p1"
        elif [ -b "/dev/sdb" ] && [ "/dev/sdb" != "${boot_device}" ]; then
            backup_storage_device="/dev/sdb"
            backup_storage_partition="/dev/sdb1"
        elif [ -b "/dev/sdc" ] && [ "/dev/sdc" != "${boot_device}" ]; then
            backup_storage_device="/dev/sdc"
            backup_storage_partition="/dev/sdc1"
        elif [ -b "/dev/sdd" ] && [ "/dev/sdd" != "${boot_device}" ]; then
            backup_storage_device="/dev/sdd"
            backup_storage_partition="/dev/sdd1"
        else
            _print_message "No backup device found after trying nvme0n1, sdb, sdc, sdd."
            return 1
        fi
    elif [ "${blockdata_storage_device}" == "/dev/sdb" ]; then
        if [ -b "/dev/nvme0n1" ] && [ "/dev/nvme0n1" != "${boot_device}" ]; then
            backup_storage_device="/dev/nvme0n1"
            backup_storage_partition="/dev/nvme0n1p1"
        elif [ -b "/dev/sda" ] && [ "/dev/sda" != "${boot_device}" ]; then
            backup_storage_device="/dev/sda"
            backup_storage_partition="/dev/sda1"
        elif [ -b "/dev/sdc" ] && [ "/dev/sdc" != "${boot_device}" ]; then
            backup_storage_device="/dev/sdc"
            backup_storage_partition="/dev/sdc1"
        elif [ -b "/dev/sdd" ] && [ "/dev/sdd" != "${boot_device}" ]; then
            backup_storage_device="/dev/sdd"
            backup_storage_partition="/dev/sdd1"
        else
            _print_message "No backup device found after trying nvme0n1, sda, sdc, sdd."
            return 1
        fi
    else
        _print_error_message "Attempt to setup backup config, but storage config wasn't set first. Please call _setup_storage_config first."
        exit 1
    fi
}

# Convenience function to allow reduced strictness compared to calling _manually_mount_partition directly
_mount_backup_drive() {

    if ! _locate_backup_device; then
        _print_error_message "No backup device could be located."
        return 1
    fi

    local mounts="$(_list_mounts_for_partition "${backup_storage_partition}")"
    if [ "${mounts}" == "${backup_mount}" ]; then
        return 0

    elif [ -n "${mounts}" ]; then
        _print_error_message "Backup device mounted to unknown mount: ${mounts}"
        exit 1

    elif _is_location_or_partition_mounted "${backup_mount}"; then
        _print_error_message "Backup mount already exists, assigned to partition: $(_list_partition_for_mount "${backup_mount}")"
        exit 1
    fi

    _manually_mount_partition "${backup_storage_partition}" "${backup_mount}"
}

# Convenience function to allow reduced strictness compared to calling _manually_unmount_by_path directly
_unmount_backup_drive() {

    if ! _is_location_or_partition_mounted "${backup_storage_partition}"; then
        return 0
    fi

    local mounts="$(_list_mounts_for_partition "${backup_storage_partition}")"
    if [ "${mounts}" == "${backup_mount}" ]; then
        _manually_unmount_by_path "${backup_mount}"

    else
        _print_error_message "Unknown backup mount situation occurred, mounts found on backup drive: ${mounts}"
        exit 1
    fi
}

# Convenience method
_backup_credentials_on_storage_partition() {
    _create_symbolic_link_for_local_backup
    _dojo_data_backup_send "dojo" "tor"
    _delete_symbolic_link_for_local_backup
}

# Convenience method
_create_symbolic_link_for_local_backup() {
    _create_symbolic_link "${install_dir}" "${backup_mount}"
}

##########################
# ENVIRONMENT ASSERTIONS #
##########################

assert_backup_device_detection() {
    if ! _locate_backup_device; then
        _print_error_message "No backup device could be located."
        exit
    fi
}

assert_backup_storage_device_is_configured() {
    if [ -z ${backup_storage_partition} ]; then
        _print_error_message "No backup storage has been configured"
        exit 1
    fi
}

assert_backup_dir_not_mounted_to_storage_drive() {
    if [ "$(findmnt "${backup_mount}" | tail -n +2 | awk '{print $2}')" == "${blockdata_storage_partition}" ]; then
        _print_error_message "Backup mount unusable, currently mounted to storage device ${blockdata_storage_partition}"
        exit 1
    fi
}

assert_backup_storage_partition_is_present() {
    if [ ! -b "${backup_storage_partition}" ]; then
        _print_message "Backup storage partition ${backup_storage_partition} missing, if you haven't connected the device please do and retry, otherwise please go to the menu System and then the menu Disk Storage to Format & Mount New Backup Drive!"
        exit 1
    fi
}

assert_backup_storage_device_is_present() {
    if [ ! -b "${backup_storage_device}" ]; then
        _print_message "Backup storage device ${backup_storage_device} missing, if you haven't connected the device please do and retry!"
        exit 1
    fi
}

assert_backup_mount_removed() {
    if [ -d "${backup_mount}" ]; then
        _print_error_message "Directory of mountpoint ${backup_mount} still exists after attempt to remove."
        exit 1
    fi
}


########################
# VALUE ARRAY LITERALS #
########################

#these arrays must end in "_files" for the algorithms to work
bitcoind_files=( "blocks" "chainstate" "indexes" )
addrindexrs_files=( "db" "addrindexrs" )
electrs_files=( "db" "electrs" )
fulcrum_files=( ".fulcrum" "fulcrum.crt" "fulcrum.key" )
tor_files=( "hsv3bitcoind" "hsv3explorer" "hsv3dojo" "hsv3electrs" "hsv3fulcrum" "hsv3mempool" )
dojo_files=( "conf" )
database_files=( "ib_logfile0" "aria_log_control" "ib_buffer_pool" "ibdata1" "ibtmp1" "mariadb_upgrade_info" "multi-master.info" "mysql" "performance_schema" "samourai@002dmain" "sys" "undo001" "undo002" "undo003" )

#these arrays must match in size with the _files arrays
bitcoind_filters=( "" "" "" )
addrindexrs_filters=( "" "" )
electrs_filters=( "" "" )
fulcrum_filters=( "" "" "" )
tor_filters=( "" "" "" "" "" "" "" )
dojo_filters=( "ls docker-*.conf | grep -v 'mysql'" )
database_filters=( "" "" "" "" "" "" "" "" "" "" "" "" "" ""  )

# These component values must match in name EXACTLY with the arrays declared above this comment
# These are used for filling the arrays that are actually used in the algos
global_components_array=( \
    "bitcoind" \
    "addrindexrs" \
    "electrs" \
    "fulcrum" \
    "tor" \
    "dojo" \
)
# TODO: "database" can't be added for "delete component" functionality until dojo.sh gets a way to rebuild the container (only install runs the db init sql script)

# convenience entries, do not use the whole array because there can be overlap in actual components between convenience entries
convenience_components_array=( \
    "indexer" \
    "storage_components" \
)

# subset arrays, addition to the above arrays for various internal usages
backupables=( \
    "bitcoind" \
    "addrindexrs" \
    "electrs" \
    "fulcrum" \
    "tor" \
    "dojo" \
)

#########################
# GENERATING ARRAY DATA #
#########################

for component in "${global_components_array[@]}" "${convenience_components_array[@]}"; do
    declare -a \
        "$(echo "${component}_logging_messages=()")" \
        "$(echo "${component}_target_locations=()")" \
        "$(echo "${component}_target_location_filters=()")" \
        "$(echo "${component}_storage_directories=()")" \
        "$(echo "${component}_backup_directories=()")"
done

#1: component
#2: logging message
#3: storage_directory -> /mnt/usb/...
#4: backup_directory -> /mnt/backup/...
#5: target_locations_arr -> see VALUE ARRAY LITERALS above

_fill_arrays() {
    local component_array_name="${1}"
    local logging_message="${2}"
    local storage_directory="${3}"
    local backup_directory="${4}"
    local source_component=${5}

    for (( i=0; i<$(eval echo "\${#${source_component}_files[@]}"); i++)); do
        local target_location="$(eval echo "\${${source_component}_files[$i]}")"
        local target_location_filter="$(eval echo "\${${source_component}_filters[$i]}")"

        eval "$(echo ${component_array_name}_logging_messages)+=(\"${logging_message} file/folder: ${target_location}\")"
        eval "$(echo ${component_array_name}_storage_directories)+=(\"${storage_directory}\")"
        eval "$(echo ${component_array_name}_backup_directories)+=(\"${backup_directory}\")"

        eval "$(echo ${component_array_name}_target_locations)+=(\"${target_location}\")"
        eval "$(echo ${component_array_name}_target_location_filters)+=(\"${target_location_filter}\")"
    done
}

#be sure to fill every component's arrays here
_fill_arrays "bitcoind"     "Blockchain"   "${docker_volume_bitcoind}/_data"   "${bitcoin_ibd_backup_dir}" "bitcoind"
_fill_arrays "addrindexrs"  "Addrindexrs"  "${docker_volume_indexer}/_data"    "${indexer_backup_dir}"     "addrindexrs"
_fill_arrays "electrs"      "Electrs"      "${docker_volume_electrs}/_data"    "${electrs_backup_dir}"     "electrs"
_fill_arrays "fulcrum"      "Fulcrum"      "${docker_volume_fulcrum}/_data"    "${fulcrum_backup_dir}"     "fulcrum"
_fill_arrays "tor"          "Tor"          "${docker_volume_tor}/_data"        "${tor_backup_dir}"         "tor"
_fill_arrays "dojo"         "Dojo confs"   "${dojo_path_my_dojo}"              "${dojo_backup_dir}"        "dojo"

#the set that isn't part of backupables, so the x_backup_dir values will be empty
_fill_arrays "database"     "Blockchain"   "${docker_volume_mysql}/_data"       ""                          "database"

#convenience arrays (maybe some day i'll make copying contents from one to the other even more convenient)
_fill_arrays "indexer"      "Addrindexrs"  "${docker_volume_indexer}/_data"    "${indexer_backup_dir}"     "addrindexrs"
_fill_arrays "indexer"      "Electrs"      "${docker_volume_electrs}/_data"    "${electrs_backup_dir}"     "electrs"
_fill_arrays "indexer"      "Fulcrum"      "${docker_volume_fulcrum}/_data"    "${fulcrum_backup_dir}"     "fulcrum"

_fill_arrays "storage_components"      "Blockchain"   "${docker_volume_bitcoind}/_data"   "${bitcoin_ibd_backup_dir}" "bitcoind"
_fill_arrays "storage_components"      "Addrindexrs"  "${docker_volume_indexer}/_data"    "${indexer_backup_dir}"     "addrindexrs"
_fill_arrays "storage_components"      "Electrs"      "${docker_volume_electrs}/_data"    "${electrs_backup_dir}"     "electrs"
_fill_arrays "storage_components"      "Fulcrum"      "${docker_volume_fulcrum}/_data"    "${fulcrum_backup_dir}"     "fulcrum"
_fill_arrays "storage_components"      "Tor"          "${docker_volume_tor}/_data"        "${tor_backup_dir}"         "tor"

#######################
# FILE HANDLING ALGOS #
#######################

# The function arguments must follow for all algos
#
# $1: logging message
# $2: test directory
# $3: source directory
# $4: target directory (not used by some algos)

# rsync explained
# -v = --verbose
# -h = --human-readable
# -W = --whole-file (w/o delta-xfer algorithm)
# -a = --archive = rlptgoD (no -H,-A,-X)
# -r = --recursive
# -l = --links (copies symlinks as-is)
# -p = --perms (preserve permissions)
# -t = --times (preserve timestamps)
# -g = --group (preserve group)
# -o = --owner (preserve owner)
# -D = --devices --specials (preserve device files and special files)
# -H = --hard-links (preserve hard links)
# -A = --acls (preserve ACLs)
# -X = --xattrs (preserve extended attributes)
# -R = --relative (use relative paths)

_rsync_algo() {
    local sourceVal="${1}"
    local targetVal="${2}"

    eval "sudo test -d ${targetVal} || { sudo mkdir -p ${targetVal}; sudo chown ronindojo:ronindojo ${targetVal}; } && sudo rsync -vahWR --inplace --progress --delete-after ${sourceVal} ${targetVal}"

    return "${?}"
}

_copy_to_folder_algo() {
    local sourceVal="${1}"
    local targetVal="${2}"

    eval "sudo rm -rf ${targetVal} && sudo mkdir -p ${targetVal} && sudo chown ronindojo:ronindojo ${targetVal} && sudo cp -av ${sourceVal} ${targetVal}/"

    return "${?}"
}

# Do your own due dilligence to make sure the mv doesn't copy (i.e. 2 mounts on the same device won't move but it copies and then deletes the source)
_move_algo() {
    local sourceVal="${1}"
    local targetVal="${2}"

    eval "sudo test -d ${targetVal} || { sudo mkdir -p ${targetVal}; sudo chown ronindojo:ronindojo ${targetVal}; } && sudo mv -v ${sourceVal} ${targetVal}/"

    return "${?}"
}

_delete_algo() {
    local sourceVal=$(eval "sudo realpath ${1}")


    eval "sudo rm -rf ${sourceVal}; ! sudo test -d ${sourceVal} && ! sudo test -f ${sourceVal}"

    return "${?}"
}

_delete_parent_algo() { #yes this function will unnecessarily be called once per sourceval instead of once total
    local sourceVal=$(eval "sudo realpath ${1}")
    parentdir="$(dirname "$sourceVal")"

    eval "sudo rm -rf ${parentdir}; ! sudo test -d ${parentdir}"

    return "${?}"
}

_echo_algo() {
    local sourceVal="${1}"
    local targetVal="${2}"

    eval "echo source: ${sourceVal}; echo target: ${targetVal};"

    return "${?}"
}

_succeed_algo() {
    eval "true"

    return "${?}"
}

_fail_algo() {
    eval "false"

    return "${?}"
}

#####################
# GENERIC FUNCTIONS #
#####################

_process_result() {
    local return_value="${1}"
    local logging_message="${2}"
    local algo="${3}"

    if [ "${return_value}" -eq 0 ]; then
        _print_message "${logging_message}, APPLYING ${algo} COMPLETED"
    else
        _print_error_message "${logging_message}, APPLYING ${algo} RETURNED NON-ZERO EXIT STATUS"
        return "${return_value}"
    fi
}

_generic_test_and_eval_algo() {
    local algo="${1}"
    local logging_message="${2}"
    local sourceVal="${3}"
    local targetVal="${4}"
    local filter="${5}"

    _print_message "${logging_message}, APPLYING ${algo}"

    local return_value=0
    local sourceFiles=()

    if [ -z "${filter}" ]; then

        sourceFiles+=( "${sourceVal}" )

    else
        # With a filter, the $targetVal value holds not the files that need the algo applied to it
        # but instead it holds a folder in which the individual files (as per the filter) are to apply the algo to individually

        # shellcheck disable=SC2207
        local sourceFilenames=($(bash -c "cd ${sourceVal}; ${filter}"))

        for sourceFileName in "${sourceFilenames[@]}"; do

            local sourceFileCandidate="${sourceVal}/${sourceFileName}"

            if ! sudo test -f "${sourceFileCandidate}" && ! sudo test -d "${sourceFileCandidate}";then
                _print_message "No source files found using filter ${filter} in ${sourceVal}"
                return 0
            fi

            sourceFiles+=( "${sourceFileCandidate}" )

        done
    fi

    for sourceFile in "${sourceFiles[@]}"; do

        _print_message "${logging_message}, APPLYING it to ${sourceFile}"

        eval "${algo}" "${sourceFile}" "${targetVal}"
        return_value="${?}"
        _process_result "${return_value}" "${logging_message}" "${algo}"

        # stops processing filenames further
        if [ "${return_value}" -ne 0 ]; then
            return "${return_value}"
        fi
    done

}

#
# This function calls the given algo dynamically determined source and destination arguments
#   The components are each mapped in the array data above, with each a source and destination that will be common for all files for that component
#   The source is appended with the "/" character and
#   The destination is appended the "/" character to denote it as a directory
#
# $1: algo choice
# $2: source
# $3: destination
# $4+: optional components to specifically apply the algo to
#
# Notes:
# - $2 and $3 will be storage_directories and backup_directories respectively, or vice versa
# - When no arguments are given for components, backupables array is used
#
_call_given_algo_per_component() {
    local algo="${1}"
    local source="${2}"
    local target="${3}"

    if [ "${#}" -eq 3 ]; then
        local components=("${backupables[@]}")
    elif [ "${#}" -gt 3 ]; then
        shift 3
        local components=("${@}")
    else
        _print_error_message "Incorrect amount of arguments passed to _call_given_algo_per_component, expected 3+, found: ${#}"
        exit 1
    fi

    local verified_components_array=()
    for component in "${components[@]}"; do
        if [ -z "$(echo "${global_components_array[@]}" | fgrep -w "${component}")" ] && \
                [ -z "$(echo "${convenience_components_array[@]}" | fgrep -w "${component}")" ]; then
            _print_error_message "Non-existent component found in argumentset: ${component}"
            exit 1

        elif [ -n "$(echo "${verified_components_array[@]}" | fgrep -w "${component}")" ]; then
            _print_error_message "Duplicate component found in argumentset: ${component}"
            exit 1
        fi

        verified_components_array+=("$component")
    done

    local do_remove_sudo=false

    if ! has_sudo_access; then
        allow_sudo_access
        trap "remove_sudo_access" EXIT
        do_remove_sudo=true
    fi

    _print_message "Performing ${algo} on ${source} to ${target} for: $(local IFS=" "; echo "${verified_components_array[*]}")"

    local return_value=0
    local has_run=1

    for component in "${verified_components_array[@]}"; do

        # i is the index to iterate through all the targets, i.e. the component bitcoind has the targets ( "blocks" "chainstate" "indexes" )
        for (( i=0; i<$(eval echo "\${#${component}_target_locations[@]}"); i++)); do

            local sourceDirectory="$(eval echo "\${${component}_${source}[$i]}")"
            local testVal="${sourceDirectory}/$(eval echo "\${${component}_target_locations[$i]}")"
            _print_message "Handling ${testVal} ..."
            if ! sudo test -d "${testVal}" && ! sudo test -f "${testVal}"; then
                #Note: the scenario where has_run never becomes 1 is designed only to handle a single-component supplied as an argument
                #  the exists functions in the API below must uphold this. A 2+ exists check requires a rewrite of this algorithm (unless "at least 1 exists" is what you want)

                _print_message "... not found, skipping."
                continue
            fi

            has_run=0

            # Note sourceVal has a /./ in there for rsync's --relative flag
            local logging_message="$(eval echo "\${${component}_logging_messages[$i]}")"
            local filter="$(eval echo "\${${component}_target_location_filters[$i]}")"
            local sourceVal="${sourceDirectory}/./$(eval echo "\${${component}_target_locations[$i]}")"
            local targetVal="$(eval echo "\${${component}_${target}[$i]}")/"

            _generic_test_and_eval_algo "${algo}" "${logging_message}" "${sourceVal}" "${targetVal}" "${filter}"
            return_value="${?}"

            if [ "${return_value}" -ne 0 ]; then
                _print_error_message "Calling algorithm ${algo} returned non-zero exit value: ${return_value}"
                _print_error_message "Arguments were: source = ${sourceVal}, target = ${targetVal}"
                return "${return_value}"
            fi
        done
    done

    if $do_remove_sudo; then
        remove_sudo_access
        trap - EXIT
    fi

    if [ "${has_run}" -ne 0 ]; then
        _print_message "Algo ${algo} was not run, as none of the requested source directories are present from components: $(local IFS=" "; echo "${verified_components_array[*]}")"
        return 1;
    fi
}

#######
# API #
#######

#
# Notes:
#
#   - The "indexer" as a component value will cover all 3 indexer types,
#     - Do not use this together with an individual indexer, no explicit assertion is executed protecting against this, you will make a mess
#   - The algo caller function needs an update to facilitate the ..._exists methods on the "indexer" component
#   - These api functions technically also take other components as arguments, but this is only for internal use: [backupables]
#

#
# Returns 0 on component existing completely, 1 on not existing or on partially existing
#  Designed to only expect exactly one argument (the component to be tested to exist)
#  Note: this currently does not test if anything filter based exists, only that the folder exists that the filter is applied to
#
# Example usage: _dojo_component_data_exists [storage_components|([bitcoind] [indexer|([addrindexrs] [electrs] [fulcrum])] [tor]) [dojo]
_dojo_component_data_exists() {
    if [ "${#}" -ne 1 ]; then
        _print_error_message "Expected exactly one argument in _dojo_component_data_exists, got: ${#}"
        return 1
    fi
    local args=("${@}")
    _print_message "excuting _dojo_component_data_exists for: $(local IFS=" "; echo "${args[*]}")"
    _call_given_algo_per_component "_succeed_algo" "storage_directories" "" "${args[@]}" #the actual test algo happens in _generic_test_and_eval_algo which returns 1 on non-existent source
    return "${?}"
}

#
# Returns 0 on backup (must be already mounted) existing, 1 on not existing (completely)
#  Designed to only expect exactly one argument (the component to be tested to exist)
#  Note: this currently does not test if anything filter based exists, only that the folder exists that the filter is applied to
#
# Example usage: _dojo_component_backup_exists [storage_components|([bitcoind] [indexer|([addrindexrs] [electrs] [fulcrum])] [tor]) [dojo]
_dojo_component_backup_exists() {
    if [ "${#}" -ne 1 ]; then
        _print_error_message "Expected exactly one argument in _dojo_component_backup_exists, got: ${#}"
        return 1
    fi
    local args=("${@}")
    _print_message "excuting _dojo_component_backup_exists for: $(local IFS=" "; echo "${args[*]}")"
    _call_given_algo_per_component "_succeed_algo" "backup_directories" "" "${args[@]}"
    return "${?}"
}

#
# Copies dojo's data to a backup drive (must be already mounted)
#   When no arguments are given, all possible arguments are assumed.
#
# Example usage: _dojo_data_backup_send [storage_components|([bitcoind] [indexer|([addrindexrs] [electrs] [fulcrum])] [tor]) [dojo]
_dojo_data_backup_send() {
    local args=("${@}")
    _print_message "excuting _dojo_data_backup_send for: $(local IFS=" "; echo "${args[*]}")"
    _call_given_algo_per_component "_rsync_algo" "storage_directories" "backup_directories" "${args[@]}"
    return "${?}"
}

#
# Copies the backup from the backup drive (must be already mounted) into dojo
#   When no arguments are given, all possible arguments are assumed.
#
# Example usage: _dojo_data_backup_receive [storage_components|([bitcoind] [indexer|([addrindexrs] [electrs] [fulcrum])] [tor]) [dojo]
_dojo_data_backup_receive() {
    local args=("${@}")
    _print_message "excuting _dojo_data_backup_receive for: $(local IFS=" "; echo "${args[*]}")"
    _call_given_algo_per_component "_rsync_algo" "backup_directories" "storage_directories" "${args[@]}"
    return "${?}"
}

#
# Prepares dojo's data for a salvage, placing it in a reserved directory so other data can get wiped
#   When no arguments are given, all possible arguments are assumed.
#
# Example usage: _dojo_data_salvage_prep [storage_components|([bitcoind] [indexer|([addrindexrs] [electrs] [fulcrum])] [tor]) [dojo]
_dojo_data_salvage_prep() {
    local args=("${@}")
    _print_message "excuting _dojo_data_salvage_prep for: $(local IFS=" "; echo "${args[*]}")"
    _call_given_algo_per_component "_move_algo" "storage_directories" "backup_directories" "${args[@]}"
    return "${?}"
}

#
# Salvage dojo's data from the salvage-prepped directory
#   When no arguments are given, all possible arguments are assumed.
#
# Example usage: _dojo_data_salvage [storage_components|([bitcoind] [indexer|([addrindexrs] [electrs] [fulcrum])] [tor]) [dojo]
_dojo_data_salvage() {
    local args=("${@}")
    _print_message "excuting _dojo_data_salvage for: $(local IFS=" "; echo "${args[*]}")"
    _call_given_algo_per_component "_move_algo" "backup_directories" "storage_directories" "${args[@]}"
    return "${?}"
}

#
# Delete storage algorithm, be careful with it.
#
# Example usage: _dojo_data_storage_delete [storage_components|([bitcoind] [indexer|([addrindexrs] [electrs] [fulcrum])] [tor]) [dojo]
_dojo_data_storage_delete() {
    if [ "${#}" -ne 1 ]; then
        _print_error_message "Expected at least one argument in _dojo_data_storage_delete."
        return 1
    fi
    local args=("${@}")
    _print_message "excuting _dojo_data_storage_delete for: $(local IFS=" "; echo "${args[*]}")"
    _call_given_algo_per_component "_delete_algo" "storage_directories" "" "${args[@]}"
    return "${?}"
}

#
# Delete backup (must be already mounted) algorithm, explicitly requires arguments to prevent oopsie deletes
#
# Example usage: _dojo_data_backup_delete [storage_components|([bitcoind] [indexer|([addrindexrs] [electrs] [fulcrum])] [tor]) [dojo]
_dojo_data_backup_delete() {
    if [ "${#}" -ne 1 ]; then
        _print_error_message "Expected at least one argument in _dojo_data_backup_delete."
        return 1
    fi
    local args=("${@}")
    _print_message "excuting _dojo_data_backup_delete for: $(local IFS=" "; echo "${args[*]}")"
    _call_given_algo_per_component "_delete_parent_algo" "backup_directories" "" "${args[@]}"
    return "${?}"
}

#
# Echo algorithm, only to be used in test scenarios.
#
# Example usage: _dojo_data_echo [storage_components|([bitcoind] [indexer|([addrindexrs] [electrs] [fulcrum])] [tor]) [dojo]
_dojo_data_echo() {
    local args=("${@}")
    _print_message "excuting _dojo_data_echo for: $(local IFS=" "; echo "${args[*]}")"
    _call_given_algo_per_component "_echo_algo" "storage_directories" "backup_directories" "${args[@]}"
    return "${?}"
}

#
# Fail algorithm, only to be used in test scenarios.
#  Please still use the correct arguments in order to actually perform the test properly.
#
# Example usage: _dojo_data_fail [bitcoind] [addrindexrs] [electrs] [fulcrum] [tor] [dojo]
_dojo_data_fail() {
    local args=("${@}")
    _print_message "excuting _dojo_data_fail for: $(local IFS=" "; echo "${args[*]}")"
    _call_given_algo_per_component "_fail_algo" "storage_directories" "backup_directories" "${args[@]}"
    return "${?}"
}
