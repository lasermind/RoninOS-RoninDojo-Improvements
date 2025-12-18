#!/bin/bash

# This customization script is a hook that runs at the end of the Armbian image creation process

# Add ronindojo and tor users
echo "Creating roinindojo and tor users..."
useradd -s /bin/bash -m -c "ronindojo" ronindojo -p rock
useradd -c "tor" tor && echo "ronindojo    ALL=(ALL) ALL" >> /etc/sudoers

# Remove the first time login requirement with HDMI and keyboard
rm /root/.not_logged_in_yet

# RoninDojo part
TMPDIR=/var/tmp
USER="ronindojo"
#PASSWORD="password" # test purposes only
PASSWORD="$(tr -dc 'a-zA-Z0-9' </dev/urandom | head -c'21')"
#ROOTPASSWORD="password" ## for testing purposes only
ROOTPASSWORD="$(tr -dc 'a-zA-Z0-9' </dev/urandom | head -c'21')"
FULLNAME="RoninDojo"
TIMEZONE="UTC"
LOCALE="en_US.UTF-8"
KEYMAP="us"

_create_oem_install() {
    pam-auth-update --package
    # Setting root password
    chpasswd <<<"root:$ROOTPASSWORD"

    # Adding user $USER
    useradd -m -G sys,audio,input,video,lp,users -s /bin/bash ronindojo

    # Check if /home/ronindojo exists and is owned by ronindojo
    if [ ! -d /home/ronindojo ]; then
        echo "Directory /home/ronindojo does not exist. Creating it..."
        mkdir -p /home/ronindojo
        echo "Directory /home/ronindojo created. Setting permissions for ronindojo user..."
        chown -R ronindojo:ronindojo /home/ronindojo
    else
        # Check ownership
        owner=$(stat -c '%U' /home/ronindojo)
        if [ "$owner" != "ronindojo" ]; then
            echo "Directory /home/ronindojo exists but is not owned by ronindojo. Fixing ownership..."
            sudo chown -R ronindojo:ronindojo /home/ronindojo
        else
            echo "Directory /home/ronindojo exists and is owned by ronindojo."
        fi
    fi

    # Setting full name to $FULLNAME
    chfn -f "$FULLNAME" "$USER"

    # Setting password for $USER
    chpasswd <<<"$USER:$PASSWORD"

    # Save Linux user credentials for UI access
    mkdir -p /home/ronindojo/.config/RoninDojo
    if [ ! -d /home/ronindojo/.config/ ]; then
        echo "ERROR: /home/ronindojo/.config failed to be created"
        exit 1
    else
        echo "/home/ronindojo/.config/ present"
    fi
    cat <<EOF >/home/ronindojo/.config/RoninDojo/info.json
{"user":[{"name":"${USER}","password":"${PASSWORD}"},{"name":"root","password":"${ROOTPASSWORD}"}]}
EOF
    chown -R "${USER}":"${USER}" /home/"${USER}"
    chown -R "${USER}":"${USER}" /home/"${USER}"/.config

    # Setting timezone to $TIMEZONE
    echo -e "Preparing script for setting timezone to ${TIMEZONE}"
    sed -i -e "1a# Setting pre-defined timezone" \
           -e "1asudo timedatectl set-timezone ${TIMEZONE}" \
           -e "1asudo timedatectl set-ntp true" \
           -e "1a\ " /usr/local/sbin/ronin-setup.sh

    # Generating $LOCALE locale
    sed -i "s/#$LOCALE/$LOCALE/" /etc/locale.gen
    locale-gen

    # Setting keyboard layout
    sed -i "s/XKBLAYOUT.*/XKBLAYOUT=\"$KEYMAP\"/" /etc/default/keyboard

    # Configuration complete. Cleaning up
    #rm /root/.bash_profile

    # Avahi setup
    sed -i 's/hosts: .*$/hosts: files mdns_minimal [NOTFOUND=return] resolve [!UNAVAIL=return] dns mdns/' /etc/nsswitch.conf
    sed -i 's/.*host-name=.*$/host-name=ronindojo/' /etc/avahi/avahi-daemon.conf
    if ! systemctl is-enabled --quiet avahi-daemon; then
        systemctl enable --quiet avahi-daemon
    fi

    # sshd setup
    sed -i -e "s/PermitRootLogin yes/#PermitRootLogin prohibit-password/" \
        -e "s/PermitEmptyPasswords yes/#PermitEmptyPasswords no/" /etc/ssh/sshd_config

    # Set sudo timeout to 1 hour
    sed -i '/env_reset/a Defaults\ttimestamp_timeout=60' /etc/sudoers

    # Enable passwordless sudo
    sed -i '/ronindojo/s/ALL) ALL/ALL) NOPASSWD:ALL/' /etc/sudoers # change to no password

    # Prepare to edit resolv.conf to set system-wide DNS (Quad9, OpenDNS) during firstrun
    sed -i -e "1a\ " \
           -e "1a# Edit resolv.conf to set system-wide DNS" \
           -e "1asudo sed -i '/^search/d' /etc/resolv.conf" \
           -e "1asudo sed -i '/^nameserver/d' /etc/resolv.conf" \
           -e "1asudo sed -i '\$asearch local' /etc/resolv.conf" \
           -e "1asudo sed -i '\$adomain .local' /etc/resolv.conf" \
           -e "1asudo sed -i '\$anameserver 9.9.9.9' /etc/resolv.conf" \
           -e "1asudo sed -i '\$anameserver 208.67.222.222' /etc/resolv.conf" \
           -e "1a\ " /usr/local/sbin/ronin-setup.sh

    # Setup logs for outputs
    mkdir -p /home/ronindojo/.logs
    touch /home/ronindojo/.logs/setup.logs
    touch /home/ronindojo/.logs/post.logs
    chown -R ronindojo:ronindojo /home/ronindojo/.logs
}

