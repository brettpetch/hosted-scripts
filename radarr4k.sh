#!/bin/bash
user=$(whoami)
mkdir -p "$HOME/.logs/"
touch "$HOME/.logs/radarr4k.log"
log="$HOME/.logs/radarr4k.log"

function port() {
    LOW_BOUND=$1
    UPPER_BOUND=$2
    comm -23 <(seq ${LOW_BOUND} ${UPPER_BOUND} | sort) <(ss -Htan | awk '{print $4}' | cut -d':' -f2 | sort -u) | shuf | head -n 1
}

function _systemd() {
    cat > $HOME/.config/systemd/user/radarr4k.service << SERVICE
[Unit]
Description=Radarr 4K instance
After=syslog.target network.target

[Service]
Type=simple
Environment="TMPDIR=%h/.tmp"
ExecStart=%h/Radarr4k/Radarr -nobrowser -data=%h/.config/Radarr4k
WorkingDirectory=%h
Restart=on-failure

[Install]
WantedBy=default.target
SERVICE

}

function _download() {
    echo "Downloading Radarr 4K binaries"
    wget "https://radarr.servarr.com/v1/update/master/updatefile?os=linux&runtime=netcore&arch=x64" -q  --show-progress -O $HOME/radarr4k.tar.gz 

    echo "Extracting Radarr 4K binaries"
    mkdir -p $HOME/Radarr4k
    tar -C $HOME/Radarr4k -xzf $HOME/radarr4k.tar.gz --strip=1 >> "$log" 2>&1
    rm $HOME/radarr4k.tar.gz

    # This is needed in order for Radarr to work on older systems 
    # https://wiki.servarr.com/radarr/faq#radarr-wont-start-on-debian-11-or-older-systems-due-to-sqlite-version
    rm $HOME/Radarr4k/libe_sqlite3.so
    ln -s /usr/lib/x86_64-linux-gnu/libsqlite3.so.0 $HOME/Radarr4k/libe_sqlite3.so
}

function _install() {
    _download

    port=$(port 8000 11000)
    _systemd

    mkdir -p "$HOME/.config/systemd/user/"
    mkdir -p "$HOME/.config/Radarr4k/"
    
    echo "Installing the service"
    api_key=$(openssl rand -hex 16)
    cat > $HOME/.config/Radarr4k/config.xml << EOF

<Config>
  <LogLevel>info</LogLevel>
  <EnableSsl>False</EnableSsl>
  <Port>${port}</Port>
  <SslPort>9898</SslPort>
  <UrlBase></UrlBase>
  <BindAddress>*</BindAddress>
  <AuthenticationMethod>None</AuthenticationMethod>
  <UpdateMechanism>BuiltIn</UpdateMechanism>
  <Branch>main</Branch>
  <LaunchBrowser>False</LaunchBrowser>
  <SslCertHash></SslCertHash>
  <ApiKey>${api_key}</ApiKey>
</Config>
EOF
    systemctl enable --user --now -q radarr4k
    mkdir -p "$HOME/.install/"
    touch "$HOME/.install/.radarr4k.lock"

    echo "Attempting to contact Radarr 4K API"
    if ! timeout 45 bash -c -- "while ! curl -fL \"http://127.0.0.1:${port}/api/v3/system/status?apiKey=${api_key}\" >> \"$log\" 2>&1; do sleep 5; done"; then
        echo "Radarr 4K API did not respond as expected. Installation failed."
        exit 1
    fi
    
    read -rep "Please set a password for your Radarr 4K user '${user}': " -i "" password
    echo "Applying authentication"
    payload=$(curl -sL "http://127.0.0.1:${port}/api/v3/config/host?apikey=${api_key}" | jq ".authenticationMethod = \"forms\" | .username = \"${user}\" | .password = \"${password}\" | .passwordConfirmation = \"${password}\"")
    curl -s -v "http://127.0.0.1:${port}/api/v3/config/host?apikey=${api_key}" -X PUT --header 'Content-Type: application/json' --data-raw "${payload}" >> "$log" 2>&1
    sleep 15
    systemctl restart --user radarr4k
    echo "Now up and running at http://$(hostname -f):${port}"
}

function _remove {
    systemctl stop --user radarr4k
    systemctl disable --user radarr4k >> "$log" 2>&1
    rm -rf $HOME/.config/Radarr4k >> "$log" 2>&1
    rm $HOME/.config/systemd/user/radarr4k.service >> "$log" 2>&1
    rm "$HOME/.install/.radarr4k.lock" >> "$log" 2>&1
    rm -rf $HOME/Radarr4k >> "$log" 2>&1
}

echo 'This is unsupported software. You will not get help with this, please answer `yes` if you understand and wish to proceed'
if [[ -z ${eula} ]]; then
    read -r eula
fi

if ! [[ $eula =~ yes ]]; then
  echo "You did not accept the above. Exiting..."
  exit 1
else
  echo "Proceeding with installation"
fi

echo "Welcome to The Radarr 4K installer..."
echo ""
echo "What do you like to do?"
echo "install = Install Radarr 4K"
echo "uninstall = Completely removes Radarr 4K"
echo "upgrade = Upgrade Radarr 4K to latest version"
echo "exit = Exits Installer"
while true; do
    read -r -p "Enter it here: " choice
    case $choice in
        "install")
            if [[ -f "$HOME/.install/.radarr4k.lock" ]]; then
                echo "Radarr 4K is already installed."
            else
                _install
            fi
            break
            ;;
        "upgrade")
            if [[ -f "$HOME/.install/.radarr4k.lock" ]]; then
                systemctl --user stop radarr4k
                _systemd
                _download
                systemctl --user daemon-reload
                systemctl --user start radarr4k
                echo "Radarr 4K has been upgraded to the latest version"
            else
                echo "Radarr 4K is not installed"
            fi
            break
            ;;
        "uninstall")
            if [[ ! -f "$HOME/.install/.radarr4k.lock" ]]; then
                echo "Radarr 4K is not installed."
                break
            else
                _remove
                echo "Radarr 4K has been uninstalled."
            fi
            break
            ;;
        "exit")
            break
            ;;
        *)
            echo "Unknown Option."
            ;;
    esac
done
exit
