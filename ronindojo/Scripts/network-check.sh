#!/bin/bash

##############
# ASSERTIONS #
##############

#check to see if the device is connected to the network
ip route get 1 2>/dev/null || exit 1

#############
# VARIABLES #
#############

ip_current=$(ip route get 1 | awk '{print $7}')
interface_current=$(ip route get 1 | awk '{print $5}')
network_current="$(ip route | grep $interface_current | grep -v default | grep kernel | awk '{print $1}')"
ronin_data_dir=$1
ronin_username=$2

#############
# FUNCTIONS #
#############

_backup_network_info(){
    echo -e "ip=${ip_current}\nnetwork=${network_current}\n" > "${ronin_data_dir}/ip.txt"
    sudo chown "${ronin_username}:${ronin_username}" "${ronin_data_dir}"/ip.txt
}

_set_uwf_rules() {
    ufw allow from "${network_current}" to any port "22" comment "SSH access allowed for this IP address range"
    ufw allow from "${network_current}" to any port "80" comment "RoninUI access allowed for this IP address range"
    ufw allow from "${network_current}" to any port "50002" comment "Indexer access allowed for this IP address range"
    ufw reload
}

###############
# PREPARATION #
###############

# First time run
if [ ! -f "${ronin_data_dir}"/ip.txt ]; then
    _set_uwf_rules
    _backup_network_info
    exit
fi

# Failure state
if ! ufw status | head -n 1 | grep "Status: active" >/dev/null; then
    echo "UFW found to be inactive!"
    exit 1
fi

# Redundancy check
. "${ronin_data_dir}"/ip.txt
# shellcheck disable=SC2154
if [ "${network}" = "${network_current}" ]; then
    echo "No changes found since last run."
    exit
fi

#################
# THE PROCEDURE #
#################

# Uncomment if you want rules from previous network to be removed
#while ufw status | grep "${network}"; do
#    ufw status numbered | grep "${network}" | head -n 1 | sed -E 's/\[\s*([0-9]+)\].*/\1/' | xargs -n 1 ufw --force delete
#done
_set_uwf_rules

# Saving the state is the last step on purpose, in case the procedure gets killed for whatever reason before every alteration is completed.
_backup_network_info

echo "Completed updating network settings"