# Installs nodejs and pm2
_prep_npm(){
    # install Nodejs
    curl -fsSL https://deb.nodesource.com/setup_22.x | sudo bash -
    apt-get update
    apt-get install -y nodejs

    # install pm2
    npm install pm2 -g
}

_prep_docker(){
    # Remove Debian shipped Docker packages
    for pkg in docker.io docker-doc docker-compose podman-docker containerd runc; do
        sudo apt-get remove $pkg;
    done

    # Add Docker's official GPG key:
    sudo apt-get update
    sudo apt-get install ca-certificates curl
    sudo install -m 0755 -d /etc/apt/keyrings
    sudo curl -fsSL https://download.docker.com/linux/debian/gpg -o /etc/apt/keyrings/docker.asc
    sudo chmod a+r /etc/apt/keyrings/docker.asc

    # Add the repository to Apt sources:
    echo \
    "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/debian \
    $(lsb_release -cs) stable" | \
    sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
    sudo apt-get update

    # Install Docker
    sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

    usermod -aG docker ronindojo
}

# The debian default was incompatible with our setup. This sets tor to match RoninDojo requirements and removes the debian variants.
_prep_tor(){
	mkdir -p /mnt/usb/tor
	chown -R tor:tor /mnt/usb/tor
	sed -i '$a\User tor\nDataDirectory /mnt/usb/tor' /etc/tor/torrc
    sed -i '$ a\
HiddenServiceDir /mnt/usb/tor/hidden_service_ronin_backend/\
HiddenServiceVersion 3\
HiddenServicePort 80 127.0.0.1:8470\
' /etc/tor/torrc

    cp -Rv /tmp/overlay/RoninOS/scripts/examples/example.tor.service /usr/lib/systemd/system/tor.service
    rm -rf /usr/lib/systemd/system/tor@* #remove unnecessary debian installed services
}

# Install Ronin UI. This function is the same we utilize in the RoninDojo repo. Only modifying slightly since this runs during build and not organic setup.
_install_ronin_ui(){

    roninui_version_file="https://ronindojo.io/downloads/RoninUI/version.json"

    gui_api=$(_rand_passwd 69)
    gui_jwt=$(_rand_passwd 69)

    cd /home/ronindojo || exit

    npm i -g pnpm

    test -d /home/ronindojo/Ronin-UI || mkdir /home/ronindojo/Ronin-UI
    cd /home/ronindojo/Ronin-UI || exit

    wget -q "${roninui_version_file}" -O /tmp/version.json

    _file=$(jq -r .file /tmp/version.json)
    _shasum=$(jq -r .sha256 /tmp/version.json)

    wget -q https://ronindojo.io/downloads/RoninUI/"$_file"

    if ! echo "${_shasum} ${_file}" | sha256sum --check --status; then
        _bad_shasum=$(sha256sum ${_file})
        echo "Ronin UI archive verification failed! Valid sum is ${_shasum}, got ${_bad_shasum} instead..."
    fi

    tar xzf "$_file"

    rm "$_file" /tmp/version.json

    # Preinstall dependencies
    pnpm install --prod

    # Mark Ronin UI initialized if necessary
    if [ -e "${ronin_ui_init_file}" ]; then
        echo -e "{\"initialized\": true}\n" > ronin-ui.dat
    fi

    # Generate .env file
    echo "JWT_SECRET=$gui_jwt" > .env
    echo "NEXT_TELEMETRY_DISABLED=1" >> .env

    if [ "${roninui_version_staging}" = true ] ; then
        echo -e "VERSION_CHECK=staging\n" >> .env
    fi

    _ronin_ui_avahi_service

    chown -R ronindojo:ronindojo /home/ronindojo/Ronin-UI

    usermod -aG pm2 ronindojo
}

_rand_passwd() {
    local _length
    _length="${1:-16}"

    tr -dc 'a-zA-Z0-9' </dev/urandom | head -c"${_length}"
}

_ronin_ui_avahi_service() {
    if [ ! -f /etc/avahi/services/http.service ]; then
        tee "/etc/avahi/services/http.service" <<EOF >/dev/null
<?xml version="1.0" standalone='no'?><!--*-nxml-*-->
<!DOCTYPE service-group SYSTEM "avahi-service.dtd">
<!-- This advertises the RoninDojo vhost -->
<service-group>
 <name replace-wildcards="yes">%h Web Application</name>
  <service>
   <type>_http._tcp</type>
   <port>80</port>
  </service>
</service-group>
EOF
    fi

    sed -i 's/hosts: .*$/hosts: files mdns_minimal [NOTFOUND=return] resolve [!UNAVAIL=return] dns mdns/' /etc/nsswitch.conf

    if ! grep -q "host-name=ronindojo" /etc/avahi/avahi-daemon.conf; then
        sed -i 's/.*host-name=.*$/host-name=ronindojo/' /etc/avahi/avahi-daemon.conf
    fi

    if ! systemctl is-enabled --quiet avahi-daemon; then
        systemctl enable --quiet avahi-daemon
    fi

    return 0
}

_service_checks(){
    set +x
    if ! systemctl is-enabled tor.service; then
        systemctl enable tor.service
    fi

    if ! systemctl is-enabled --quiet avahi-daemon.service; then
        systemctl disable systemd-resolved.service
        systemctl enable avahi-daemon.service
    fi

    if ! systemctl is-enabled motd.service; then
        systemctl enable motd.service
    fi

    if ! systemctl is-enabled ronin-setup.service; then
        systemctl enable ronin-setup.service
    fi

    if ! systemctl is-enabled ronin-post.service; then
        systemctl enable ronin-post.service
    fi
    set -x
}

# Should RoninOS image need to be compiled with a static IP preset
# Uncomment _prep_static_interface_ipv4_subnet_gateway_dns() function in main() to make use of this
# Set your values in main() as parameters, they will then be translated to netplan yaml
_prep_static_interface_ipv4_subnet_gateway_dns(){

    echo -e "Preparing network settings: interface, static IPv4, subnet, gateway, DNS"

    # Fetch settings from parameters
    IF=$1
    IPv4=$2
    SUBNET=$3
    GATEWAY=$4
    DNS=$5

    # Delete all existing netplan defaults
    rm /etc/netplan/*.yaml

    # Write new netplan file
    echo " "
    tee "/etc/netplan/10-ronindojo-static-ip.yaml" <<EOF
network:
  version: 2
  renderer: networkd
  ethernets:
    ${IF}:
      dhcp4: false
      dhcp6: false
      link-local: [ ]
      addresses:
        - ${IPv4}/${SUBNET}
      routes:
        - to: 0.0.0.0/0
          via: ${GATEWAY}
      nameservers:
        addresses: [ ${DNS} ]
EOF

    # Set file permissions so that netplan does not complain
    chmod 600 /etc/netplan/10-ronindojo-static-ip.yaml

    # Prepare to edit resolv.conf to set provided DNS
   	sed -i -e "1a\ " \
           -e "1a# Edit resolv.conf to set system-wide custom DNS" \
           -e "1asudo sed -i '/^nameserver/d' /etc/resolv.conf" \
           -e "1asudo sed -i '\$anameserver ${DNS}' /etc/resolv.conf" \
           -e "1a\ " /usr/local/sbin/ronin-setup.sh
}

#
# This main function installs all required packages needed for RoninDojo
# and copies the repos to appropriate locations. Then runs all the functions defined above.
#
main(){
    # Check appropriate paths before starting.
    if [ ! -d /tmp/overlay/ronindojo ]; then
        echo "ERROR: YOU NEED TO PUT RONINDOJO REPO IN ./build/userpatches/overlay/"
        echo "Stopping now..."
        exit 1
    fi
    # Install dependencies
    apt-get update
    apt-get install -y build-essential man-db git avahi-daemon nginx fail2ban net-tools htop unzip wget ufw rsync jq python3 python3-pip pipenv gdisk gcc curl apparmor ca-certificates gnupg lsb-release sysstat bc netcat-openbsd nvme-cli
    apt-get install -y tor/bookworm-backports #install 0.4.7.x tor
    apt-get install -y mc glances traceroute linux-sysctl-defaults

    cp -Rv /tmp/overlay/RoninOS/overlays/RoninOS/usr/* /usr/
    cp -Rv /tmp/overlay/RoninOS/overlays/RoninOS/etc/* /etc/
    chown -R ronindojo:ronindojo /usr/local/sbin/*

    cp -Rv /tmp/overlay/ronindojo /home/ronindojo/RoninDojo
    chown -R ronindojo:ronindojo /home/ronindojo/RoninDojo

    cp -Rv /tmp/overlay/dojo /home/ronindojo/dojo
    chown -R ronindojo:ronindojo /home/ronindojo/dojo

    ### sanity check ###
    echo "Setup service is PRESENT! Keep going!"
    _create_oem_install

    # Prep to avoid downloads on 1st boot so RoninUI becomes available for login faster
    #_prep_static_interface_ipv4_subnet_gateway_dns eno1 192.168.0.21 24 192.168.0.1 9.9.9.9  # Use this, if static IP is needed
    _prep_npm
    _prep_docker
    _prep_tor

    mkdir -p /usr/share/nginx/logs
    rm -rf /etc/nginx/sites-enabled/default
    _install_ronin_ui
    systemctl enable oem-boot.service
    _service_checks

    echo "Setup is complete"
}

# Run main setup function.
main
